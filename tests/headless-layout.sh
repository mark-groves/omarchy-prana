#!/usr/bin/env bash
set -euo pipefail

# Repeatable headless Quickshell layout & live smoke harness for markgroves.prana.
# Runs the entire verification matrix inside a single private nested Hyprland
# session via $OMARCHY_PATH/test/headless so it never touches the active desktop.

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd -P)

OMARCHY_PATH="${OMARCHY_PATH:-/home/grovr/omarchy}"
OUT_DIR="${PRANA_LAYOUT_OUT_DIR:-}"
V3_BIN="/home/grovr/.t3/worktrees/prana/feat-status-dgpu-client-980a5ba6b5d55afb/prana"
V2_BIN="/usr/local/bin/prana"
SKIP_LIVE=0

usage() {
  cat <<'EOF'
Usage: tests/headless-layout.sh [--out-dir DIR] [--v3-bin PATH] [--v2-bin PATH] [--skip-live]

Options:
  --out-dir DIR   Directory to write PNG screenshots (default: $PRANA_LAYOUT_OUT_DIR or mktemp /tmp/prana-headless-layout.XXXXXX)
  --v3-bin PATH   Path to prana v0.3.0 binary for live smoke check (auto-skipped if not executable)
  --v2-bin PATH   Path to prana v0.2.0 binary for live compat smoke check (auto-skipped if not executable)
  --skip-live     Skip live v0.3.0 and v0.2.0 service smoke checks
  -h, --help      Show this help
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --out-dir)
      [[ $# -ge 2 ]] || { echo "error: --out-dir requires an argument" >&2; exit 2; }
      OUT_DIR="$2"
      shift 2
      ;;
    --v3-bin)
      [[ $# -ge 2 ]] || { echo "error: --v3-bin requires an argument" >&2; exit 2; }
      V3_BIN="$2"
      shift 2
      ;;
    --v2-bin)
      [[ $# -ge 2 ]] || { echo "error: --v2-bin requires an argument" >&2; exit 2; }
      V2_BIN="$2"
      shift 2
      ;;
    --skip-live)
      SKIP_LIVE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z $OUT_DIR ]]; then
  OUT_DIR=$(mktemp -d /tmp/prana-headless-layout.XXXXXX)
else
  mkdir -p "$OUT_DIR"
fi
OUT_DIR=$(cd -- "$OUT_DIR" && pwd -P)

for cmd in quickshell hyprctl jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "error: required command not found: $cmd" >&2
    exit 1
  fi
done

if [[ ! -d "$OMARCHY_PATH/shell/Ui" || ! -d "$OMARCHY_PATH/shell/Commons" ]]; then
  echo "error: OMARCHY_PATH does not look like an Omarchy checkout: $OMARCHY_PATH" >&2
  exit 1
fi

# Re-exec inside a single private nested Hyprland session so all cases share
# one compositor lifecycle and never appear on the live desktop.
if [[ ${OMARCHY_TEST_HEADLESS_ACTIVE:-0} != "1" ]]; then
  headless_runner="$OMARCHY_PATH/test/headless"
  if [[ ! -x $headless_runner ]]; then
    echo "error: headless runner not executable: $headless_runner" >&2
    exit 1
  fi
  reexec_args=(--out-dir "$OUT_DIR" --v3-bin "$V3_BIN" --v2-bin "$V2_BIN")
  (( SKIP_LIVE == 1 )) && reexec_args+=(--skip-live)
  exec "$headless_runner" bash "$0" "${reexec_args[@]}"
fi

STAGE=$(mktemp -d /tmp/prana-headless-stage.XXXXXX)
ACTIVE_QS_PID=""

cleanup() {
  if [[ -n $ACTIVE_QS_PID ]] && kill -0 "$ACTIVE_QS_PID" 2>/dev/null; then
    kill -TERM "$ACTIVE_QS_PID" 2>/dev/null || true
    for _ in {1..20}; do
      kill -0 "$ACTIVE_QS_PID" 2>/dev/null || break
      sleep 0.05
    done
    kill -KILL "$ACTIVE_QS_PID" 2>/dev/null || true
    wait "$ACTIVE_QS_PID" 2>/dev/null || true
  fi
  ACTIVE_QS_PID=""
  if [[ -n $STAGE && -d $STAGE ]]; then
    rm -rf "$STAGE"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Stage Quickshell project and isolated language files (always file paths, never literal codes).
mkdir -p "$STAGE/config" "$STAGE/logs"
ln -s "$OMARCHY_PATH/shell/Ui" "$STAGE/config/Ui"
ln -s "$OMARCHY_PATH/shell/Commons" "$STAGE/config/Commons"
ln -s "$REPO_ROOT" "$STAGE/config/plugin"

LANG_EN_FILE="$STAGE/lang-en"
LANG_AR_FILE="$STAGE/lang-ar"
printf 'en\n' >"$LANG_EN_FILE"
printf 'ar\n' >"$LANG_AR_FILE"

cat >"$STAGE/config/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "plugin" as PranaPlugin

ShellRoot {
  id: harness

  readonly property string caseName: Quickshell.env("PRANA_CASE_NAME") || "unnamed"
  readonly property string previewStateName: Quickshell.env("PRANA_PREVIEW_STATE") || ""
  readonly property bool expandDiag: Quickshell.env("PRANA_EXPAND_DIAG") === "1"
  readonly property string liveBin: Quickshell.env("PRANA_LIVE_BIN") || ""
  readonly property bool liveUseDaemon: Quickshell.env("PRANA_LIVE_USE_DAEMON") === "1"
  readonly property bool isLiveMode: liveBin !== ""
  readonly property string shotTopPath: Quickshell.env("PRANA_SHOT_TOP") || ""
  readonly property string shotMidPath: Quickshell.env("PRANA_SHOT_MID") || ""
  readonly property string shotBottomPath: Quickshell.env("PRANA_SHOT_BOTTOM") || ""

  property bool startedCapture: false
  property int livePollCount: 0
  property int liveIdleStreak: 0
  property int previewPollCount: 0
  property var collectedMetrics: null

  QtObject {
    id: mockShell
    property bool sessionLocked: false
    property var pranaService: liveServiceLoader.item

    function serviceFor(name) {
      if (name === "markgroves.prana") return pranaService
      return null
    }
    function updateEntryInline(moduleName, settings) {}
    function summon(name) { return false }
    function hide(name) { return false }
    function toggle(name) { return false }
  }

  Loader {
    id: liveServiceLoader
    active: harness.isLiveMode
    sourceComponent: Component {
      PranaPlugin.Service {
        omarchyPath: Quickshell.env("OMARCHY_PATH")
        shell: mockShell
        binarySetting: harness.liveBin
        useDaemonSetting: harness.liveUseDaemon
      }
    }
  }

  QtObject {
    id: mockBar
    property var window: barWindow
    property var screen: barWindow.screen
    property color foreground: Commons.Color.foreground
    property color barForeground: Commons.Color.foreground
    property color background: Commons.Color.background
    property color urgent: Commons.Color.urgent
    property string fontFamily: Style.font.family
    property string position: "top"
    property int barSize: Style.bar.sizeHorizontal
    property bool vertical: false
    property bool foregroundAnimationEnabled: false
    property var activePopout: null
    property var layoutConfig: null
    property var clickTargets: []
    property var shell: mockShell
    readonly property bool popoutOpen: activePopout !== null

    function requestPopout(owner) { activePopout = owner }
    function releasePopout(owner) { if (activePopout === owner) activePopout = null }
    function registerClickTarget(target) {
      if (!target || clickTargets.indexOf(target) !== -1) return
      var next = clickTargets.slice()
      next.push(target)
      clickTargets = next
    }
    function unregisterClickTarget(target) {
      var idx = clickTargets.indexOf(target)
      if (idx === -1) return
      var next = clickTargets.slice()
      next.splice(idx, 1)
      clickTargets = next
    }
    function hideTooltip(target) {}
    function showTooltip(target, text) {}
    function barSizeFor(screenName) { return barSize }
    function popoutAlignOf(key) { return "end" }
    function notePopoutCard(rect) {}
    function popoutCardFor(key) { return null }
    function targetBelongsToWindow(target, win) { return true }
    function switchPanelFrom(panel, direction) { return false }
    function setIndicatorItemHovered(hovered, item) {}
  }

  PanelWindow {
    id: barWindow
    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    anchors {
      top: true
      left: true
      right: true
    }
    implicitHeight: Style.bar.sizeHorizontal
    color: (Commons.Color.bar && Commons.Color.bar.background)
      ? Commons.Color.bar.background
      : Commons.Color.background
    exclusionMode: ExclusionMode.Auto
    WlrLayershell.namespace: "omarchy-prana-layout-bar"

    PranaPlugin.Panel {
      id: panelWidget
      anchors.right: parent.right
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      height: barWindow.implicitHeight
      bar: mockBar
      previewState: harness.isLiveMode ? "" : harness.previewStateName
      previewExpandDiagnostics: harness.expandDiag
      previewContentLoaded: true
      settings: harness.isLiveMode
        ? ({ binary: harness.liveBin, useDaemon: harness.liveUseDaemon })
        : ({})
    }
  }

  function findCardItem() {
    var flick = panelWidget.panelFlick
    if (!flick) return null
    var cur = flick
    // panelFlick -> keyCatcher -> contentLoader -> contentHolder -> card (BorderSurface)
    for (var i = 0; i < 4 && cur; i++) {
      cur = cur.parent
    }
    if (cur && cur.width >= flick.width && cur.height >= flick.height) return cur
    return flick
  }

  function effectiveDpr() {
    if (barWindow.screen && barWindow.screen.devicePixelRatio > 0) {
      return barWindow.screen.devicePixelRatio
    }
    if (barWindow.devicePixelRatio > 0) return barWindow.devicePixelRatio
    return 1
  }

  function auditHorizontalOverflow(container) {
    var count = 0
    var samples = []
    var maxW = container ? container.width : 0
    var tol = 2.0
    if (!container || maxW <= 0) return { count: 0, samples: [] }

    function walk(item, depth) {
      if (!item || depth > 24) return
      var kids = item.children
      if (!kids) return
      for (var i = 0; i < kids.length; i++) {
        var child = kids[i]
        if (!child) continue
        if (child.visible === false) continue
        if (typeof child.opacity === "number" && child.opacity <= 0.001) continue

        var w = typeof child.width === "number" ? child.width : 0
        var h = typeof child.height === "number" ? child.height : 0
        if (w > 0 && h > 0) {
          var p0 = child.mapToItem(container, 0, 0)
          var p1 = child.mapToItem(container, w, 0)
          var left = Math.min(p0.x, p1.x)
          var right = Math.max(p0.x, p1.x)
          if (left < -tol || right > maxW + tol) {
            count += 1
            if (samples.length < 8) {
              samples.push({
                type: String(child),
                text: (typeof child.text === "string" && child.text.length > 0) ? child.text.slice(0, 64) : "",
                left: Math.round(left * 10) / 10,
                right: Math.round(right * 10) / 10,
                width: Math.round(w * 10) / 10,
                height: Math.round(h * 10) / 10,
                containerWidth: Math.round(maxW * 10) / 10
              })
            }
          }
        }
        walk(child, depth + 1)
      }
    }

    walk(container, 0)
    return { count: count, samples: samples }
  }

  function buildMetrics() {
    var flick = panelWidget.panelFlick
    var col = panelWidget.panelColumn
    var card = findCardItem()
    var svc = liveServiceLoader.item
    var overflow = auditHorizontalOverflow(col)
    var flickH = flick ? flick.height : 0
    var flickContentH = flick ? flick.contentHeight : 0
    var scrollable = flickContentH > flickH + 1

    return {
      caseName: harness.caseName,
      mode: harness.isLiveMode ? "live" : "preview",
      screenWidth: barWindow.screen ? barWindow.screen.width : 0,
      screenHeight: barWindow.screen ? barWindow.screen.height : 0,
      dpr: effectiveDpr(),
      language: Commons.I18n.language,
      rightToLeft: Commons.I18n.rightToLeft,
      cardWidth: card ? Math.round(card.width * 10) / 10 : 0,
      cardHeight: card ? Math.round(card.height * 10) / 10 : 0,
      cardOpacity: card ? Math.round(card.opacity * 1000) / 1000 : 0,
      contentWidth: col ? Math.round(col.width * 10) / 10 : 0,
      contentHeight: col ? Math.round(col.implicitHeight * 10) / 10 : 0,
      flickWidth: flick ? Math.round(flick.width * 10) / 10 : 0,
      flickHeight: Math.round(flickH * 10) / 10,
      flickContentHeight: Math.round(flickContentH * 10) / 10,
      flickInteractive: flick ? !!flick.interactive : false,
      scrollable: scrollable,
      scrolledContentY: 0,
      overflowXCount: overflow.count,
      overflowSamples: overflow.samples,
      hasData: !!panelWidget.hasData,
      hasError: !!panelWidget.hasError,
      errorKey: String(panelWidget.errorKey || ""),
      pranaVersion: svc ? String(svc.pranaVersion || "") : "",
      supportsV3: svc ? !!svc.supportsV3 : !!panelWidget.supportsV3,
      fixSupported: svc ? !!svc.fixSupported : !!panelWidget.fixSupported,
      audioV3Supported: svc ? !!svc.audioV3Supported : false,
      displaySupported: svc ? !!svc.displaySupported : false,
      hasAudioSection: !!panelWidget.hasAudioSection,
      hasDisplaySection: !!panelWidget.hasDisplaySection,
      hasDiagnosticsSection: !!panelWidget.hasDiagnosticsSection,
      findingsCount: panelWidget.findings ? panelWidget.findings.length : 0,
      shotTop: "",
      shotMid: "",
      shotBottom: ""
    }
  }

  function finishWithMetrics(metrics) {
    console.log("HEADLESS_METRICS " + JSON.stringify(metrics))
    Qt.quit()
  }

  function grabCardToFile(targetPath, onDone) {
    if (!targetPath) {
      onDone(false)
      return
    }
    var card = findCardItem()
    if (!card || card.width <= 0 || card.height <= 0) {
      onDone(false)
      return
    }
    // Qt's Item.grabToImage already renders at the window's devicePixelRatio
    // (2x on HiDPI outputs, 1x on standard outputs).
    var ok = card.grabToImage(function(result) {
      var saved = result ? result.saveToFile(targetPath) : false
      onDone(!!saved)
    })
    if (!ok) onDone(false)
  }

  function beginCaptureSequence() {
    if (startedCapture) return
    startedCapture = true

    var metrics = buildMetrics()
    collectedMetrics = metrics

    grabCardToFile(harness.shotTopPath, function(savedTop) {
      if (savedTop) metrics.shotTop = harness.shotTopPath
      var flick = panelWidget.panelFlick
      if (metrics.scrollable && flick) {
        var maxY = Math.max(0, flick.contentHeight - flick.height)
        if (harness.shotMidPath) {
          var midY = Math.round(maxY * 0.56)
          if (panelWidget.audioSectionItem && panelWidget.panelColumn) {
            var audioTop = panelWidget.audioSectionItem.mapToItem(panelWidget.panelColumn, 0, 0).y
            midY = Math.max(0, Math.min(maxY, Math.round(audioTop - 165)))
          }
          flick.contentY = midY
          midScrollSettleTimer.restart()
        } else {
          flick.contentY = maxY
          scrollSettleTimer.restart()
        }
      } else {
        finishWithMetrics(metrics)
      }
    })
  }

  Timer {
    id: openTimer
    interval: 60
    running: true
    repeat: false
    onTriggered: {
      panelWidget.open()
      if (harness.isLiveMode) livePollTimer.start()
      else previewPollTimer.start()
    }
  }

  Timer {
    id: previewPollTimer
    interval: 100
    repeat: true
    onTriggered: {
      harness.previewPollCount += 1
      var card = harness.findCardItem()
      var col = panelWidget.panelColumn
      var ready = !!card && !!col && col.implicitHeight > 0 && card.opacity >= 0.99
      if (ready && harness.previewPollCount >= 5) {
        stop()
        finalSettleTimer.restart()
      } else if (harness.previewPollCount >= 40) {
        stop()
        finalSettleTimer.restart()
      }
    }
  }

  Timer {
    id: livePollTimer
    interval: 200
    repeat: true
    onTriggered: {
      harness.livePollCount += 1
      var svc = liveServiceLoader.item
      var settled = false
      if (svc) {
        var queuesIdle = (!svc._readOnlyQueue || svc._readOnlyQueue.length === 0)
          && (!svc._textCmdQueue || svc._textCmdQueue.length === 0)
          && !svc._activeReadOnly
          && !svc._activeTextCmd
        settled = !svc.initialLoading
          && !svc.refreshing
          && !svc.explainLoading
          && svc.pranaVersion !== ""
          && queuesIdle
      }
      if (settled) harness.liveIdleStreak += 1
      else harness.liveIdleStreak = 0

      if (harness.liveIdleStreak >= 2 || harness.livePollCount >= 30) {
        stop()
        finalSettleTimer.restart()
      }
    }
  }

  Timer {
    id: finalSettleTimer
    interval: 350
    repeat: false
    onTriggered: harness.beginCaptureSequence()
  }

  Timer {
    id: midScrollSettleTimer
    interval: 150
    repeat: false
    onTriggered: {
      var flick = panelWidget.panelFlick
      var metrics = harness.collectedMetrics
      harness.grabCardToFile(harness.shotMidPath, function(savedMid) {
        if (savedMid && metrics) metrics.shotMid = harness.shotMidPath
        if (flick && metrics && metrics.scrollable) {
          flick.contentY = Math.max(0, flick.contentHeight - flick.height)
          scrollSettleTimer.restart()
        } else {
          harness.finishWithMetrics(metrics)
        }
      })
    }
  }

  Timer {
    id: scrollSettleTimer
    interval: 150
    repeat: false
    onTriggered: {
      var flick = panelWidget.panelFlick
      var metrics = harness.collectedMetrics
      if (flick && metrics) {
        metrics.scrolledContentY = Math.round(flick.contentY * 10) / 10
      }
      if (harness.shotBottomPath && metrics && metrics.scrollable) {
        harness.grabCardToFile(harness.shotBottomPath, function(savedBottom) {
          if (savedBottom) metrics.shotBottom = harness.shotBottomPath
          harness.finishWithMetrics(metrics)
        })
      } else {
        harness.finishWithMetrics(metrics)
      }
    }
  }
}
QML

CURRENT_SCALE=""
set_monitor_scale() {
  local want_scale="$1"
  [[ $CURRENT_SCALE == "$want_scale" ]] && return 0

  hyprctl eval "hl.monitor({ output = \"HEADLESS-1\", mode = \"1920x1080@60\", position = \"auto\", scale = ${want_scale} })" >/dev/null
  local attempt
  for attempt in {1..40}; do
    if hyprctl -j monitors 2>/dev/null | jq -e --argjson s "$want_scale" \
      'any(.[]; .name == "HEADLESS-1" and ((.scale - $s) | fabs < 0.01))' >/dev/null 2>&1; then
      CURRENT_SCALE="$want_scale"
      sleep 0.1
      return 0
    fi
    sleep 0.05
  done
  echo "error: HEADLESS-1 failed to reach scale=${want_scale}" >&2
  hyprctl -j monitors >&2 || true
  exit 1
}

# Detect any QML/runtime warnings or errors in Quickshell log output.
extract_qml_problems() {
  local log_file="$1"
  grep -nE \
    '(^|\s)(WARN|ERROR|CRITICAL|FATAL)\b|ReferenceError|TypeError|SyntaxError|Binding loop|Unable to assign|Cannot assign|Cannot read propert|is not a function|QML [^:]+:|\bqmllint\b|file://[^ ]+\.qml:[0-9]+:' \
    "$log_file" \
    | grep -vF 'HEADLESS_METRICS ' \
    || true
}

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
SAVED_PNGS=()
SUMMARY_LINES=()

LAST_METRICS=""
LAST_LOG_FILE=""
LAST_QML_PROBLEMS=""

run_case() {
  local case_name="$1"
  local scale="$2"
  local lang_file="$3"
  local preview_state="$4"
  local expand_diag="$5"
  local live_bin="$6"
  local shot_top="$7"
  local shot_bottom="$8"
  local shot_mid="${9:-}"

  set_monitor_scale "$scale"

  local log_file="$STAGE/logs/${case_name}.log"
  rm -f "$log_file"
  [[ -n $shot_top ]] && rm -f "$shot_top"
  [[ -n $shot_mid ]] && rm -f "$shot_mid"
  [[ -n $shot_bottom ]] && rm -f "$shot_bottom"

  OMARCHY_PATH="$OMARCHY_PATH" \
  OMARCHY_LANGUAGE_FILE="$lang_file" \
  PRANA_CASE_NAME="$case_name" \
  PRANA_PREVIEW_STATE="$preview_state" \
  PRANA_EXPAND_DIAG="$expand_diag" \
  PRANA_LIVE_BIN="$live_bin" \
  PRANA_LIVE_USE_DAEMON="0" \
  PRANA_SHOT_TOP="$shot_top" \
  PRANA_SHOT_MID="$shot_mid" \
  PRANA_SHOT_BOTTOM="$shot_bottom" \
  QT_QPA_PLATFORMTHEME="" \
  QT_STYLE_OVERRIDE="" \
  QML2_IMPORT_PATH="$OMARCHY_PATH/shell${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}" \
  QML_IMPORT_PATH="$OMARCHY_PATH/shell${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}" \
    quickshell -p "$STAGE/config" --no-color >"$log_file" 2>&1 </dev/null &
  ACTIVE_QS_PID=$!

  local tick
  for tick in {1..150}; do
    if grep -q 'HEADLESS_METRICS ' "$log_file" 2>/dev/null; then
      break
    fi
    if ! kill -0 "$ACTIVE_QS_PID" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done

  # Allow brief clean exit after Qt.quit(), then terminate if still alive.
  for tick in {1..20}; do
    kill -0 "$ACTIVE_QS_PID" 2>/dev/null || break
    sleep 0.05
  done
  if kill -0 "$ACTIVE_QS_PID" 2>/dev/null; then
    kill -TERM "$ACTIVE_QS_PID" 2>/dev/null || true
    sleep 0.1
    kill -KILL "$ACTIVE_QS_PID" 2>/dev/null || true
  fi
  wait "$ACTIVE_QS_PID" 2>/dev/null || true
  ACTIVE_QS_PID=""

  LAST_LOG_FILE="$log_file"
  LAST_METRICS=$(sed -n 's/^.*HEADLESS_METRICS //p' "$log_file" | tail -n 1)
  LAST_QML_PROBLEMS=$(extract_qml_problems "$log_file")
}

verify_case() {
  local case_name="$1"
  local jq_expr="$2"
  local require_top_png="$3"
  local require_bottom_png="$4" # "always", "if_scrollable", or "never"

  local errors=()

  if [[ -z $LAST_METRICS ]]; then
    errors+=("no HEADLESS_METRICS output (Quickshell timed out or crashed)")
  elif ! jq -e . <<<"$LAST_METRICS" >/dev/null 2>&1; then
    errors+=("invalid JSON in HEADLESS_METRICS: $LAST_METRICS")
  fi

  if [[ -n $LAST_QML_PROBLEMS ]]; then
    errors+=("QML warnings/errors detected in Quickshell log")
  fi

  if [[ -n $LAST_METRICS ]] && jq -e . <<<"$LAST_METRICS" >/dev/null 2>&1; then
    if ! jq -e "$jq_expr" <<<"$LAST_METRICS" >/dev/null 2>&1; then
      errors+=("metric assertion failed: $jq_expr")
    fi

    local top_path mid_path bottom_path is_scrollable
    top_path=$(jq -r '.shotTop // ""' <<<"$LAST_METRICS")
    mid_path=$(jq -r '.shotMid // ""' <<<"$LAST_METRICS")
    bottom_path=$(jq -r '.shotBottom // ""' <<<"$LAST_METRICS")
    is_scrollable=$(jq -r '.scrollable' <<<"$LAST_METRICS")

    if [[ $require_top_png == "always" ]]; then
      if [[ -z $top_path || ! -s $top_path ]]; then
        errors+=("missing or empty top screenshot PNG")
      else
        SAVED_PNGS+=("$top_path")
      fi
    fi

    if [[ -n $mid_path && -s $mid_path ]]; then
      SAVED_PNGS+=("$mid_path")
    fi

    if [[ $require_bottom_png == "always" ]] || { [[ $require_bottom_png == "if_scrollable" && $is_scrollable == "true" ]]; }; then
      if [[ -z $bottom_path || ! -s $bottom_path ]]; then
        errors+=("missing or empty bottom screenshot PNG (scrollable=$is_scrollable)")
      else
        SAVED_PNGS+=("$bottom_path")
      fi
    fi
  fi

  if (( ${#errors[@]} == 0 )); then
    PASS_COUNT=$((PASS_COUNT + 1))
    local compact
    compact=$(jq -c '{screen: "\(.screenWidth)x\(.screenHeight)@\(.dpr)x", lang: .language, rtl: .rightToLeft, card: "\(.cardWidth)x\(.cardHeight)", flick: "\(.flickWidth)x\(.flickHeight)", contentH: .flickContentHeight, scrollable: .scrollable, scrolledY: .scrolledContentY, overflowX: .overflowXCount, v3: .supportsV3, ver: .pranaVersion}' <<<"$LAST_METRICS")
    printf 'PASS  %-20s %s\n' "$case_name" "$compact"
    SUMMARY_LINES+=("PASS  $case_name")
  else
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf 'FAIL  %-20s\n' "$case_name" >&2
    local e
    for e in "${errors[@]}"; do
      printf '      - %s\n' "$e" >&2
    done
    if [[ -n $LAST_METRICS ]]; then
      printf '      metrics: %s\n' "$LAST_METRICS" >&2
    fi
    if [[ -n $LAST_QML_PROBLEMS ]]; then
      printf '      qml log problems:\n' >&2
      sed 's/^/        /' <<<"$LAST_QML_PROBLEMS" >&2
    elif [[ -z $LAST_METRICS && -s $LAST_LOG_FILE ]]; then
      printf '      quickshell log tail:\n' >&2
      tail -n 60 "$LAST_LOG_FILE" | sed 's/^/        /' >&2
    fi
    SUMMARY_LINES+=("FAIL  $case_name")
  fi
}

echo "=== omarchy-prana headless layout harness ==="
echo "repo:        $REPO_ROOT"
echo "omarchy:     $OMARCHY_PATH"
echo "out-dir:     $OUT_DIR"
echo ""

# 1. triage-rich-2x (scale=2, English, expanded diagnostics)
run_case "triage-rich-2x" 2 "$LANG_EN_FILE" "triage-rich" 1 "" \
  "$OUT_DIR/triage-rich-2x-top.png" \
  "$OUT_DIR/triage-rich-2x-bottom.png" \
  "$OUT_DIR/triage-rich-2x-mid.png"
verify_case "triage-rich-2x" \
  '.language == "en" and .rightToLeft == false and .dpr == 2 and .scrollable == true and .flickInteractive == true and .scrolledContentY > 0 and .flickWidth > 300 and .flickHeight > 200 and .overflowXCount == 0' \
  "always" "always"

# 2. triage-rich-1x (scale=1, English, expanded diagnostics)
run_case "triage-rich-1x" 1 "$LANG_EN_FILE" "triage-rich" 1 "" \
  "$OUT_DIR/triage-rich-1x-top.png" \
  "$OUT_DIR/triage-rich-1x-bottom.png" \
  "$OUT_DIR/triage-rich-1x-mid.png"
verify_case "triage-rich-1x" \
  '.language == "en" and .rightToLeft == false and .dpr == 1 and .flickWidth > 300 and .flickHeight > 400 and .overflowXCount == 0 and ((.scrollable | not) or (.flickInteractive == true and .scrolledContentY > 0))' \
  "always" "if_scrollable"

# 3. triage-rich-ar-rtl (scale=2, Arabic RTL, expanded diagnostics)
run_case "triage-rich-ar-rtl" 2 "$LANG_AR_FILE" "triage-rich" 1 "" \
  "$OUT_DIR/triage-rich-ar-rtl-top.png" \
  "$OUT_DIR/triage-rich-ar-rtl-bottom.png" \
  "$OUT_DIR/triage-rich-ar-rtl-mid.png"
verify_case "triage-rich-ar-rtl" \
  '.language == "ar" and .rightToLeft == true and .dpr == 2 and .scrollable == true and .flickInteractive == true and .scrolledContentY > 0 and .flickWidth > 300 and .flickHeight > 200 and .overflowXCount == 0' \
  "always" "always"

# 4a. daemon-rich-2x (scale=2, English)
run_case "daemon-rich-2x" 2 "$LANG_EN_FILE" "daemon-rich" 0 "" \
  "$OUT_DIR/daemon-rich-2x.png" ""
verify_case "daemon-rich-2x" \
  '.language == "en" and .rightToLeft == false and .dpr == 2 and .contentWidth > 300 and .contentHeight > 200 and .flickWidth > 300 and .flickHeight > 200 and .overflowXCount == 0' \
  "always" "never"

# 4b. desktop-igpu-2x (scale=2, English)
run_case "desktop-igpu-2x" 2 "$LANG_EN_FILE" "desktop-igpu" 0 "" \
  "$OUT_DIR/desktop-igpu-2x.png" ""
verify_case "desktop-igpu-2x" \
  '.language == "en" and .rightToLeft == false and .dpr == 2 and .contentWidth > 300 and .contentHeight > 100 and .flickWidth > 300 and .flickHeight > 100 and .overflowXCount == 0' \
  "always" "never"

# 5. Live Service + Panel smoke checks
if (( SKIP_LIVE == 1 )); then
  SKIP_COUNT=$((SKIP_COUNT + 2))
  printf 'SKIP  %-20s (--skip-live specified)\n' "live-v03-2x"
  printf 'SKIP  %-20s (--skip-live specified)\n' "live-v02-2x"
else
  if [[ -x $V3_BIN ]]; then
    run_case "live-v03-2x" 2 "$LANG_EN_FILE" "" 0 "$V3_BIN" \
      "$OUT_DIR/live-v03-2x.png" ""
    verify_case "live-v03-2x" \
      '.hasData == true and .hasError == false and .supportsV3 == true and .audioV3Supported == true and .displaySupported == true and .flickWidth > 300 and .flickHeight > 100 and .overflowXCount == 0' \
      "always" "never"
  else
    SKIP_COUNT=$((SKIP_COUNT + 1))
    printf 'SKIP  %-20s (v3 binary not executable: %s)\n' "live-v03-2x" "$V3_BIN"
  fi

  if [[ -x $V2_BIN ]]; then
    run_case "live-v02-2x" 2 "$LANG_EN_FILE" "" 0 "$V2_BIN" \
      "$OUT_DIR/live-v02-2x.png" ""
    verify_case "live-v02-2x" \
      '.hasData == true and .hasError == false and .supportsV3 == false and .fixSupported == false and .audioV3Supported == false and .displaySupported == false and .flickWidth > 300 and .flickHeight > 100 and .overflowXCount == 0' \
      "always" "never"
  else
    SKIP_COUNT=$((SKIP_COUNT + 1))
    printf 'SKIP  %-20s (v2 binary not executable: %s)\n' "live-v02-2x" "$V2_BIN"
  fi
fi

echo ""
echo "=== Summary: pass=${PASS_COUNT} fail=${FAIL_COUNT} skip=${SKIP_COUNT} ==="
if (( ${#SAVED_PNGS[@]} > 0 )); then
  echo "Saved screenshots:"
  for png in "${SAVED_PNGS[@]}"; do
    printf '  %s\n' "$png"
  done
fi

(( FAIL_COUNT == 0 ))
