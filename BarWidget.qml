import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Omarchy shell bar widget for `prana` (Lenovo Yoga Pro 9 16IMH9 / 83DN).
//
// Data flow:
//   - One atomic `prana status --json` (schema_version: 2) probe populates
//     bounded, sanitized view models parsed in Model.js.
//   - If an older `prana` binary exits 2 (unknown `status` subcommand), the
//     widget automatically falls back to the legacy 4 read-only probes
//     (`doctor --json`, `ctl status --json`, `audio status --json`,
//     `gpu clients --json`).
//   - When the popup is open and `dgpu_client_count > 0`, `gpu clients --json`
//     fetches active PID details on demand.
//   - One serialized `controlProc` executes allowlisted `prana ctl` and
//     `prana audio set` mutations and parses structured stdout JSON errors.
//   - Zero idle background polling unless the user opts in via `refreshSeconds`.
BarWidget {
  id: root
  moduleName: "markgroves.prana"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Optional preview state for `omarchy agent look plugin --set previewState=...`
  // Values: "" (live), "healthy", "dgpu-battery", "alert"
  property string previewState: ""
  property bool popupOpen: false

  property var doctorData: null
  property var ctlData: null
  property var audioData: null
  property var gpuData: null
  // Store translation keys / exit codes / sanitized error fields rather than
  // pre-rendered strings so live Omarchy language switches re-translate errors.
  property string errorKey: ""
  property int controlErrorCode: 0
  property string controlErrorTag: ""
  property string controlErrorMessage: ""
  property bool statusGotOutput: false
  property bool doctorGotOutput: false
  property bool legacyFallback: false

  readonly property string pranaBinary: Model.resolveBinary(setting("binary", ""))
  readonly property int refreshSeconds: Model.clampRefreshSeconds(setting("refreshSeconds", 0))
  readonly property bool isPreview: previewState !== ""
  readonly property bool sessionLocked: !!(root.bar && root.bar.sessionLocked)

  readonly property bool refreshing: statusProc.running || doctorProc.running || ctlProc.running || audioProc.running || gpuProc.running || controlProc.running
  readonly property string dgpuStatus: gpuData ? gpuData.dgpuStatus : (doctorData ? doctorData.dgpuStatus : "unknown")
  readonly property bool discharging: doctorData ? doctorData.discharging : false
  readonly property int failCount: doctorData ? doctorData.failCount : 0
  readonly property int warnCount: doctorData ? doctorData.warnCount : 0
  readonly property string lastError: errorKey !== "" ? strings.t(errorKey) : ""
  readonly property string controlError: {
    if (controlErrorCode === 0) return ""
    var codeText = controlErrorTag !== ""
      ? controlErrorTag
      : Commons.I18n.formatNumber(controlErrorCode)
    if (controlErrorMessage !== "") {
      return strings.t("error.controlFailedDetail").arg(codeText).arg(controlErrorMessage)
    }
    return strings.t("error.controlFailed").arg(codeText)
  }
  readonly property bool hasError: errorKey !== ""
  readonly property bool urgentActive: Model.isUrgentState(dgpuStatus, discharging, failCount, hasError)

  function close() {
    popupOpen = false
  }

  function applyPreview() {
    statusProc.running = false
    doctorProc.running = false
    ctlProc.running = false
    audioProc.running = false
    gpuProc.running = false
    var snap = Model.previewSnapshot(previewState)
    doctorData = snap.doctor
    ctlData = snap.ctl
    audioData = snap.audio || null
    gpuData = snap.gpu
    errorKey = ""
    controlErrorCode = 0
    controlErrorTag = ""
    controlErrorMessage = ""
    legacyFallback = false
  }

  function refreshLegacy() {
    if (!doctorProc.running) {
      doctorGotOutput = false
      doctorProc.command = [root.pranaBinary, "doctor", "--json"]
      doctorProc.running = true
    }
    if (!ctlProc.running) {
      ctlProc.command = [root.pranaBinary, "ctl", "status", "--json"]
      ctlProc.running = true
    }
    if (!audioProc.running) {
      audioProc.command = [root.pranaBinary, "audio", "status", "--json"]
      audioProc.running = true
    }
    if (!gpuProc.running) {
      gpuProc.command = [root.pranaBinary, "gpu", "clients", "--json"]
      gpuProc.running = true
    }
  }

  function refreshGpuClientsOnly() {
    if (isPreview || gpuProc.running) return
    gpuProc.command = [root.pranaBinary, "gpu", "clients", "--json"]
    gpuProc.running = true
  }

  function refreshAll(preserveControlError) {
    if (previewState !== "") {
      applyPreview()
      return
    }
    if (!preserveControlError) {
      controlErrorCode = 0
      controlErrorTag = ""
      controlErrorMessage = ""
      legacyFallback = false
    }
    if (legacyFallback) {
      refreshLegacy()
      return
    }
    if (!statusProc.running) {
      statusGotOutput = false
      statusProc.command = [root.pranaBinary, "status", "--json"]
      statusProc.running = true
    }
  }

  // Invoked via BarWidget.broadcast() after a control command or IPC refresh so
  // every monitor's bar instance refreshes while keeping visible errors intact.
  function refreshFromSync() {
    refreshAll(true)
  }

  function ipcStateJson() {
    return Model.buildIpcStateJson(
      root.doctorData,
      root.ctlData,
      root.audioData,
      root.gpuData,
      root.hasError,
      root.legacyFallback
    )
  }

  function runControlCommand(argv) {
    if (isPreview || !argv || controlProc.running) return
    controlErrorCode = 0
    controlErrorTag = ""
    controlErrorMessage = ""
    controlProc.command = argv
    controlProc.running = true
  }

  function isKnobWritable(name) {
    return !!(ctlData && ctlData.writable && ctlData.writable[name] === true)
  }

  function formatPowerText() {
    if (!doctorData) return strings.t("subtitle.loading")
    var parts = []
    if (doctorData.batCapacity !== null) {
      parts.push(Commons.I18n.formatNumber(doctorData.batCapacity) + "%")
    }
    parts.push(doctorData.acOnline ? strings.t("label.acOnline") : strings.t("label.onBattery"))
    if (doctorData.discharging && doctorData.batPowerUw !== null && doctorData.batPowerUw > 0) {
      parts.push(strings.t("label.powerWatts").arg(Commons.I18n.formatNumber(doctorData.batPowerUw / 1000000.0, 1)))
    } else if (doctorData.batHealthX10 !== null) {
      parts.push(strings.t("label.batteryHealth").arg(Commons.I18n.formatNumber(doctorData.batHealthX10 / 10.0, 1)))
    }
    return parts.join(" · ")
  }

  function hasThermalsTelemetry() {
    if (!doctorData) return false
    var hasTemp = doctorData.pkgTempMc !== null && doctorData.pkgTempMc !== undefined
    var hasPl1 = doctorData.effectivePl1Uw !== null && doctorData.effectivePl1Uw !== undefined && doctorData.effectivePl1Uw > 0
    return hasTemp || hasPl1 || !!doctorData.thermaldClamp
  }

  function formatThermalsText() {
    if (!doctorData) return strings.t("label.thermalsNa")
    var parts = []
    if (doctorData.pkgTempMc !== null && doctorData.pkgTempMc !== undefined) {
      parts.push(strings.t("label.tempCelsius").arg(Commons.I18n.formatNumber(Math.round(doctorData.pkgTempMc / 1000.0))))
    }
    if (doctorData.effectivePl1Uw !== null && doctorData.effectivePl1Uw !== undefined && doctorData.effectivePl1Uw > 0) {
      parts.push(strings.t("label.pl1Watts").arg(Commons.I18n.formatNumber(doctorData.effectivePl1Uw / 1000000.0, 0)))
    }
    if (parts.length === 0) return strings.t("label.thermalsNa")
    return parts.join(" · ")
  }

  function formatChargeTypeText() {
    if (!doctorData || !doctorData.chargeType) return ""
    if (doctorData.chargeType === "Fast") {
      return strings.t("badge.rapidCharge").arg(doctorData.chargeType)
    }
    return doctorData.chargeType
  }

  function formatPpdDriftText() {
    if (!doctorData || !doctorData.ppdDrift) return ""
    if (doctorData.ppdProfile) {
      return strings.t("badge.ppdDrift").arg(doctorData.ppdProfile)
    }
    return strings.t("badge.ppdDriftGeneric")
  }

  function formatFansText() {
    if (!doctorData || doctorData.fan1Rpm === null || doctorData.fan2Rpm === null) {
      return strings.t("label.fansNa")
    }
    return strings.t("label.fansRpm")
      .arg(Commons.I18n.formatNumber(doctorData.fan1Rpm))
      .arg(Commons.I18n.formatNumber(doctorData.fan2Rpm))
  }

  function formatDgpuLabel() {
    if (dgpuStatus === "suspended") return strings.t("label.dgpuSuspended")
    if (dgpuStatus === "active") {
      return discharging ? strings.t("label.dgpuActiveBattery") : strings.t("label.dgpuActive")
    }
    return strings.t("label.dgpuUnknown")
  }

  function presetLabel(name) {
    var mapped = name === "low-power" ? "quiet" : name
    var key = "preset." + mapped
    var translated = strings.t(key)
    return translated === key ? name : translated
  }

  function audioModeLabel(name) {
    var key = "audio." + name
    var translated = strings.t(key)
    return translated === key ? name : translated
  }

  function audioModeIcon(name) {
    return name === "dynamic" ? Model.ICON_DYNAMIC : Model.ICON_MUSIC
  }

  // Every value passed into Omarchy's shared tooltip popup is neutralized with
  // Model.sanitizePlainText() to guard against markup-shaped CLI output.
  function buildTooltip() {
    if (hasError) {
      return Model.sanitizePlainText(strings.t("tooltip.error").arg(lastError), 160)
    }
    if (!doctorData) {
      return Model.sanitizePlainText(strings.t("tooltip.loading"), 160)
    }
    var prof = ctlData && ctlData.profile ? ctlData.profile : (doctorData.profile || "?")
    var batTxt = doctorData.batCapacity !== null
      ? (Commons.I18n.formatNumber(doctorData.batCapacity) + "%")
      : "?"
    if (failCount > 0 || warnCount > 0) {
      const counts = strings.t("label.healthSummary")
        .arg(Commons.I18n.formatNumber(doctorData.okCount))
        .arg(Commons.I18n.formatNumber(warnCount))
        .arg(Commons.I18n.formatNumber(failCount))
      return Model.sanitizePlainText(
        strings.t("tooltip.summaryWithWarn").arg(prof).arg(formatDgpuLabel()).arg(batTxt).arg(counts),
        160
      )
    }
    return Model.sanitizePlainText(
      strings.t("tooltip.summary").arg(prof).arg(formatDgpuLabel()).arg(batTxt),
      160
    )
  }

  onPreviewStateChanged: {
    if (previewState !== "") applyPreview()
    else refreshAll(false)
  }

  onPopupOpenChanged: {
    if (popupOpen) refreshAll(false)
  }

  Component.onCompleted: {
    if (previewState !== "") applyPreview()
    else refreshAll(false)
  }

  // Live refresh only while the popup card is open and the session is unlocked.
  Timer {
    id: openRefreshTimer
    interval: 5000
    repeat: true
    running: root.popupOpen && !root.isPreview && !root.sessionLocked
    onTriggered: root.refreshAll(true)
  }

  // Optional background refresh strictly opt-in via `refreshSeconds` setting.
  Timer {
    id: bgRefreshTimer
    interval: root.refreshSeconds * 1000
    repeat: true
    running: root.refreshSeconds > 0 && !root.popupOpen && !root.isPreview && !root.sessionLocked
    onTriggered: root.refreshAll(true)
  }

  ShellIpc {
    id: pranaIpc
    target: "markgroves.prana"

    function refresh(): void { root.broadcast("refreshFromSync") }
    function state(): string { return root.ipcStateJson() }
  }

  // Primary v2 atomic status probe (`prana status --json`).
  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseStatus(text)
        if (parsed) {
          root.statusGotOutput = true
          root.doctorData = parsed.doctor
          root.ctlData = parsed.ctl
          root.audioData = parsed.audio
          if (parsed.gpu.totalClients === 0) {
            root.gpuData = parsed.gpu
          } else {
            var prevClients = root.gpuData && Array.isArray(root.gpuData.clients)
              ? root.gpuData.clients
              : []
            var existingClients = prevClients.length > parsed.gpu.totalClients
              ? prevClients.slice(0, parsed.gpu.totalClients)
              : prevClients
            root.gpuData = {
              dgpuStatus: parsed.gpu.dgpuStatus,
              powerControl: parsed.gpu.powerControl,
              unreadablePids: parsed.gpu.unreadablePids,
              clients: existingClients,
              totalClients: parsed.gpu.totalClients,
              overflowCount: existingClients.length > 0
                ? Math.max(0, parsed.gpu.totalClients - existingClients.length)
                : 0
            }
            if (root.popupOpen) root.refreshGpuClientsOnly()
          }
          root.errorKey = ""
        } else if (text && text.trim().length > 0) {
          root.statusGotOutput = true
          root.errorKey = "error.invalidJson"
        }
      }
    }
    onExited: function(exitCode) {
      if (root.isPreview) return
      if (!root.statusGotOutput && exitCode === 2) {
        root.legacyFallback = true
        root.refreshLegacy()
        return
      }
      if (!root.statusGotOutput && exitCode !== 0) {
        root.errorKey = "error.binaryMissing"
      }
    }
  }

  // Legacy 4-probe fallback (used automatically when an older `prana` exits 2).
  Process {
    id: doctorProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseDoctor(text)
        if (parsed) {
          root.doctorGotOutput = true
          root.doctorData = parsed
          root.errorKey = ""
        } else if (text && text.trim().length > 0) {
          root.doctorGotOutput = true
          root.errorKey = "error.invalidJson"
        }
      }
    }
    onExited: function(exitCode) {
      if (root.isPreview) return
      if (!root.doctorGotOutput && exitCode !== 0) {
        root.errorKey = "error.binaryMissing"
      }
    }
  }

  Process {
    id: ctlProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseCtlStatus(text)
        if (parsed) root.ctlData = parsed
      }
    }
  }

  Process {
    id: audioProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseAudioStatus(text)
        if (parsed) root.audioData = parsed
      }
    }
  }

  Process {
    id: gpuProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseGpuClients(text)
        if (parsed) {
          if (root.gpuData) {
            parsed.powerControl = root.gpuData.powerControl || ""
            parsed.unreadablePids = root.gpuData.unreadablePids || 0
          }
          root.gpuData = parsed
        }
      }
    }
  }

  Process {
    id: controlProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsedErr = Model.parseControlError(text, root.controlErrorCode || 1)
        if (parsedErr) {
          root.controlErrorTag = parsedErr.code
          root.controlErrorMessage = parsedErr.message
        }
      }
    }
    onExited: function(exitCode) {
      if (root.isPreview) return
      if (exitCode !== 0) {
        root.controlErrorCode = exitCode
      } else {
        root.controlErrorCode = 0
        root.controlErrorTag = ""
        root.controlErrorMessage = ""
      }
      root.broadcast("refreshFromSync")
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Model.barIconGlyph(root.dgpuStatus, root.failCount, root.hasError)
    active: root.urgentActive
    tooltipText: root.buildTooltip()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refreshAll(false)
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(330))
    contentHeight: popup.fittedContentHeight(contentCol.implicitHeight)

    Column {
      id: contentCol
      width: parent.width
      spacing: Style.space(8)

      // Header row
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Column {
          Layout.fillWidth: true
          spacing: Style.space(2)

          PlainText {
            width: parent.width
            text: strings.t("title")
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          PlainText {
            width: parent.width
            text: !root.doctorData
              ? strings.t("subtitle.loading")
              : (root.doctorData.bios
                  ? strings.t("subtitle.modelBios").arg(root.doctorData.model).arg(root.doctorData.bios)
                  : strings.t("subtitle.modelOnly").arg(root.doctorData.model))
            font.pixelSize: Style.font.caption
            opacity: 0.72
          }
        }

        Button {
          iconText: Model.ICON_REFRESH
          iconSpinning: root.refreshing
          foreground: Commons.Color.popups.text
          tooltipText: Model.sanitizePlainText(strings.t("action.refresh"), 80)
          bordered: true
          onClicked: root.refreshAll(false)
        }
      }

      PlainText {
        visible: root.hasError
        width: parent.width
        text: root.lastError
        color: Commons.Color.urgent
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }

      PanelSeparator {
        foreground: Commons.Color.popups.text
      }

      // Telemetry section
      PanelSectionHeader {
        text: strings.t("section.telemetry")
        foreground: Commons.Color.popups.text
      }

      GridLayout {
        width: parent.width
        columns: 2
        columnSpacing: Style.space(10)
        rowSpacing: Style.space(4)

        PlainText {
          text: strings.t("label.battery")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          text: root.formatPowerText()
          font.pixelSize: Style.font.caption
        }

        PlainText {
          visible: !!(root.doctorData && root.doctorData.chargeType)
          text: strings.t("label.chargeType")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          visible: !!(root.doctorData && root.doctorData.chargeType)
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          color: (root.doctorData && root.doctorData.chargeType === "Fast")
            ? Commons.Color.urgent
            : Commons.Color.popups.text
          text: root.formatChargeTypeText()
          font.pixelSize: Style.font.caption
        }

        PlainText {
          visible: root.hasThermalsTelemetry()
          text: strings.t("label.thermals")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          visible: root.hasThermalsTelemetry()
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          color: (root.doctorData && root.doctorData.thermaldClamp)
            ? Commons.Color.urgent
            : Commons.Color.popups.text
          text: root.formatThermalsText()
          font.pixelSize: Style.font.caption
        }

        PlainText {
          text: strings.t("label.fans")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          text: root.formatFansText()
          font.pixelSize: Style.font.caption
        }

        PlainText {
          text: strings.t("label.profile")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          text: {
            var p = root.ctlData && root.ctlData.profile ? root.ctlData.profile : (root.doctorData ? root.doctorData.profile : "?")
            var epp = root.ctlData && root.ctlData.eppSummary ? (" · " + root.ctlData.eppSummary) : ""
            return p + epp
          }
          font.pixelSize: Style.font.caption
        }

        PlainText {
          text: strings.t("label.health")
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }
        PlainText {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignRight
          color: root.failCount > 0 ? Commons.Color.urgent : Commons.Color.popups.text
          text: root.doctorData
            ? strings.t("label.healthSummary")
                .arg(Commons.I18n.formatNumber(root.doctorData.okCount))
                .arg(Commons.I18n.formatNumber(root.warnCount))
                .arg(Commons.I18n.formatNumber(root.failCount))
            : "…"
          font.pixelSize: Style.font.caption
        }
      }

      // Status warning badges (thermald clamp / PPD drift)
      RowLayout {
        visible: !!(root.doctorData && (root.doctorData.thermaldClamp || root.doctorData.ppdDrift))
        width: parent.width
        spacing: Style.space(6)

        PlainText {
          visible: !!(root.doctorData && root.doctorData.thermaldClamp)
          text: strings.t("badge.thermalClamp")
          color: Commons.Color.urgent
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        PlainText {
          visible: !!(root.doctorData && root.doctorData.ppdDrift)
          text: root.formatPpdDriftText()
          color: Commons.Color.urgent
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      PanelSeparator {
        visible: root.ctlData !== null
        foreground: Commons.Color.popups.text
      }

      // Controls section (opt-in writable sysfs knobs via `prana ctl`)
      PanelSectionHeader {
        visible: root.ctlData !== null
        text: strings.t("section.controls")
        foreground: Commons.Color.popups.text
      }

      RowLayout {
        visible: root.ctlData !== null && (root.ctlData.supportsPresets || root.ctlData.profileChoices.length > 0)
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.ctlData
            ? (root.ctlData.supportsPresets ? root.ctlData.presetChoices : root.ctlData.profileChoices)
            : []
          delegate: Button {
            required property string modelData
            Layout.fillWidth: true
            text: root.presetLabel(modelData)
            foreground: Commons.Color.popups.text
            fontSize: Style.font.caption
            bordered: true
            selected: root.ctlData !== null && (
              root.ctlData.supportsPresets
                ? root.ctlData.activePreset === modelData
                : root.ctlData.profile === modelData
            )
            enabled: (
              root.ctlData !== null && root.ctlData.supportsPresets
                ? (root.isKnobWritable("platform_profile") && root.isKnobWritable("cpu_epp"))
                : root.isKnobWritable("platform_profile")
            ) && !controlProc.running
            opacity: enabled || selected ? 1.0 : 0.55
            onClicked: {
              if (!root.ctlData) return
              var cmd = root.ctlData.supportsPresets
                ? Model.buildPresetCommand(root.pranaBinary, modelData)
                : Model.buildProfileCommand(root.pranaBinary, modelData)
              root.runControlCommand(cmd)
            }
          }
        }
      }

      GridLayout {
        visible: root.ctlData !== null
        width: parent.width
        columns: 2
        columnSpacing: Style.space(6)
        rowSpacing: Style.space(6)

        Button {
          Layout.fillWidth: true
          iconText: Model.ICON_CONSERVE
          text: strings.t("control.conservation")
          foreground: Commons.Color.popups.text
          fontSize: Style.font.caption
          bordered: true
          selected: !!(root.ctlData && root.ctlData.conservation)
          enabled: root.isKnobWritable("conservation_mode") && !controlProc.running
          opacity: enabled || selected ? 1.0 : 0.55
          onClicked: root.runControlCommand(Model.buildToggleCommand(root.pranaBinary, "conservation", !(root.ctlData && root.ctlData.conservation)))
        }

        Button {
          Layout.fillWidth: true
          iconText: Model.ICON_CAMERA
          text: strings.t("control.camera")
          foreground: Commons.Color.popups.text
          fontSize: Style.font.caption
          bordered: true
          selected: !!(root.ctlData && root.ctlData.camera)
          enabled: root.isKnobWritable("camera_power") && !controlProc.running
          opacity: enabled || selected ? 1.0 : 0.55
          onClicked: root.runControlCommand(Model.buildToggleCommand(root.pranaBinary, "camera", !(root.ctlData && root.ctlData.camera)))
        }

        Button {
          Layout.fillWidth: true
          iconText: Model.ICON_FNLOCK
          text: strings.t("control.fnLock")
          foreground: Commons.Color.popups.text
          fontSize: Style.font.caption
          bordered: true
          selected: !!(root.ctlData && root.ctlData.fnLock)
          enabled: root.isKnobWritable("fn_lock") && !controlProc.running
          opacity: enabled || selected ? 1.0 : 0.55
          onClicked: root.runControlCommand(Model.buildToggleCommand(root.pranaBinary, "fn-lock", !(root.ctlData && root.ctlData.fnLock)))
        }

        Button {
          Layout.fillWidth: true
          iconText: Model.ICON_USB
          text: strings.t("control.usbCharging")
          foreground: Commons.Color.popups.text
          fontSize: Style.font.caption
          bordered: true
          selected: !!(root.ctlData && root.ctlData.usbCharging)
          enabled: root.isKnobWritable("usb_charging") && !controlProc.running
          opacity: enabled || selected ? 1.0 : 0.55
          onClicked: root.runControlCommand(Model.buildToggleCommand(root.pranaBinary, "usb-charging", !(root.ctlData && root.ctlData.usbCharging)))
        }
      }

      Button {
        visible: root.ctlData !== null
        width: parent.width
        iconText: Model.ICON_KBD
        text: root.ctlData
          ? strings.t("control.kbdLight")
              .arg(Commons.I18n.formatNumber(root.ctlData.kbdBrightness))
              .arg(Commons.I18n.formatNumber(root.ctlData.kbdMaxBrightness))
          : ""
        foreground: Commons.Color.popups.text
        fontSize: Style.font.caption
        bordered: true
        selected: !!(root.ctlData && root.ctlData.kbdBrightness > 0)
        enabled: root.isKnobWritable("kbd_backlight") && !!(root.ctlData && root.ctlData.kbdMaxBrightness > 0) && !controlProc.running
        opacity: enabled || selected ? 1.0 : 0.55
        onClicked: {
          if (!root.ctlData) return
          var next = Model.nextKbdLevel(root.ctlData.kbdBrightness, root.ctlData.kbdMaxBrightness)
          root.runControlCommand(Model.buildKbdCommand(root.pranaBinary, next, root.ctlData.kbdMaxBrightness))
        }
      }

      PlainText {
        visible: root.ctlData !== null && !root.ctlData.anyWritable
        width: parent.width
        text: strings.t("control.readOnlyHint")
        font.pixelSize: Style.font.caption
        opacity: 0.65
        wrapMode: Text.Wrap
      }

      PlainText {
        visible: root.controlError !== ""
        width: parent.width
        text: root.controlError
        color: Commons.Color.urgent
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }

      PanelSeparator {
        visible: !!(root.audioData && root.audioData.ready)
        foreground: Commons.Color.popups.text
      }

      // Speaker Dolby tuning section (`prana audio set music|dynamic`)
      PanelSectionHeader {
        visible: !!(root.audioData && root.audioData.ready)
        text: strings.t("section.speakers")
        foreground: Commons.Color.popups.text
      }

      RowLayout {
        visible: !!(root.audioData && root.audioData.ready)
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.audioData ? root.audioData.availableModes : []
          delegate: Button {
            required property string modelData
            Layout.fillWidth: true
            iconText: root.audioModeIcon(modelData)
            text: root.audioModeLabel(modelData)
            foreground: Commons.Color.popups.text
            fontSize: Style.font.caption
            bordered: true
            selected: !!(root.audioData && root.audioData.activeMode === modelData)
            enabled: !controlProc.running
            opacity: enabled || selected ? 1.0 : 0.55
            onClicked: {
              if (root.audioData && root.audioData.activeMode === modelData) return
              root.runControlCommand(Model.buildAudioModeCommand(root.pranaBinary, modelData))
            }
          }
        }
      }

      PanelSeparator {
        foreground: Commons.Color.popups.text
      }

      // Discrete GPU section
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        PanelSectionHeader {
          Layout.fillWidth: true
          text: strings.t("section.gpu")
          foreground: Commons.Color.popups.text
        }

        PlainText {
          text: root.formatDgpuLabel()
          font.pixelSize: Style.font.caption
          font.bold: root.dgpuStatus === "active"
          color: (root.dgpuStatus === "active" && root.discharging) ? Commons.Color.urgent : Commons.Color.popups.text
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(3)

        PlainText {
          visible: !root.gpuData || root.gpuData.totalClients === 0
          width: parent.width
          text: strings.t("label.noClients")
          font.pixelSize: Style.font.caption
          opacity: 0.65
        }

        PlainText {
          visible: !!(root.gpuData && root.gpuData.totalClients > 0)
          width: parent.width
          text: root.gpuData
            ? strings.tn("label.clientsCount", root.gpuData.totalClients)
                .arg(Commons.I18n.formatNumber(root.gpuData.totalClients))
            : ""
          font.pixelSize: Style.font.caption
          opacity: 0.72
        }

        Repeater {
          model: root.gpuData ? root.gpuData.clients : []
          delegate: PlainText {
            required property var modelData
            width: parent.width
            text: strings.t("label.clientRow")
              .arg(modelData.comm)
              .arg(Commons.I18n.formatNumber(modelData.pid))
            font.pixelSize: Style.font.caption
          }
        }

        PlainText {
          visible: !!(root.gpuData && root.gpuData.overflowCount > 0)
          width: parent.width
          text: root.gpuData
            ? strings.t("label.clientsOverflow").arg(Commons.I18n.formatNumber(root.gpuData.overflowCount))
            : ""
          font.pixelSize: Style.font.caption
          opacity: 0.65
        }
      }

      PanelSeparator {
        visible: !!(root.doctorData && root.doctorData.findings.length > 0)
        foreground: Commons.Color.popups.text
      }

      // Diagnostics findings (warn/fail only)
      PanelSectionHeader {
        visible: !!(root.doctorData && root.doctorData.findings.length > 0)
        text: strings.t("section.findings")
        foreground: Commons.Color.popups.text
      }

      Column {
        visible: !!(root.doctorData && root.doctorData.findings.length > 0)
        width: parent.width
        spacing: Style.space(3)

        Repeater {
          model: root.doctorData ? root.doctorData.findings : []
          delegate: PlainText {
            required property var modelData
            width: parent.width
            text: strings.t(modelData.severity === "fail" ? "finding.fail" : "finding.warn").arg(modelData.title)
            color: modelData.severity === "fail" ? Commons.Color.urgent : Commons.Color.popups.text
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }
      }
    }
  }
}
