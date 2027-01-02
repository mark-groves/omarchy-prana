import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "components" as PranaUi

// Native Omarchy Panel entry point for `markgroves.prana`.
//
// Owns the bar button (`BarIconButton`) and lazy `KeyboardPanel` UI while
// delegating state, daemon streaming, CLI fallback, and IPC to `Service.qml`.
// Degrades gracefully when `bar` or `svc` is null (e.g. standalone preview via
// `omarchy agent look plugin --set previewState=...`).
Panel {
  id: panelRoot
  moduleName: "markgroves.prana"
  ipcTarget: "markgroves.prana"
  manageIpc: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property real openPanelIndicatorWidth: button.labelText !== "" && !button.vertical
    ? button.paintedContentWidth
    : 0

  // Optional synthetic state for `omarchy agent look plugin --set previewState=...`
  // Values: "" (live), "healthy", "dgpu-battery", "alert", "daemon-rich",
  //         "triage-rich", "desktop-igpu", "loading", "error"
  property string previewState: ""
  // Forces lazy KeyboardPanel content to instantiate during automated previews.
  property bool previewContentLoaded: false
  // Expands diagnostic causal chains during automated layout previews.
  property bool previewExpandDiagnostics: false
  onPreviewContentLoadedChanged: if (previewContentLoaded) panel.ensureContent()

  // Shared background service singleton (null in standalone look previews).
  readonly property var svc: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor("markgroves.prana")
    : null

  property bool _countedOpen: false
  property var _registeredSvc: null
  property int selectedTtlMinutes: 0
  property bool _ttlUserPicked: false
  property string chartMetric: "watts"
  property double nowWallMs: Date.now()
  property string pendingRestartAudioMode: ""
  readonly property bool confirmAudioRestartOpen: pendingRestartAudioMode !== ""

  // Lazy content aliases (null until the panel is opened the first time).
  readonly property Item panelFlick: panel.loadedContent ? panel.loadedContent.panelFlick : null
  readonly property Item panelColumn: panel.loadedContent ? panel.loadedContent.panelColumn : null
  readonly property Item diagnosticsSectionItem: panel.loadedContent ? panel.loadedContent.diagnosticsSectionItem : null
  readonly property Item audioSectionItem: panel.loadedContent ? panel.loadedContent.audioSectionItem : null
  readonly property Item actionFooterItem: panel.loadedContent ? panel.loadedContent.actionFooterItem : null

  // Theme-qualified palette bindings (Qt 6.12 requires Commons.Color.*).
  readonly property color foreground: Commons.Color.popups.text
  readonly property color background: Commons.Color.popups.background
  readonly property color accent: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Preview / live unified data bindings.
  readonly property bool isPreview: previewState !== ""
  readonly property var previewData: isPreview ? Model.previewSnapshot(previewState) : null

  readonly property var doctorData: isPreview
    ? (previewData ? (previewData.doctor || null) : null)
    : (svc ? svc.doctorData : null)
  readonly property var ctlData: isPreview
    ? (previewData ? (previewData.ctl || null) : null)
    : (svc ? svc.ctlData : null)
  readonly property var audioData: isPreview
    ? (previewData ? (previewData.audio || null) : null)
    : (svc ? svc.audioData : null)
  readonly property var gpuData: isPreview
    ? (previewData ? (previewData.gpu || null) : null)
    : (svc ? svc.gpuData : null)

  readonly property bool initialLoading: isPreview
    ? (previewState === "loading" || !!(previewData && previewData.initialLoading))
    : (svc ? !!svc.initialLoading : true)
  readonly property bool refreshing: isPreview ? false : (svc ? !!svc.refreshing : false)
  readonly property bool hasData: doctorData !== null
  readonly property string errorKey: isPreview
    ? (previewData && previewData.errorKey ? String(previewData.errorKey) : (previewState === "error" ? "error.binaryMissing" : ""))
    : (svc && svc.errorKey ? String(svc.errorKey) : "")
  readonly property string errorDetail: isPreview
    ? (previewData && previewData.errorDetail ? String(previewData.errorDetail) : "")
    : (svc && svc.errorDetail ? String(svc.errorDetail) : "")
  readonly property bool hasError: isPreview
    ? (previewState === "error" || !!(previewData && previewData.hasError) || errorKey !== "")
    : (svc ? !!svc.hasError : false)

  readonly property int controlErrorCode: isPreview ? 0 : (svc ? Number(svc.controlErrorCode || 0) : 0)
  readonly property string controlErrorTag: isPreview ? "" : (svc && svc.controlErrorTag ? String(svc.controlErrorTag) : "")
  readonly property string controlErrorMessage: isPreview ? "" : (svc && svc.controlErrorMessage ? String(svc.controlErrorMessage) : "")

  readonly property bool daemonConnected: isPreview
    ? !!(previewData && previewData.daemonConnected)
    : (svc ? !!svc.daemonConnected : false)
  readonly property var ringSamples: isPreview
    ? (previewData && Array.isArray(previewData.ringSamples) ? previewData.ringSamples : [])
    : (svc && Array.isArray(svc.ringSamples) ? svc.ringSamples : [])
  readonly property var leases: isPreview
    ? (previewData && Array.isArray(previewData.leases) ? previewData.leases : [])
    : (svc && Array.isArray(svc.leases) ? svc.leases : [])
  readonly property var policyStatus: isPreview
    ? (previewData ? (previewData.policyStatus || null) : null)
    : (svc ? svc.policyStatus : null)
  readonly property double refMonotonicNs: isPreview
    ? (previewData && previewData.refMonotonicNs ? Number(previewData.refMonotonicNs) : 0)
    : (svc ? Number(svc.refMonotonicNs || 0) : 0)
  readonly property double refWallMs: isPreview
    ? (previewData && previewData.refWallMs ? Number(previewData.refWallMs) : nowWallMs)
    : (svc ? Number(svc.refWallMs || 0) : 0)
  readonly property var scenes: isPreview
    ? (previewData && Array.isArray(previewData.scenes) ? previewData.scenes : [])
    : (svc && Array.isArray(svc.scenes) ? svc.scenes : [])
  readonly property string activeSceneName: isPreview
    ? (previewData && previewData.activeSceneName ? String(previewData.activeSceneName) : "")
    : (svc && svc.activeSceneName ? String(svc.activeSceneName) : "")
  readonly property var pendingControls: isPreview
    ? ({})
    : (svc && svc.pendingControls ? svc.pendingControls : ({}))

  // Phase 3 triage, audio v3, display, and capability bindings.
  readonly property bool supportsV3: isPreview
    ? (previewData && previewData.supportsV3 !== undefined ? !!previewData.supportsV3 : true)
    : (svc ? !!svc.supportsV3 : true)
  readonly property bool explainSupported: isPreview
    ? true
    : (svc ? (svc.explainSupported !== false) : true)
  readonly property bool fixSupported: isPreview
    ? supportsV3
    : (svc ? !!svc.fixSupported : true)
  readonly property var explainData: isPreview
    ? (previewData ? (previewData.explain || null) : null)
    : (svc ? svc.explainData : null)
  readonly property bool explainLoading: isPreview
    ? false
    : (svc ? !!svc.explainLoading : false)
  readonly property var audioHealthData: isPreview
    ? (previewData ? (previewData.audioHealth || null) : null)
    : (svc ? svc.audioHealthData : null)
  readonly property var audioBtData: isPreview
    ? (previewData ? (previewData.audioBt || null) : null)
    : (svc ? svc.audioBtData : null)
  readonly property var audioListData: isPreview
    ? (previewData ? (previewData.audioList || null) : null)
    : (svc ? svc.audioListData : null)
  readonly property var displayData: isPreview
    ? (previewData ? (previewData.displayStatus || null) : null)
    : (svc ? svc.displayData : null)
  readonly property string activeDisplayMode: {
    if (isPreview) {
      if (previewData && previewData.activeDisplayMode) return String(previewData.activeDisplayMode)
      return doctorData && doctorData.acOnline ? "ac" : "battery"
    }
    if (svc && svc.activeDisplayMode) return String(svc.activeDisplayMode)
    return doctorData && doctorData.acOnline ? "ac" : "battery"
  }
  readonly property string lastBundlePath: isPreview
    ? (previewData && previewData.lastBundlePath ? String(previewData.lastBundlePath) : "")
    : (svc && svc.lastBundlePath ? String(svc.lastBundlePath) : "")

  // Settings & derived telemetry flags.
  readonly property string showBarMetric: typeof Model.normalizeBarMetric === "function"
    ? Model.normalizeBarMetric(setting("showBarMetric", "off"))
    : String(setting("showBarMetric", "off") || "off")
  readonly property int defaultLeaseMinutes: {
    var raw = Number(setting("defaultLeaseMinutes", 30))
    if (!isFinite(raw)) return 30
    return Math.max(5, Math.min(240, Math.round(raw)))
  }
  readonly property var ttlBuckets: typeof Model.buildTtlBuckets === "function"
    ? Model.buildTtlBuckets(defaultLeaseMinutes)
    : [0, 15, 30, 60]
  onTtlBucketsChanged: {
    if (Array.isArray(ttlBuckets) && ttlBuckets.indexOf(selectedTtlMinutes) < 0) {
      selectedTtlMinutes = selectedTtlMinutes > 0 && ttlBuckets.indexOf(defaultLeaseMinutes) >= 0
        ? defaultLeaseMinutes
        : 0
    }
  }
  readonly property var chartMetrics: ["watts", "temp", "fans", "dgpu"]
  readonly property int effectiveTtlMinutes: daemonConnected ? selectedTtlMinutes : 0

  readonly property string dgpuStatus: gpuData && gpuData.dgpuStatus
    ? String(gpuData.dgpuStatus)
    : (doctorData && doctorData.dgpuStatus ? String(doctorData.dgpuStatus) : "unknown")
  readonly property bool discharging: !!(doctorData && doctorData.discharging)
  readonly property int failCount: doctorData ? Number(doctorData.failCount || 0) : 0
  readonly property int warnCount: doctorData ? Number(doctorData.warnCount || 0) : 0
  readonly property var findings: doctorData && Array.isArray(doctorData.findings) ? doctorData.findings : []

  readonly property bool hasBattery: {
    if (!doctorData) return false
    if (doctorData.batteryCount !== undefined && doctorData.batteryCount !== null) {
      return Number(doctorData.batteryCount) > 0
    }
    return doctorData.batCapacity !== null && doctorData.batCapacity !== undefined
  }
  readonly property bool hasDgpu: {
    if (!hasData) return false
    if (gpuData && (gpuData.present === false || gpuData.dgpuPresent === false)) return false
    if (doctorData && doctorData.dgpuPresent === false) return false
    return gpuData !== null
  }
  readonly property var pkgTempC: doctorData && doctorData.pkgTempMc !== null && doctorData.pkgTempMc !== undefined
    ? (Number(doctorData.pkgTempMc) / 1000.0)
    : null
  readonly property real maxFanRpm: {
    if (!doctorData) return 0
    var f1 = doctorData.fan1Rpm !== null && doctorData.fan1Rpm !== undefined ? Number(doctorData.fan1Rpm) : 0
    var f2 = doctorData.fan2Rpm !== null && doctorData.fan2Rpm !== undefined ? Number(doctorData.fan2Rpm) : 0
    return Math.max(0, Math.max(f1, f2))
  }

  readonly property bool hasPolicyStatus: !!(policyStatus && (policyStatus.loaded === true || policyRuleCount > 0))
  readonly property int policyRuleCount: {
    if (!policyStatus) return 0
    if (policyStatus.ruleCount !== undefined && policyStatus.ruleCount !== null) {
      return Math.max(0, Math.floor(Number(policyStatus.ruleCount) || 0))
    }
    if (Array.isArray(policyStatus.rules)) return policyStatus.rules.length
    return 0
  }

  readonly property string severity: {
    if (typeof Model.severityTier === "function") {
      return Model.severityTier(doctorData, gpuData, hasError)
    }
    if (Model.isUrgentState(dgpuStatus, discharging, failCount, hasError, doctorData ? doctorData.pkgTempMc : null)) {
      return "urgent"
    }
    if (warnCount > 0 || (doctorData && (doctorData.thermaldClamp || doctorData.ppdDrift || doctorData.usbPdUnderpowered))) {
      return "warning"
    }
    return "normal"
  }

  readonly property string lastError: formatErrorKey(errorKey)
  readonly property string controlError: {
    if (controlErrorCode === 0) return ""
    var codeText = controlErrorTag !== ""
      ? controlErrorTag
      : Commons.I18n.formatNumber(controlErrorCode)
    if (controlErrorMessage !== "") {
      return Model.formatTemplate(strings.t("error.controlFailedDetail"), [codeText, controlErrorMessage])
    }
    return strings.t("error.controlFailed").arg(codeText)
  }

  // Control state helpers with optimistic overlay.
  readonly property bool canWritePresets: {
    if (!ctlData) return false
    if (ctlData.supportsPresets) return isKnobWritable("platform_profile") && isKnobWritable("cpu_epp")
    return isKnobWritable("platform_profile")
  }
  readonly property string effectivePreset: {
    if (!ctlData) return ""
    if (ctlData.supportsPresets) {
      return String(optimistic("preset", ctlData.activePreset || ""))
    }
    return String(optimistic("profile", optimistic("platform_profile", ctlData.profile || "")))
  }
  readonly property bool isAnyScenePending: {
    if (!pendingControls) return false
    for (var k in pendingControls) {
      if (pendingControls[k] === true && (k === "scene" || k.indexOf("scene:") === 0)) return true
    }
    return false
  }
  readonly property string effectiveAudioMode: {
    var baseMode = ""
    if (audioListData && audioListData.active) baseMode = String(audioListData.active)
    else if (audioData && audioData.activeMode) baseMode = String(audioData.activeMode)
    return String(optimistic("audio_mode", baseMode))
  }

  readonly property bool audioBtHasSelectableCodecs: {
    if (!audioBtData || !audioBtData.devices || typeof audioBtData.devices.length !== "number" || audioBtData.devices.length === 0) {
      return false
    }
    var primaryDev = null
    for (var i = 0; i < audioBtData.devices.length; i++) {
      if (audioBtData.devices[i] && audioBtData.devices[i].hfpStuckWarning === true) {
        primaryDev = audioBtData.devices[i]
        break
      }
    }
    if (!primaryDev) primaryDev = audioBtData.devices[0] || null
    if (!primaryDev || !primaryDev.availableCodecOptions || typeof primaryDev.availableCodecOptions.length !== "number") {
      return false
    }
    return primaryDev.availableCodecOptions.length > 0
  }

  readonly property bool hasAudioSection: {
    if (!hasData) return false
    var btStuck = !!(audioBtData && audioBtData.hasStuckDevice)
      || !!(audioHealthData && Number(audioHealthData.btHfpStuckCount || 0) > 0)
    var healthWarn = !!(audioHealthData
      && (audioHealthData.dummyOutputActive === true
        || Number(audioHealthData.totalXruns || 0) > 0
        || Number(audioHealthData.totalErrors || 0) > 0))
    var hasListPresets = !!(audioListData && audioListData.presets && typeof audioListData.presets.length === "number" && audioListData.presets.length > 0)
    var hasLegacySpeakers = !!(audioData && audioData.ready && audioData.availableModes && typeof audioData.availableModes.length === "number" && audioData.availableModes.length > 0)
    return btStuck || healthWarn || audioBtHasSelectableCodecs || hasListPresets || hasLegacySpeakers
  }

  readonly property bool hasDisplaySection: hasData && !!(displayData && (displayData.primary || displayData.anyDgpuWired))

  readonly property bool hasDiagnosticsSection: {
    if (!hasData) return false
    if (findings && typeof findings.length === "number" && findings.length > 0) return true
    if (explainLoading) return true
    if (explainData) {
      if (explainData.chains && typeof explainData.chains.length === "number" && explainData.chains.length > 0) return true
      if (explainData.observabilityGaps && typeof explainData.observabilityGaps.length === "number" && explainData.observabilityGaps.length > 0) return true
    }
    return false
  }

  readonly property bool hasConservationControl: ctlData !== null && ctlData.conservation !== null && ctlData.conservation !== undefined
  readonly property bool hasCameraControl: ctlData !== null && ctlData.camera !== null && ctlData.camera !== undefined
  readonly property bool hasFnLockControl: ctlData !== null && ctlData.fnLock !== null && ctlData.fnLock !== undefined
  readonly property bool hasUsbControl: ctlData !== null && ctlData.usbCharging !== null && ctlData.usbCharging !== undefined
  readonly property bool hasKbdControl: ctlData !== null
    && ctlData.kbdBrightness !== null && ctlData.kbdBrightness !== undefined
    && Number(ctlData.kbdMaxBrightness || 0) > 0
  readonly property bool hasChargeStartControl: hasBattery && ctlData !== null
    && ctlData.chargeStartThreshold !== null && ctlData.chargeStartThreshold !== undefined
  readonly property bool hasChargeEndControl: hasBattery && ctlData !== null
    && ctlData.chargeEndThreshold !== null && ctlData.chargeEndThreshold !== undefined

  readonly property int effectiveKbdLevel: hasKbdControl
    ? Number(optimistic("kbd_backlight", ctlData.kbdBrightness))
    : 0
  readonly property int effectiveChargeStart: hasChargeStartControl
    ? Number(optimistic("charge_control_start_threshold", ctlData.chargeStartThreshold))
    : 0
  readonly property int effectiveChargeEnd: hasChargeEndControl
    ? Number(optimistic("charge_control_end_threshold", ctlData.chargeEndThreshold))
    : 0

  readonly property var presetOptions: {
    if (!ctlData) return []
    var raw = ctlData.supportsPresets ? ctlData.presetChoices : ctlData.profileChoices
    if (!Array.isArray(raw)) return []
    var out = []
    for (var i = 0; i < raw.length; i++) {
      var val = String(raw[i])
      var icon = typeof Model.presetIconGlyph === "function"
        ? Model.presetIconGlyph(val)
        : (val === "quiet" || val === "low-power" ? (Model.ICON_QUIET || "")
          : (val === "performance" ? (Model.ICON_PERF || "") : (Model.ICON_BALANCED || "")))
      out.push({
        value: val,
        label: presetLabel(val),
        icon: icon
      })
    }
    return out
  }

  readonly property var ttlOptions: {
    var buckets = Array.isArray(ttlBuckets) && ttlBuckets.length > 0 ? ttlBuckets : [0, 15, 30, 60]
    var out = []
    for (var i = 0; i < buckets.length; i++) {
      var m = Number(buckets[i])
      out.push({ value: String(m), label: formatTtlLabel(m) })
    }
    return out
  }

  readonly property var kbdSegmentOptions: {
    if (!hasKbdControl) return []
    var maxLvl = Number(ctlData.kbdMaxBrightness || 2)
    if (maxLvl === 1) {
      return [
        { value: "0", label: strings.t("control.kbdOff") },
        { value: "1", label: strings.t("control.kbdHigh") }
      ]
    }
    return [
      { value: "0", label: strings.t("control.kbdOff") },
      { value: "1", label: strings.t("control.kbdLow") },
      { value: "2", label: strings.t("control.kbdHigh") }
    ]
  }

  readonly property var audioOptions: {
    var out = []
    if (audioListData && audioListData.presets && typeof audioListData.presets.length === "number" && audioListData.presets.length > 0) {
      for (var p = 0; p < audioListData.presets.length; p++) {
        var preset = audioListData.presets[p]
        if (!preset || !preset.name) continue
        var pName = String(preset.name)
        out.push({
          value: pName,
          label: audioModeLabel(pName),
          icon: pName === "dynamic" ? Model.ICON_DYNAMIC : (pName === "music" ? Model.ICON_MUSIC : "")
        })
      }
      return out
    }
    if (!audioData || !audioData.availableModes || typeof audioData.availableModes.length !== "number") return []
    for (var i = 0; i < audioData.availableModes.length; i++) {
      var mode = String(audioData.availableModes[i])
      out.push({
        value: mode,
        label: audioModeLabel(mode),
        icon: mode === "dynamic" ? Model.ICON_DYNAMIC : Model.ICON_MUSIC
      })
    }
    return out
  }

  readonly property var sceneRows: {
    if (!Array.isArray(scenes) || scenes.length === 0) return []
    var rows = []
    var maxShown = Math.min(scenes.length, 8)
    for (var start = 0; start < maxShown; start += 4) {
      var chunk = []
      for (var i = start; i < Math.min(start + 4, maxShown); i++) {
        var s = scenes[i]
        if (!s || !s.name) continue
        var name = String(s.name)
        var lbl = s.label ? String(s.label)
          : (typeof Model.humanizeToken === "function" ? Model.humanizeToken(name) : name)
        var tipParts = []
        if (s.description) tipParts.push(String(s.description))
        if (panelRoot.effectiveTtlMinutes > 0 && (s.supportsTtl === false || s.isSysfsOnly === false || s.sysfsOnly === false)) {
          tipParts.push(strings.t("ttl.scenePermanentOnly"))
        }
        chunk.push({
          value: name,
          label: lbl,
          tooltip: tipParts.join(" · ")
        })
      }
      if (chunk.length > 0) rows.push(chunk)
    }
    return rows
  }

  readonly property var activeAlerts: {
    if (!doctorData) return []
    var alerts = []
    if (dgpuStatus === "active" && discharging) {
      alerts.push({ severity: "urgent", text: strings.t("badge.dgpuBattery") })
    }
    if (doctorData.usbPdUnderpowered === true) {
      var pdUw = doctorData.usbPdNegotiatedMaxUw !== undefined && doctorData.usbPdNegotiatedMaxUw !== null && Number(doctorData.usbPdNegotiatedMaxUw) > 0
        ? Number(doctorData.usbPdNegotiatedMaxUw)
        : (doctorData.usbPdPowerUw !== undefined && doctorData.usbPdPowerUw !== null && Number(doctorData.usbPdPowerUw) > 0
          ? Number(doctorData.usbPdPowerUw)
          : 0)
      var pdW = pdUw > 0
        ? (pdUw / 1000000.0)
        : (doctorData.usbPdWatts !== undefined && doctorData.usbPdWatts !== null ? Number(doctorData.usbPdWatts) : 0)
      alerts.push({
        severity: "warning",
        text: pdW > 0
          ? strings.t("badge.usbPdUnderpowered").arg(Commons.I18n.formatNumber(pdW, 0))
          : strings.t("badge.usbPdUnderpoweredGeneric")
      })
    }
    if (doctorData.thermaldClamp === true) {
      alerts.push({ severity: "warning", text: strings.t("badge.thermalClamp") })
    }
    if (doctorData.ppdDrift === true) {
      alerts.push({
        severity: "warning",
        text: doctorData.ppdProfile
          ? strings.t("badge.ppdDrift").arg(doctorData.ppdProfile)
          : strings.t("badge.ppdDriftGeneric")
      })
    }
    if (doctorData.chargeType === "Fast") {
      alerts.push({
        severity: "warning",
        text: strings.t("badge.rapidCharge").arg(doctorData.chargeType)
      })
    }
    return alerts
  }

  // Bar label metric text (localized via Commons.I18n.formatNumber).
  readonly property string barMetricText: {
    if (showBarMetric === "off" || button.vertical || !hasData) return ""
    if (typeof Model.barMetricData === "function") {
      var data = Model.barMetricData(
        showBarMetric,
        doctorData,
        leases,
        refMonotonicNs,
        refWallMs,
        nowWallMs
      )
      if (!data || !data.kind || data.kind === "none" || data.kind === "off") return ""
      if (data.kind === "temp" && data.value !== null && data.value !== undefined) {
        return strings.t("label.barTemp").arg(Commons.I18n.formatNumber(Math.round(Number(data.value))))
      }
      if (data.kind === "watts" && data.value !== null && data.value !== undefined) {
        return strings.t("label.barWatts").arg(Commons.I18n.formatNumber(Number(data.value), 1))
      }
      if (data.kind === "lease") {
        var rawMs = data.remainingMs !== undefined ? data.remainingMs
          : (data.ms !== undefined ? data.ms : data.value)
        if (rawMs === null || rawMs === undefined) return ""
        var ms = Number(rawMs)
        return isFinite(ms) && ms > 0 ? formatDurationMs(ms) : ""
      }
      return ""
    }
    if (showBarMetric === "temp" && pkgTempC !== null) {
      return strings.t("label.barTemp").arg(Commons.I18n.formatNumber(Math.round(pkgTempC)))
    }
    if (showBarMetric === "watts" && doctorData && doctorData.batPowerUw !== null && doctorData.batPowerUw > 0) {
      return strings.t("label.barWatts").arg(Commons.I18n.formatNumber(doctorData.batPowerUw / 1000000.0, 1))
    }
    return ""
  }

  // Hero text bindings.
  readonly property string heroTitle: {
    if (!hasData) return strings.t("title")
    var parts = []
    if (pkgTempC !== null) {
      parts.push(strings.t("label.tempCelsius").arg(Commons.I18n.formatNumber(Math.round(pkgTempC))))
    }
    if (discharging && doctorData && doctorData.batPowerUw !== null && doctorData.batPowerUw > 0) {
      parts.push(strings.t("label.powerWatts").arg(Commons.I18n.formatNumber(doctorData.batPowerUw / 1000000.0, 1)))
    } else if (effectivePreset !== "") {
      parts.push(presetLabel(effectivePreset))
    } else if (doctorData && doctorData.profile) {
      parts.push(presetLabel(doctorData.profile))
    }
    return parts.length > 0 ? parts.join(" · ") : strings.t("title")
  }

  readonly property string heroMeta: {
    if (initialLoading && !hasData) return strings.t("subtitle.loading")
    if (hasError && !hasData) return strings.t("subtitle.error")
    if (!doctorData) return strings.t("subtitle.loading")
    if (daemonConnected) return strings.t("subtitle.liveDaemon").arg(doctorData.model)
    return strings.t("subtitle.modelOnly").arg(doctorData.model)
  }

  // --- Helpers & Formatters ---

  function isKnobWritable(name) {
    return !!(ctlData && ctlData.writable && ctlData.writable[name] === true)
  }

  function isPending(key) {
    if (isPreview || !svc) return false
    if (typeof svc.isControlPending === "function") return !!svc.isControlPending(key)
    return !!(pendingControls && pendingControls[key] === true)
  }

  function optimistic(key, fallback) {
    if (isPreview || !svc) return fallback
    if (typeof svc.optimisticValue === "function") return svc.optimisticValue(key, fallback)
    if (svc.optimisticOverrides && svc.optimisticOverrides[key] !== undefined) {
      return svc.optimisticOverrides[key]
    }
    return fallback
  }

  function formatErrorKey(key) {
    switch (key) {
    case "error.binaryMissing": return strings.t("error.binaryMissing")
    case "error.invalidJson": return strings.t("error.invalidJson")
    case "error.timeout": return strings.t("error.timeout")
    case "error.daemonUnavailable": return strings.t("error.daemonUnavailable")
    default: return key !== "" ? strings.t(key) : ""
    }
  }

  function presetLabel(name) {
    var mapped = name === "low-power" ? "quiet" : name
    switch (mapped) {
    case "quiet": return strings.t("preset.quiet")
    case "balanced": return strings.t("preset.balanced")
    case "performance": return strings.t("preset.performance")
    default: return typeof Model.humanizeToken === "function" ? Model.humanizeToken(name) : String(name || "")
    }
  }

  function audioModeLabel(name) {
    switch (name) {
    case "music": return strings.t("audio.music")
    case "dynamic": return strings.t("audio.dynamic")
    case "off": return strings.t("audio.off")
    default: return typeof Model.humanizeToken === "function" ? Model.humanizeToken(name) : String(name || "")
    }
  }

  function barMetricLabel(mode) {
    switch (mode) {
    case "temp": return strings.t("metric.temp")
    case "watts": return strings.t("metric.watts")
    case "lease": return strings.t("metric.lease")
    default: return strings.t("metric.off")
    }
  }

  function formatTtlLabel(minutes) {
    var m = Math.round(Number(minutes) || 0)
    if (m <= 0) return strings.t("ttl.permanent")
    if (m === 15) return strings.t("ttl.m15")
    if (m === 30) return strings.t("ttl.m30")
    if (m === 60) return strings.t("ttl.h1")
    return formatDurationMs(m * 60000)
  }

  function formatKnobLabel(knob) {
    switch (knob) {
    case "preset": return strings.t("knob.preset")
    case "conservation_mode": return strings.t("knob.conservation_mode")
    case "camera_power": return strings.t("knob.camera_power")
    case "fn_lock": return strings.t("knob.fn_lock")
    case "usb_charging": return strings.t("knob.usb_charging")
    case "platform_profile": return strings.t("knob.platform_profile")
    case "cpu_epp": return strings.t("knob.cpu_epp")
    case "kbd_backlight": return strings.t("knob.kbd_backlight")
    case "backlight_brightness": return strings.t("knob.backlight_brightness")
    case "charge_type": return strings.t("knob.charge_type")
    case "charge_control_start_threshold": return strings.t("knob.charge_control_start_threshold")
    case "charge_control_end_threshold": return strings.t("knob.charge_control_end_threshold")
    default: return typeof Model.humanizeToken === "function" ? Model.humanizeToken(knob) : String(knob || "")
    }
  }

  function formatDurationMs(ms) {
    if (ms === null || ms === undefined) return strings.t("label.leaseHeld")
    var numeric = Number(ms)
    if (!isFinite(numeric) || numeric <= 0) return strings.t("label.leaseExpiring")
    var parts = typeof Model.durationParts === "function"
      ? Model.durationParts(numeric)
      : {
          hours: Math.floor(numeric / 3600000),
          minutes: Math.floor((numeric % 3600000) / 60000),
          seconds: Math.floor((numeric % 60000) / 1000)
        }
    if (parts.hours > 0 && parts.minutes > 0) {
      return strings.t("label.durationHoursMinutes")
        .arg(Commons.I18n.formatNumber(parts.hours))
        .arg(Commons.I18n.formatNumber(parts.minutes))
    }
    if (parts.hours > 0) {
      return strings.t("label.durationHours").arg(Commons.I18n.formatNumber(parts.hours))
    }
    if (parts.minutes > 0) {
      return strings.t("label.durationMinutes").arg(Commons.I18n.formatNumber(parts.minutes))
    }
    return strings.t("label.durationSeconds").arg(Commons.I18n.formatNumber(Math.max(1, parts.seconds)))
  }

  function formatPowerText() {
    if (!doctorData) return strings.t("subtitle.loading")
    var parts = []
    if (doctorData.batCapacity !== null && doctorData.batCapacity !== undefined) {
      parts.push(strings.t("label.percentValue").arg(Commons.I18n.formatNumber(doctorData.batCapacity)))
    }
    parts.push(doctorData.acOnline ? strings.t("label.acOnline") : strings.t("label.onBattery"))
    if (doctorData.discharging && doctorData.batPowerUw !== null && doctorData.batPowerUw > 0) {
      parts.push(strings.t("label.powerWatts").arg(Commons.I18n.formatNumber(doctorData.batPowerUw / 1000000.0, 1)))
    } else if (doctorData.batHealthX10 !== null && doctorData.batHealthX10 !== undefined) {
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
    return parts.length > 0 ? parts.join(" · ") : strings.t("label.thermalsNa")
  }

  function hasFansTelemetry() {
    if (!doctorData) return false
    var has1 = doctorData.fan1Rpm !== null && doctorData.fan1Rpm !== undefined
    var has2 = doctorData.fan2Rpm !== null && doctorData.fan2Rpm !== undefined
    return has1 || has2
  }

  function formatFansText() {
    if (!doctorData) return strings.t("label.fansNa")
    var has1 = doctorData.fan1Rpm !== null && doctorData.fan1Rpm !== undefined
    var has2 = doctorData.fan2Rpm !== null && doctorData.fan2Rpm !== undefined
    if (has1 && has2) {
      return strings.t("label.fansRpm")
        .arg(Commons.I18n.formatNumber(doctorData.fan1Rpm))
        .arg(Commons.I18n.formatNumber(doctorData.fan2Rpm))
    }
    if (has1) return strings.t("label.fanSingleRpm").arg(Commons.I18n.formatNumber(doctorData.fan1Rpm))
    if (has2) return strings.t("label.fanSingleRpm").arg(Commons.I18n.formatNumber(doctorData.fan2Rpm))
    return strings.t("label.fansNa")
  }

  function formatProfileText() {
    var prof = ctlData && ctlData.profile ? ctlData.profile : (doctorData && doctorData.profile ? doctorData.profile : "")
    var epp = ctlData && ctlData.eppSummary ? ctlData.eppSummary : ""
    if (typeof Model.formatProfileSummary === "function") {
      return Model.formatProfileSummary(prof, epp) || "?"
    }
    return epp !== "" && epp !== prof ? (prof + " · " + epp) : (prof || "?")
  }

  function formatDgpuLabel() {
    if (dgpuStatus === "suspended") return strings.t("label.dgpuSuspended")
    if (dgpuStatus === "suspending") return strings.t("label.dgpuSuspending")
    if (dgpuStatus === "resuming") return strings.t("label.dgpuResuming")
    if (dgpuStatus === "active") {
      return discharging ? strings.t("label.dgpuActiveBattery") : strings.t("label.dgpuActive")
    }
    return strings.t("label.dgpuUnknown")
  }

  function buildTooltip() {
    if (hasError && !hasData) {
      return Model.sanitizePlainText(strings.t("tooltip.error").arg(lastError), 160)
    }
    if (!doctorData) {
      return Model.sanitizePlainText(strings.t("tooltip.loading"), 160)
    }
    var prof = effectivePreset !== ""
      ? presetLabel(effectivePreset)
      : (doctorData.profile ? presetLabel(doctorData.profile) : "?")
    var batTxt = hasBattery && doctorData.batCapacity !== null
      ? strings.t("label.percentValue").arg(Commons.I18n.formatNumber(doctorData.batCapacity))
      : ""

    var base = ""
    if (hasDgpu && hasBattery && batTxt !== "") {
      base = strings.t("tooltip.summary").arg(prof).arg(formatDgpuLabel()).arg(batTxt)
    } else if (hasDgpu) {
      base = strings.t("tooltip.summaryNoBattery").arg(prof).arg(formatDgpuLabel())
    } else if (hasBattery && batTxt !== "") {
      base = strings.t("tooltip.summaryNoDgpu").arg(prof).arg(batTxt)
    } else {
      base = strings.t("tooltip.summaryMinimal").arg(prof)
    }

    if (failCount > 0 || warnCount > 0) {
      var counts = strings.t("label.healthSummary")
        .arg(Commons.I18n.formatNumber(doctorData.okCount))
        .arg(Commons.I18n.formatNumber(warnCount))
        .arg(Commons.I18n.formatNumber(failCount))
      return Model.sanitizePlainText(strings.t("tooltip.summaryWithWarn").arg(base).arg(counts), 160)
    }
    return Model.sanitizePlainText(base, 160)
  }

  // --- Actions & Service Bridge ---

  function showOsd(icon, message) {
    var clean = Model.sanitizePlainText(message, 80)
    if (clean === "") return
    IpcRegistry.call("osd", "show", [JSON.stringify({
      "icon": icon || Model.ICON_LAPTOP,
      "message": Model.sanitizePlainText(clean, 80),
      "duration": 1500
    })])
  }

  function refreshNow() {
    if (isPreview) return
    if (svc && typeof svc.refreshAll === "function") svc.refreshAll(false)
  }

  function applyPresetOrProfile(value) {
    if (isPreview || !svc || !ctlData || !canWritePresets) return
    if (ctlData.supportsPresets) {
      svc.setPreset(value, effectiveTtlMinutes)
    } else {
      svc.setProfile(value, effectiveTtlMinutes)
    }
  }

  function toggleControl(cliName, canonicalKey, currentVal) {
    if (isPreview || !svc || !isKnobWritable(canonicalKey)) return
    svc.setToggle(cliName, canonicalKey, !currentVal, effectiveTtlMinutes)
  }

  function applyKbdLevel(level) {
    if (isPreview || !svc || !hasKbdControl || !isKnobWritable("kbd_backlight")) return
    var maxLvl = Number(ctlData.kbdMaxBrightness || 2)
    var clamped = Math.max(0, Math.min(maxLvl, Math.round(Number(level))))
    svc.setKbdLevel(clamped, maxLvl, effectiveTtlMinutes)
  }

  function applyChargeThreshold(kind, percent) {
    if (isPreview || !svc) return
    var key = kind === "start" ? "charge_control_start_threshold" : "charge_control_end_threshold"
    if (!isKnobWritable(key)) return
    svc.setChargeThreshold(kind, Math.round(Number(percent)), effectiveTtlMinutes)
  }

  function applyAudioMode(mode) {
    if (isPreview || !svc || !mode) return
    var hasList = !!(audioListData && audioListData.presets && typeof audioListData.presets.length === "number" && audioListData.presets.length > 0)
    if (!hasList && (!audioData || !audioData.ready)) return
    svc.setAudioMode(mode)
  }

  function requestSpeakerMode(mode, requiresRestart) {
    if (!mode || mode === effectiveAudioMode || isPending("audio_mode")) return
    if (requiresRestart) {
      pendingRestartAudioMode = String(mode)
      return
    }
    applyAudioMode(mode)
  }

  function applySafeFix(remediationId) {
    if (isPreview || !svc || !remediationId || !fixSupported) return
    svc.applySafeFix(remediationId)
  }

  function rescueBluetooth(deviceId) {
    if (isPreview || !svc) return
    svc.rescueStuckBluetooth(deviceId)
  }

  function applyBtCodec(codec, deviceId) {
    if (isPreview || !svc || !codec) return
    svc.setBluetoothCodec(codec, deviceId)
  }

  function applyDisplaySwitch(mode) {
    if (isPreview || !svc || !mode) return
    svc.switchDisplayMode(mode)
  }

  function captureBundle() {
    if (isPreview || !svc) return
    svc.captureBundle()
  }

  function copyPassport() {
    if (isPreview || !svc) return
    svc.copyPassport()
  }

  function openLiveCockpit() {
    if (isPreview || !svc) return
    svc.launchLiveCockpit()
    panelRoot.close()
  }

  function launchQuickTool(toolKey, title) {
    if (isPreview || !svc) return
    if (svc.launchQuickTool(toolKey, title)) {
      panelRoot.close()
    }
  }

  function activateScene(name) {
    if (isPreview || !svc || !name) return
    var label = typeof Model.humanizeToken === "function" ? Model.humanizeToken(name) : name
    for (var i = 0; i < scenes.length; i++) {
      if (scenes[i] && scenes[i].name === name && scenes[i].label) {
        label = String(scenes[i].label)
        break
      }
    }
    svc.applyScene(name, effectiveTtlMinutes, function(res) {
      if (res && res.coalesced) return
      if (res && res.ok) {
        panelRoot.showOsd(Model.ICON_BOLT || Model.ICON_LAPTOP, strings.t("osd.sceneApplied").arg(label))
      } else {
        panelRoot.showOsd(
          Model.ICON_ALERT,
          panelRoot.controlError !== ""
            ? panelRoot.controlError
            : strings.t("error.controlFailed").arg("1")
        )
      }
    })
  }

  function cycleBarMetric() {
    var next = typeof Model.nextBarMetric === "function"
      ? Model.nextBarMetric(showBarMetric)
      : (showBarMetric === "off" ? "temp" : (showBarMetric === "temp" ? "watts" : (showBarMetric === "watts" ? "lease" : "off")))
    panelRoot.settings = Object.assign({}, panelRoot.settings, { showBarMetric: next })
    if (panelRoot.bar && panelRoot.bar.shell && typeof panelRoot.bar.shell.updateEntryInline === "function") {
      panelRoot.bar.shell.updateEntryInline(panelRoot.moduleName, panelRoot.settings)
    }
    if (svc && typeof svc.syncSettings === "function") svc.syncSettings(panelRoot.settings)
    showOsd(Model.ICON_LAPTOP, strings.t("osd.metricMode").arg(barMetricLabel(next)))
  }

  function syncTtlFromSettings() {
    if (_ttlUserPicked) return
    // Default to Permanent (0) so toggles/presets stay applied unless the user
    // explicitly picks a temporary lease bucket (15m / 30m / 1h).
    selectedTtlMinutes = 0
  }

  function syncPanelRegistration() {
    if (_registeredSvc && _registeredSvc !== svc) {
      if (_countedOpen && typeof _registeredSvc.panelClosed === "function") {
        _registeredSvc.panelClosed()
      }
      _countedOpen = false
      if (typeof _registeredSvc.unregisterPanel === "function") {
        _registeredSvc.unregisterPanel(panelRoot)
      }
      _registeredSvc = null
    }
    if (svc && _registeredSvc !== svc) {
      _registeredSvc = svc
      if (typeof svc.registerPanel === "function") svc.registerPanel(panelRoot)
      if (typeof svc.syncSettings === "function") svc.syncSettings(panelRoot.settings)
      if (panelRoot.opened && !isPreview && !_countedOpen && typeof svc.panelOpened === "function") {
        _countedOpen = true
        svc.panelOpened()
      }
    }
  }

  // --- Keyboard Cursor Navigation ---
  property bool cursorActive: false
  property string cursorRow: ""
  property int sceneCursorIndex: 0
  property int leaseActionIndex: 0
  property int diagCursorIndex: 0
  property int footerCursorIndex: 0

  onScenesChanged: {
    var maxIdx = Math.max(0, Math.min(scenes.length, 8) - 1)
    if (sceneCursorIndex > maxIdx) sceneCursorIndex = maxIdx
  }

  function clampDiagCursor() {
    var count = diagnosticsSectionItem
      ? diagnosticsSectionItem.itemCount
      : Math.max(
          findings && typeof findings.length === "number" ? findings.length : 0,
          explainData && explainData.chains && typeof explainData.chains.length === "number" ? explainData.chains.length : 0
        )
    var maxIdx = Math.max(0, count - 1)
    if (diagCursorIndex > maxIdx) diagCursorIndex = maxIdx
  }
  onFindingsChanged: clampDiagCursor()
  onExplainDataChanged: clampDiagCursor()

  function findLeaseByRowKey(rowKey) {
    if (!rowKey || rowKey.indexOf("lease:") !== 0) return null
    var idStr = rowKey.slice(6)
    for (var i = 0; i < leases.length; i++) {
      var l = leases[i]
      if (l && l.id !== undefined && String(Number(l.id)) === idStr) return l
    }
    return null
  }

  function leaseVisibleActions(lease) {
    if (!lease) return []
    var hasExpiry = (lease.expiresAtNs !== null && lease.expiresAtNs !== undefined && Number(lease.expiresAtNs) > 0)
      || (lease.expiresMonotonicNs !== null && lease.expiresMonotonicNs !== undefined && Number(lease.expiresMonotonicNs) > 0)
    var condOnly = !!(lease.conditionHeld === true && !hasExpiry)
    var remMs = condOnly ? null : (typeof Model.leaseRemainingMs === "function"
      ? Model.leaseRemainingMs(lease, refMonotonicNs, refWallMs, nowWallMs)
      : (isFinite(Number(lease.remainingMs)) && Number(lease.remainingMs) > 0 ? Number(lease.remainingMs) : 0))
    var canExtend = !condOnly && remMs !== null && remMs !== undefined && Number(remMs) > 0
    return canExtend ? ["extend", "commit", "revert"] : ["commit", "revert"]
  }

  readonly property var cursorRows: {
    var rows = ["refresh"]
    if (!hasData) return rows
    if (ringSamples.length >= 2) rows.push("trends")
    if (daemonConnected) {
      for (var li = 0; li < leases.length; li++) {
        var lease = leases[li]
        if (lease && lease.id !== undefined) {
          var lk = "lease:" + Number(lease.id)
          if (rows.indexOf(lk) < 0) rows.push(lk)
        }
      }
      if (hasPolicyStatus) rows.push("policyReload")
    }
    if (sceneRows.length > 0) rows.push("scenes")
    if (ctlData !== null) {
      if (daemonConnected) rows.push("ttl")
      if (presetOptions.length > 0) rows.push("preset")
      if (hasConservationControl) rows.push("conservation")
      if (hasCameraControl) rows.push("camera")
      if (hasFnLockControl) rows.push("fnLock")
      if (hasUsbControl) rows.push("usbCharging")
      if (hasKbdControl) rows.push("kbd")
      if (hasChargeStartControl) rows.push("chargeStart")
      if (hasChargeEndControl) rows.push("chargeEnd")
    }
    if (hasDisplaySection && displayData && displayData.hyprlandAvailable) rows.push("display")
    if (hasAudioSection) {
      if ((audioBtData && audioBtData.hasStuckDevice) || (audioHealthData && Number(audioHealthData.btHfpStuckCount || 0) > 0)) {
        rows.push("audioRescue")
      }
      if (audioBtHasSelectableCodecs) {
        rows.push("audioBt")
      }
      if (audioOptions.length > 0) rows.push("audio")
    }
    if (hasDiagnosticsSection) rows.push("diagnostics")
    rows.push("footer")
    return rows
  }
  onCursorRowsChanged: {
    if (cursorRows.indexOf(cursorRow) < 0) {
      cursorRow = cursorRows.length > 0 ? cursorRows[0] : ""
    }
  }

  function setCursor(key) {
    cursorActive = true
    cursorRow = key
  }

  function moveCursor(dy) {
    if (cursorRows.length === 0) return
    if (cursorRow === "scenes" && sceneRows.length > 1) {
      var maxScenes = Math.min(scenes.length, 8)
      var curSceneRow = Math.floor(sceneCursorIndex / 4)
      var nextSceneRow = curSceneRow + (dy > 0 ? 1 : -1)
      if (nextSceneRow >= 0 && nextSceneRow < sceneRows.length) {
        sceneCursorIndex = Math.max(0, Math.min(maxScenes - 1, nextSceneRow * 4 + (sceneCursorIndex % 4)))
        return
      }
    }
    var idx = cursorRows.indexOf(cursorRow)
    if (idx < 0) idx = 0
    var nextRow = cursorRows[Math.max(0, Math.min(cursorRows.length - 1, idx + dy))]
    if (nextRow === "scenes" && nextRow !== cursorRow && sceneRows.length > 1) {
      var totalScenes = Math.min(scenes.length, 8)
      var targetSceneRow = dy < 0 ? (sceneRows.length - 1) : 0
      sceneCursorIndex = Math.max(0, Math.min(totalScenes - 1, targetSceneRow * 4 + (sceneCursorIndex % 4)))
    }
    cursorRow = nextRow
    if (cursorRow.indexOf("lease:") === 0) {
      var actions = leaseVisibleActions(findLeaseByRowKey(cursorRow))
      if (actions.length > 0 && leaseActionIndex >= actions.length) {
        leaseActionIndex = actions.length - 1
      }
    }
    if (cursorRow === "refresh" && panelFlick) panelFlick.contentY = 0
  }

  function adjustCursor(dx) {
    var forward = dx > 0
    switch (cursorRow) {
    case "trends": {
      var mi = chartMetrics.indexOf(chartMetric)
      if (mi < 0) mi = 0
      var nextMi = Math.max(0, Math.min(chartMetrics.length - 1, mi + dx))
      chartMetric = chartMetrics[nextMi]
      break
    }
    case "scenes": {
      var maxScenes = Math.min(scenes.length, 8)
      if (maxScenes > 0) {
        sceneCursorIndex = Math.max(0, Math.min(maxScenes - 1, sceneCursorIndex + dx))
      }
      break
    }
    case "ttl": {
      var buckets = Array.isArray(panelRoot.ttlBuckets) && panelRoot.ttlBuckets.length > 0
        ? panelRoot.ttlBuckets
        : [0, 15, 30, 60]
      var ti = buckets.indexOf(selectedTtlMinutes)
      if (ti < 0) ti = 0
      var nextTi = Math.max(0, Math.min(buckets.length - 1, ti + dx))
      _ttlUserPicked = true
      selectedTtlMinutes = buckets[nextTi]
      break
    }
    case "preset":
      if (canWritePresets && presetOptions.length > 0) {
        var pi = -1
        for (var i = 0; i < presetOptions.length; i++) {
          if (presetOptions[i].value === effectivePreset) { pi = i; break }
        }
        var nextPi = Math.max(0, Math.min(presetOptions.length - 1, (pi < 0 ? 0 : pi) + dx))
        applyPresetOrProfile(presetOptions[nextPi].value)
      }
      break
    case "conservation":
      if (hasConservationControl && isKnobWritable("conservation_mode")) {
        var curC = !!optimistic("conservation_mode", ctlData.conservation)
        if (curC !== forward) toggleControl("conservation", "conservation_mode", curC)
      }
      break
    case "camera":
      if (hasCameraControl && isKnobWritable("camera_power")) {
        var curCam = !!optimistic("camera_power", ctlData.camera)
        if (curCam !== forward) toggleControl("camera", "camera_power", curCam)
      }
      break
    case "fnLock":
      if (hasFnLockControl && isKnobWritable("fn_lock")) {
        var curFn = !!optimistic("fn_lock", ctlData.fnLock)
        if (curFn !== forward) toggleControl("fn-lock", "fn_lock", curFn)
      }
      break
    case "usbCharging":
      if (hasUsbControl && isKnobWritable("usb_charging")) {
        var curUsb = !!optimistic("usb_charging", ctlData.usbCharging)
        if (curUsb !== forward) toggleControl("usb-charging", "usb_charging", curUsb)
      }
      break
    case "kbd":
      if (hasKbdControl && isKnobWritable("kbd_backlight")) {
        applyKbdLevel(effectiveKbdLevel + dx)
      }
      break
    case "chargeStart":
      if (hasChargeStartControl && isKnobWritable("charge_control_start_threshold")) {
        applyChargeThreshold("start", Math.max(20, Math.min(95, effectiveChargeStart + dx * 5)))
      }
      break
    case "chargeEnd":
      if (hasChargeEndControl && isKnobWritable("charge_control_end_threshold")) {
        applyChargeThreshold("end", Math.max(40, Math.min(100, effectiveChargeEnd + dx * 5)))
      }
      break
    case "display":
      if (hasDisplaySection && displayData && displayData.hyprlandAvailable && !isPending("display_switch")) {
        var targetDisplayMode = forward ? "battery" : "ac"
        if (targetDisplayMode !== activeDisplayMode) {
          applyDisplaySwitch(targetDisplayMode)
        }
      }
      break
    case "audioBt":
      if (!isPending("bt_codec") && audioSectionItem && audioSectionItem.primaryBtDevice) {
        var dev = audioSectionItem.primaryBtDevice
        var codecs = dev.availableCodecs
        if (codecs && typeof codecs.length === "number" && codecs.length > 0) {
          var ci = -1
          var activeCodec = audioSectionItem.activeBtCodecValue
          for (var c = 0; c < codecs.length; c++) {
            if (String(codecs[c]) === activeCodec) { ci = c; break }
          }
          var nextCi = Math.max(0, Math.min(codecs.length - 1, (ci < 0 ? 0 : ci) + dx))
          if (nextCi !== ci) {
            applyBtCodec(String(codecs[nextCi]), Number(dev.deviceId || 0))
          }
        }
      }
      break
    case "audio":
      if (!isPending("audio_mode") && audioOptions.length > 0) {
        var ai = -1
        for (var j = 0; j < audioOptions.length; j++) {
          if (audioOptions[j].value === effectiveAudioMode) { ai = j; break }
        }
        var nextAi = Math.max(0, Math.min(audioOptions.length - 1, (ai < 0 ? 0 : ai) + dx))
        if (nextAi !== ai) {
          var restartNeeded = audioSectionItem ? !audioSectionItem.restartFree : false
          requestSpeakerMode(audioOptions[nextAi].value, restartNeeded)
        }
      }
      break
    case "diagnostics":
      if (diagnosticsSectionItem && diagnosticsSectionItem.itemCount > 0) {
        diagCursorIndex = Math.max(0, Math.min(diagnosticsSectionItem.itemCount - 1, diagCursorIndex + dx))
      }
      break
    case "footer":
      if (actionFooterItem && actionFooterItem.actionCount > 0) {
        footerCursorIndex = Math.max(0, Math.min(actionFooterItem.actionCount - 1, footerCursorIndex + dx))
      }
      break
    default:
      if (cursorRow.indexOf("lease:") === 0) {
        var leaseActions = leaseVisibleActions(findLeaseByRowKey(cursorRow))
        if (leaseActions.length > 0) {
          var clampedAct = Math.max(0, Math.min(leaseActions.length - 1, leaseActionIndex))
          leaseActionIndex = Math.max(0, Math.min(leaseActions.length - 1, clampedAct + dx))
        }
      }
      break
    }
  }

  function activateCursor(modifiers) {
    var mods = modifiers !== undefined ? modifiers : 0
    switch (cursorRow) {
    case "refresh":
      refreshNow()
      break
    case "trends": {
      var mi = chartMetrics.indexOf(chartMetric)
      chartMetric = chartMetrics[(mi + 1) % chartMetrics.length]
      break
    }
    case "policyReload":
      if (!isPreview && svc && !(pendingControls && pendingControls["policy_reload"] === true)) {
        svc.reloadPolicy()
      }
      break
    case "scenes": {
      var sRow = Math.floor(sceneCursorIndex / 4)
      var sCol = sceneCursorIndex % 4
      if (sRow >= 0 && sRow < sceneRows.length && sCol >= 0 && sCol < sceneRows[sRow].length) {
        activateScene(String(sceneRows[sRow][sCol].value))
      }
      break
    }
    case "ttl": {
      var buckets = Array.isArray(panelRoot.ttlBuckets) && panelRoot.ttlBuckets.length > 0
        ? panelRoot.ttlBuckets
        : [0, 15, 30, 60]
      var ti = buckets.indexOf(selectedTtlMinutes)
      _ttlUserPicked = true
      selectedTtlMinutes = buckets[(ti + 1) % buckets.length]
      break
    }
    case "preset":
      if (canWritePresets && presetOptions.length > 0) {
        var pi = -1
        for (var i = 0; i < presetOptions.length; i++) {
          if (presetOptions[i].value === effectivePreset) { pi = i; break }
        }
        applyPresetOrProfile(presetOptions[(pi + 1) % presetOptions.length].value)
      }
      break
    case "conservation":
      if (hasConservationControl) toggleControl("conservation", "conservation_mode", !!optimistic("conservation_mode", ctlData.conservation))
      break
    case "camera":
      if (hasCameraControl) toggleControl("camera", "camera_power", !!optimistic("camera_power", ctlData.camera))
      break
    case "fnLock":
      if (hasFnLockControl) toggleControl("fn-lock", "fn_lock", !!optimistic("fn_lock", ctlData.fnLock))
      break
    case "usbCharging":
      if (hasUsbControl) toggleControl("usb-charging", "usb_charging", !!optimistic("usb_charging", ctlData.usbCharging))
      break
    case "kbd":
      if (hasKbdControl && isKnobWritable("kbd_backlight")) {
        applyKbdLevel(Model.nextKbdLevel(effectiveKbdLevel, Number(ctlData.kbdMaxBrightness || 2)))
      }
      break
    case "display":
      if (hasDisplaySection && displayData && displayData.hyprlandAvailable && !isPending("display_switch")) {
        applyDisplaySwitch(activeDisplayMode === "ac" ? "battery" : "ac")
      }
      break
    case "audioRescue":
      if (!isPending("bt_codec")) {
        rescueBluetooth(audioSectionItem ? audioSectionItem.primaryBtDeviceId : 0)
      }
      break
    case "audioBt":
      if (!isPending("bt_codec") && audioSectionItem && audioSectionItem.primaryBtDevice) {
        var btDev = audioSectionItem.primaryBtDevice
        var btCodecs = btDev.availableCodecs
        if (btCodecs && typeof btCodecs.length === "number" && btCodecs.length > 0) {
          var bci = -1
          var curCodec = audioSectionItem.activeBtCodecValue
          for (var bc = 0; bc < btCodecs.length; bc++) {
            if (String(btCodecs[bc]) === curCodec) { bci = bc; break }
          }
          if (btCodecs.length <= 1 && bci === 0) break
          applyBtCodec(String(btCodecs[(bci + 1) % btCodecs.length]), Number(btDev.deviceId || 0))
        }
      }
      break
    case "audio":
      if (!isPending("audio_mode") && audioOptions.length > 1) {
        var ai = -1
        for (var j = 0; j < audioOptions.length; j++) {
          if (audioOptions[j].value === effectiveAudioMode) { ai = j; break }
        }
        var needsRestart = audioSectionItem ? !audioSectionItem.restartFree : false
        requestSpeakerMode(audioOptions[(ai + 1) % audioOptions.length].value, needsRestart)
      }
      break
    case "diagnostics":
      if (diagnosticsSectionItem && diagnosticsSectionItem.itemCount > 0) {
        var clampedDiag = Math.max(0, Math.min(diagnosticsSectionItem.itemCount - 1, diagCursorIndex))
        if (mods & Qt.ShiftModifier) {
          var safeId = diagnosticsSectionItem.firstSafeFixIdAt(clampedDiag)
          if (safeId !== "") {
            applySafeFix(safeId)
            break
          }
        }
        diagnosticsSectionItem.toggleItemAt(clampedDiag)
      }
      break
    case "footer":
      if (actionFooterItem && actionFooterItem.actionCount > 0) {
        var clampedFooter = Math.max(0, Math.min(actionFooterItem.actionCount - 1, footerCursorIndex))
        actionFooterItem.activateAt(clampedFooter)
      }
      break
    default:
      if (cursorRow.indexOf("lease:") === 0 && !isPreview && svc) {
        var lease = findLeaseByRowKey(cursorRow)
        if (lease && lease.id !== undefined) {
          var lid = Number(lease.id)
          var lPending = !!(pendingControls && (pendingControls["lease:" + lid] === true || pendingControls["lease_" + lid] === true))
          if (!lPending) {
            var actions = leaseVisibleActions(lease)
            if (actions.length > 0) {
              var act = actions[Math.max(0, Math.min(actions.length - 1, leaseActionIndex))]
              if (act === "extend") svc.extendLease(lid, panelRoot.defaultLeaseMinutes)
              else if (act === "commit") svc.commitLease(lid)
              else if (act === "revert") svc.revertLease(lid)
            }
          }
        }
      }
      break
    }
  }

  function handleQuickDigit(digit) {
    var idx = digit - 1
    if (idx < 0) return
    if (scenes.length > 0 && idx < scenes.length) {
      activateScene(String(scenes[idx].name))
      return
    }
    if (canWritePresets && idx < presetOptions.length) {
      applyPresetOrProfile(presetOptions[idx].value)
    }
  }

  function ensureCursorVisible(item) {
    if (!item || !panelFlick || !panelColumn) return
    var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
    if (maxY <= 0) return
    var margin = Style.space(8)
    var top = item.mapToItem(panelColumn, 0, 0).y
    var bottom = top + item.height
    if (top < panelFlick.contentY + margin) {
      panelFlick.contentY = Math.max(0, Math.min(maxY, top - margin))
    } else if (bottom > panelFlick.contentY + panelFlick.height - margin) {
      panelFlick.contentY = Math.max(0, Math.min(maxY, bottom + margin - panelFlick.height))
    }
  }

  // --- Lifecycle Signals ---

  onSvcChanged: syncPanelRegistration()
  onSettingsChanged: {
    syncTtlFromSettings()
    if (svc && typeof svc.syncSettings === "function") svc.syncSettings(panelRoot.settings)
  }
  onLeasesChanged: nowWallMs = Date.now()
  onOpenedChanged: {
    if (opened) {
      cursorActive = false
      cursorRow = cursorRows.length > 0 ? cursorRows[0] : ""
      leaseActionIndex = 0
      pendingRestartAudioMode = ""
      nowWallMs = Date.now()
      if (panelFlick) panelFlick.contentY = 0
      if (!isPreview && svc && !_countedOpen && typeof svc.panelOpened === "function") {
        _countedOpen = true
        svc.panelOpened()
      }
    } else {
      pendingRestartAudioMode = ""
      if (_countedOpen && _registeredSvc && typeof _registeredSvc.panelClosed === "function") {
        _registeredSvc.panelClosed()
      }
      _countedOpen = false
    }
  }

  Component.onCompleted: {
    syncTtlFromSettings()
    syncPanelRegistration()
  }

  Component.onDestruction: {
    if (_countedOpen && _registeredSvc && typeof _registeredSvc.panelClosed === "function") {
      _registeredSvc.panelClosed()
    }
    _countedOpen = false
    if (_registeredSvc && typeof _registeredSvc.unregisterPanel === "function") {
      _registeredSvc.unregisterPanel(panelRoot)
    }
    _registeredSvc = null
  }

  // 1-second lease countdown ticker — runs ONLY while panel is open with active leases.
  Timer {
    id: leaseTicker
    interval: 1000
    repeat: true
    running: panelRoot.opened && panelRoot.leases.length > 0
    onTriggered: panelRoot.nowWallMs = Date.now()
  }

  // Live plugin translations catalog.
  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // --- Bar Icon Button ---

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: panelRoot.bar
    text: Model.barIconGlyph(panelRoot.dgpuStatus, panelRoot.failCount, panelRoot.hasError)
    labelText: panelRoot.barMetricText
    active: panelRoot.severity !== "normal"
    activeColor: panelRoot.severity === "urgent" ? panelRoot.urgent : panelRoot.warningColor
    tooltipText: Model.sanitizePlainText(panelRoot.buildTooltip(), 160)
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) {
        panelRoot.cycleBarMetric()
      } else if (mouseButton === Qt.RightButton) {
        if (!panelRoot.isPreview && panelRoot.svc && panelRoot.canWritePresets) {
          var ttlAtClick = panelRoot.effectiveTtlMinutes
          var target = null
          target = typeof panelRoot.svc.cyclePowerMode === "function"
            ? panelRoot.svc.cyclePowerMode(ttlAtClick, function(res) {
                if (res && res.coalesced) return
                if (res && res.ok) {
                  var val = target && target.value
                    ? String(target.value)
                    : (res && res.value ? String(res.value) : panelRoot.effectivePreset)
                  var nextIcon = typeof Model.presetIconGlyph === "function"
                    ? Model.presetIconGlyph(val)
                    : (Model.ICON_BALANCED || Model.ICON_LAPTOP)
                  var osdMsg = ttlAtClick > 0
                    ? strings.t("osd.presetTimed")
                        .arg(panelRoot.presetLabel(val))
                        .arg(panelRoot.formatTtlLabel(ttlAtClick))
                    : strings.t("osd.presetSwitched").arg(panelRoot.presetLabel(val))
                  panelRoot.showOsd(nextIcon, osdMsg)
                } else {
                  panelRoot.showOsd(
                    Model.ICON_ALERT,
                    panelRoot.controlError !== ""
                      ? panelRoot.controlError
                      : strings.t("error.controlFailed").arg("1")
                  )
                }
              })
            : null
        } else if (!panelRoot.isPreview) {
          panelRoot.refreshNow()
          panelRoot.showOsd(Model.ICON_REFRESH, strings.t("osd.refreshing"))
        }
      } else {
        panelRoot.toggle()
      }
    }
  }

  // --- Lazy KeyboardPanel Popup ---

  KeyboardPanel {
    id: panel
    anchorItem: button
    bar: panelRoot.bar
    owner: panelRoot
    open: panelRoot.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(760))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias panelFlick: panelFlick
      property alias panelColumn: contentCol
      property alias diagnosticsSectionItem: diagSection
      property alias audioSectionItem: audioSection
      property alias actionFooterItem: actionFooter

      anchors.fill: parent
      implicitHeight: contentCol.implicitHeight
      blocked: panelRoot.confirmAudioRestartOpen

      ConfirmDialog {
        id: audioRestartDialog
        anchors.fill: parent
        z: 20
        opened: panelRoot.confirmAudioRestartOpen
        onOpenedChanged: {
          selectedIndex = 0
          if (opened) forceActiveFocus()
          else keyCatcher.forceActiveFocus()
        }
        Keys.onPressed: function(event) {
          handleKey(event)
          event.accepted = true
        }
        message: strings.t("confirm.audioRestartMessage")
          .arg(panelRoot.audioModeLabel(panelRoot.pendingRestartAudioMode))
        confirmText: strings.t("confirm.audioRestartConfirm")
        cancelText: strings.t("confirm.cancel")
        foreground: panelRoot.foreground
        background: panelRoot.background
        selectedText: panelRoot.accent
        fontFamily: panelRoot.fontFamily
        onCanceled: panelRoot.pendingRestartAudioMode = ""
        onConfirmed: {
          var targetMode = panelRoot.pendingRestartAudioMode
          panelRoot.pendingRestartAudioMode = ""
          panelRoot.applyAudioMode(targetMode)
        }

        WheelHandler {
          enabled: panelRoot.confirmAudioRestartOpen
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          onWheel: function(event) { event.accepted = true }
        }
      }

      onMoveRequested: function(dx, dy) {
        moveGate.reset()
        if (!panelRoot.cursorActive) {
          panelRoot.cursorActive = true
          return
        }
        if (dy !== 0) panelRoot.moveCursor(dy)
        else if (dx !== 0) panelRoot.adjustCursor(dx)
      }
      onActivateRequested: function(modifiers) {
        if (panelRoot.cursorActive) panelRoot.activateCursor(modifiers)
      }
      onCloseRequested: panelRoot.close()
      onTabRequested: function(direction) { panelRoot.switchPanel(direction) }
      onTextKey: function(t, modifiers) {
        if (modifiers & (Qt.AltModifier | Qt.ControlModifier | Qt.MetaModifier)) return
        if (t === "r" || t === "R") panelRoot.refreshNow()
        else if ((t === "f" || t === "F")
          && panelRoot.cursorActive
          && panelRoot.cursorRow === "diagnostics"
          && panelRoot.diagnosticsSectionItem
          && panelRoot.diagnosticsSectionItem.itemCount > 0) {
          var clampedIdx = Math.max(0, Math.min(panelRoot.diagnosticsSectionItem.itemCount - 1, panelRoot.diagCursorIndex))
          var safeFixId = panelRoot.diagnosticsSectionItem.firstSafeFixIdAt(clampedIdx)
          if (safeFixId !== "") panelRoot.applySafeFix(safeFixId)
        } else if (t === "1" || t === "2" || t === "3" || t === "4") {
          panelRoot.handleQuickDigit(parseInt(t, 10))
        }
      }

      PointerMoveGate {
        id: moveGate
        referenceItem: keyCatcher
      }

      WheelScroll {
        flickable: panelFlick
        gate: moveGate
        enabled: !panelRoot.confirmAudioRestartOpen
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height && !panelRoot.confirmAudioRestartOpen
        ScrollBar.vertical: ScrollBar {
          policy: panelFlick.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        Column {
          id: contentCol
          width: panelFlick.width
          spacing: Style.space(10)

          // --- Section: Hero ---
          PanelHero {
            width: parent.width
            title: panelRoot.heroTitle
            detail: panelRoot.doctorData && panelRoot.doctorData.bios ? panelRoot.doctorData.bios : ""
            meta: panelRoot.heroMeta
            foreground: panelRoot.foreground
            fontFamily: panelRoot.fontFamily
            iconComponent: Component {
              PlainText {
                text: Model.barIconGlyph(panelRoot.dgpuStatus, panelRoot.failCount, panelRoot.hasError)
                color: panelRoot.severity === "urgent"
                  ? panelRoot.urgent
                  : (panelRoot.severity === "warning" ? panelRoot.warningColor : panelRoot.foreground)
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.display
                elide: Text.ElideNone

                Behavior on color {
                  enabled: panelRoot.opened
                  ColorAnimation { duration: Style.duration(180) }
                }
              }
            }
            trailingControl: Component {
              HeroButton {
                id: refreshHeroBtn
                glyph: ""
                tooltip: Model.sanitizePlainText(strings.t("action.refresh"), 80)
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "refresh"
                fontFamily: panelRoot.fontFamily
                onClicked: panelRoot.refreshNow()

                HoverHandler {
                  onPointChanged: {
                    if (hovered && moveGate.moved(refreshHeroBtn, point.position)) {
                      panelRoot.setCursor("refresh")
                    }
                  }
                }

                PlainText {
                  id: refreshGlyph
                  anchors.centerIn: parent
                  text: Model.ICON_REFRESH
                  color: refreshHeroBtn.hot ? panelRoot.accent : refreshHeroBtn.grey
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.heading
                  elide: Text.ElideNone
                  rotation: 0
                  transformOrigin: Item.Center

                  RotationAnimation on rotation {
                    from: 0
                    to: 360
                    duration: Style.duration(900)
                    loops: Animation.Infinite
                    running: panelRoot.refreshing && !Style.reduceMotion && panelRoot.opened
                    onRunningChanged: if (!running) refreshGlyph.rotation = 0
                  }
                }
              }
            }
          }

          // --- Section: Loading State (clean, zero placeholder rows) ---
          BorderSurface {
            visible: panelRoot.initialLoading && !panelRoot.hasData
            width: parent.width
            implicitHeight: loadingCol.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Style.normalFillFor(panelRoot.foreground, panelRoot.accent)
            borderSpec: Border.controlSpec("normal", panelRoot.foreground, panelRoot.accent)

            Column {
              id: loadingCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(12)
              spacing: Style.space(8)

              PlainText {
                width: parent.width
                text: strings.t("subtitle.loading")
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              PranaUi.TelemetryMeter {
                width: parent.width
                fraction: 0.38
                animate: panelRoot.opened
                fillColor: panelRoot.accent
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
              }
            }
          }

          // --- Section: Full Error State (no cached telemetry) ---
          BorderSurface {
            visible: panelRoot.hasError && !panelRoot.hasData && !panelRoot.initialLoading
            width: parent.width
            implicitHeight: fullErrorCol.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Util.alpha(panelRoot.urgent, 0.12)
            borderSpec: Border.flat(Util.alpha(panelRoot.urgent, 0.45), 1)

            Column {
              id: fullErrorCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(12)
              spacing: Style.space(8)

              Row {
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  text: Model.ICON_ALERT
                  color: panelRoot.urgent
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.icon
                  elide: Text.ElideNone
                }

                PlainText {
                  width: Math.max(0, parent.width - Style.space(26))
                  text: panelRoot.lastError || strings.t("subtitle.error")
                  color: panelRoot.urgent
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  wrapMode: Text.WordWrap
                }
              }

              PlainText {
                visible: panelRoot.errorDetail !== ""
                width: parent.width
                text: panelRoot.errorDetail
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }

              Button {
                text: strings.t("action.retry")
                iconText: Model.ICON_REFRESH
                bordered: true
                foreground: panelRoot.foreground
                background: panelRoot.background
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: panelRoot.refreshNow()
              }
            }
          }

          // --- Section: Transient Error Strip (preserves cached telemetry) ---
          BorderSurface {
            visible: panelRoot.hasError && panelRoot.hasData
            width: parent.width
            implicitHeight: Math.max(transientErrRow.implicitHeight, transientRetryBtn.implicitHeight) + Style.space(10)
            radius: Style.cornerRadius
            color: Util.alpha(panelRoot.urgent, 0.12)
            borderSpec: Border.flat(Util.alpha(panelRoot.urgent, 0.45), 1)

            Row {
              id: transientErrRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.right: transientRetryBtn.left
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: Model.ICON_ALERT
                color: panelRoot.urgent
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.iconSmall
                elide: Text.ElideNone
              }

              PlainText {
                width: Math.max(0, parent.width - Style.space(22))
                text: panelRoot.lastError
                color: panelRoot.urgent
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }

            PanelActionButton {
              id: transientRetryBtn
              anchors.right: parent.right
              anchors.rightMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              iconText: Model.ICON_REFRESH
              foreground: panelRoot.urgent
              hoverColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              fontSize: Style.font.iconSmall
              tooltipText: Model.sanitizePlainText(strings.t("action.retry"), 80)
              onClicked: panelRoot.refreshNow()
            }
          }

          // --- Section: 3-Tier Semantic Alert Pills ---
          Flow {
            visible: panelRoot.hasData && panelRoot.activeAlerts.length > 0
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              model: panelRoot.activeAlerts

              delegate: BorderSurface {
                required property var modelData
                readonly property color pillColor: modelData.severity === "urgent"
                  ? panelRoot.urgent
                  : panelRoot.warningColor

                implicitWidth: Math.min(contentCol.width, pillRow.implicitWidth + Style.space(14))
                implicitHeight: pillRow.implicitHeight + Style.space(6)
                radius: Style.cornerRadius
                color: Util.alpha(pillColor, 0.14)
                borderSpec: Border.flat(Util.alpha(pillColor, 0.45), 1)

                Row {
                  id: pillRow
                  anchors.centerIn: parent
                  spacing: Style.space(5)

                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.severity === "urgent"
                      ? Model.ICON_ALERT
                      : (Model.ICON_WARN || Model.ICON_ALERT)
                    color: pillColor
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideNone
                  }

                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, contentCol.width - Style.space(34)))
                    text: modelData.text
                    color: pillColor
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }
            }
          }

          // --- Section: Telemetry ---
          PanelSeparator {
            visible: panelRoot.hasData
            foreground: panelRoot.foreground
          }

          Column {
            visible: panelRoot.hasData
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.telemetry")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            // Battery meter + charge type (hidden on desktops without batteries)
            Column {
              visible: panelRoot.hasBattery
              width: parent.width
              spacing: Style.space(4)

              RowLayout {
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  text: strings.t("label.battery")
                  color: panelRoot.dim
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  Layout.fillWidth: true
                  horizontalAlignment: Qt.AlignTrailing
                  text: panelRoot.formatPowerText()
                  color: panelRoot.foreground
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              PranaUi.TelemetryMeter {
                width: parent.width
                fraction: panelRoot.doctorData && panelRoot.doctorData.batCapacity !== null
                  ? panelRoot.doctorData.batCapacity / 100.0
                  : 0
                animate: panelRoot.opened
                fillColor: panelRoot.doctorData && panelRoot.doctorData.batCapacity !== null && panelRoot.discharging
                  ? (panelRoot.doctorData.batCapacity <= 15
                      ? panelRoot.urgent
                      : (panelRoot.doctorData.batCapacity <= 25 ? panelRoot.warningColor : panelRoot.accent))
                  : panelRoot.accent
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                markers: panelRoot.hasChargeEndControl && panelRoot.effectiveChargeEnd > 0 && panelRoot.effectiveChargeEnd < 100
                  ? [{ position: panelRoot.effectiveChargeEnd / 100.0, color: Util.alpha(panelRoot.foreground, 0.78) }]
                  : []
                tooltipText: Model.sanitizePlainText(panelRoot.formatPowerText(), 160)
              }

              RowLayout {
                visible: !!(panelRoot.doctorData && panelRoot.doctorData.chargeType)
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  text: strings.t("label.chargeType")
                  color: panelRoot.dim
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  Layout.fillWidth: true
                  horizontalAlignment: Qt.AlignTrailing
                  text: panelRoot.doctorData && panelRoot.doctorData.chargeType
                    ? (typeof Model.humanizeToken === "function"
                        ? Model.humanizeToken(panelRoot.doctorData.chargeType)
                        : panelRoot.doctorData.chargeType)
                    : ""
                  color: panelRoot.doctorData && panelRoot.doctorData.chargeType === "Fast"
                    ? panelRoot.warningColor
                    : panelRoot.foreground
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }

            // Thermals meter (30-100C scale)
            Column {
              visible: panelRoot.hasThermalsTelemetry()
              width: parent.width
              spacing: Style.space(4)

              RowLayout {
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  text: strings.t("label.thermals")
                  color: panelRoot.dim
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  Layout.fillWidth: true
                  horizontalAlignment: Qt.AlignTrailing
                  text: panelRoot.formatThermalsText()
                  color: panelRoot.pkgTempC !== null && panelRoot.pkgTempC >= 95
                    ? panelRoot.urgent
                    : ((panelRoot.pkgTempC !== null && panelRoot.pkgTempC >= 80)
                        || (panelRoot.doctorData && panelRoot.doctorData.thermaldClamp)
                        ? panelRoot.warningColor
                        : panelRoot.foreground)
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              PranaUi.TelemetryMeter {
                visible: panelRoot.pkgTempC !== null
                width: parent.width
                fraction: panelRoot.pkgTempC !== null ? (panelRoot.pkgTempC - 30.0) / 70.0 : 0
                animate: panelRoot.opened
                fillColor: panelRoot.pkgTempC !== null && panelRoot.pkgTempC >= 95
                  ? panelRoot.urgent
                  : ((panelRoot.pkgTempC !== null && panelRoot.pkgTempC >= 80)
                      || (panelRoot.doctorData && panelRoot.doctorData.thermaldClamp)
                      ? panelRoot.warningColor
                      : panelRoot.accent)
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                markers: [{ position: (80.0 - 30.0) / 70.0, color: Util.alpha(panelRoot.warningColor, 0.65) }]
                tooltipText: Model.sanitizePlainText(panelRoot.formatThermalsText(), 160)
              }
            }

            // Fans meter (0-5500 RPM scale, hidden when fan sensors absent)
            Column {
              visible: panelRoot.hasFansTelemetry()
              width: parent.width
              spacing: Style.space(4)

              RowLayout {
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  text: strings.t("label.fans")
                  color: panelRoot.dim
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  Layout.fillWidth: true
                  horizontalAlignment: Qt.AlignTrailing
                  text: panelRoot.formatFansText()
                  color: panelRoot.maxFanRpm >= 4500 ? panelRoot.warningColor : panelRoot.foreground
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              PranaUi.TelemetryMeter {
                width: parent.width
                fraction: panelRoot.maxFanRpm / 5500.0
                animate: panelRoot.opened
                fillColor: panelRoot.maxFanRpm >= 4500
                  ? panelRoot.warningColor
                  : Util.alpha(panelRoot.foreground, 0.78)
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                tooltipText: Model.sanitizePlainText(panelRoot.formatFansText(), 160)
              }
            }

            // Compact Profile & Health rows
            GridLayout {
              width: parent.width
              columns: 2
              columnSpacing: Style.space(10)
              rowSpacing: Style.space(4)

              PlainText {
                text: strings.t("label.profile")
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
              }

              PlainText {
                Layout.fillWidth: true
                horizontalAlignment: Qt.AlignTrailing
                text: panelRoot.formatProfileText()
                color: panelRoot.foreground
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
              }

              PlainText {
                text: strings.t("label.health")
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(4)

                Item { Layout.fillWidth: true }

                PlainText {
                  text: panelRoot.failCount > 0
                    ? (Model.ICON_FAIL || Model.ICON_ALERT)
                    : (panelRoot.warnCount > 0
                        ? (Model.ICON_WARN || Model.ICON_ALERT)
                        : (Model.ICON_OK || "\u{F012C}"))
                  color: panelRoot.failCount > 0
                    ? panelRoot.urgent
                    : (panelRoot.warnCount > 0 ? panelRoot.warningColor : panelRoot.accent)
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideNone
                }

                PlainText {
                  horizontalAlignment: Qt.AlignTrailing
                  color: panelRoot.failCount > 0
                    ? panelRoot.urgent
                    : (panelRoot.warnCount > 0 ? panelRoot.warningColor : panelRoot.foreground)
                  text: panelRoot.doctorData
                    ? strings.t("label.healthSummary")
                        .arg(Commons.I18n.formatNumber(panelRoot.doctorData.okCount))
                        .arg(Commons.I18n.formatNumber(panelRoot.warnCount))
                        .arg(Commons.I18n.formatNumber(panelRoot.failCount))
                    : "…"
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }

          // --- Section: Live Trends (Daemon Ring Buffer Sparkline) ---
          PanelSeparator {
            visible: panelRoot.hasData && panelRoot.ringSamples.length >= 2
            foreground: panelRoot.foreground
          }

          Column {
            id: trendsSection
            visible: panelRoot.hasData && panelRoot.ringSamples.length >= 2
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.trends")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.SparklineChart {
              width: parent.width
              samples: (panelRoot.opened || panelRoot.isPreview) ? panelRoot.ringSamples : []
              activeMetric: panelRoot.chartMetric
              animate: panelRoot.opened
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "trends"
              cursorIndex: panelRoot.chartMetrics.indexOf(panelRoot.chartMetric)
              moveGate: moveGate
              wattsLabel: strings.t("chart.watts")
              tempLabel: strings.t("chart.temp")
              fansLabel: strings.t("chart.fans")
              dgpuLabel: strings.t("chart.dgpu")
              tempUnit: strings.t("label.tempCelsius")
              wattsUnit: strings.t("label.powerWatts")
              rpmUnit: strings.t("label.fanSingleRpm")
              pctUnit: strings.t("label.percentValue")
              dgpuActiveLabel: strings.t("label.dgpuActive")
              dgpuIdleLabel: strings.t("label.dgpuSuspended")
              tooltipTemplate: strings.t("chart.tooltip")
              foreground: panelRoot.foreground
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(trendsSection)
              onMetricSelected: function(metric) { panelRoot.chartMetric = metric }
              onTabHovered: function() { panelRoot.setCursor("trends") }
            }
          }

          // --- Section: Active Leases & Policy ---
          PanelSeparator {
            visible: panelRoot.hasData && panelRoot.daemonConnected && (panelRoot.leases.length > 0 || panelRoot.hasPolicyStatus)
            foreground: panelRoot.foreground
          }

          Column {
            visible: panelRoot.hasData && panelRoot.daemonConnected && (panelRoot.leases.length > 0 || panelRoot.hasPolicyStatus)
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.leases")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.LeaseStrip {
              width: parent.width
              leases: panelRoot.leases
              policyStatus: panelRoot.policyStatus
              refMonotonicNs: panelRoot.refMonotonicNs
              refWallMs: panelRoot.refWallMs
              nowWallMs: panelRoot.nowWallMs
              pendingControls: panelRoot.pendingControls
              extendTooltip: strings.t("action.leaseExtend").arg(panelRoot.formatTtlLabel(panelRoot.defaultLeaseMinutes))
              commitTooltip: strings.t("action.leaseCommit")
              revertTooltip: strings.t("action.leaseRevert")
              reloadPolicyTooltip: strings.t("action.reloadPolicy")
              ownerManualLabel: strings.t("label.leaseOwnerManual")
              ownerPolicyLabel: strings.t("label.leaseOwnerPolicy")
              leaseHeldLabel: strings.t("label.leaseHeld")
              leaseExpiringLabel: strings.t("label.leaseExpiring")
              policySummaryText: panelRoot.policyRuleCount > 0
                ? strings.tn("label.policyRules", panelRoot.policyRuleCount)
                    .arg(Commons.I18n.formatNumber(panelRoot.policyRuleCount))
                : strings.t("label.policyNone")
              formatKnobFn: panelRoot.formatKnobLabel
              formatRemainingFn: panelRoot.formatDurationMs
              hasCursor: panelRoot.cursorActive && (panelRoot.cursorRow === "policyReload" || panelRoot.cursorRow.indexOf("lease:") === 0)
              cursorRowKey: panelRoot.cursorRow
              actionCursorIndex: panelRoot.leaseActionIndex
              moveGate: moveGate
              foreground: panelRoot.foreground
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              onActiveItemChanged: function(item) { panelRoot.ensureCursorVisible(item) }
              onActionHovered: function(rowKey, actionIdx) {
                panelRoot.leaseActionIndex = actionIdx
                panelRoot.setCursor(rowKey)
              }
              onExtendRequested: function(id) {
                if (!panelRoot.isPreview && panelRoot.svc) panelRoot.svc.extendLease(id, panelRoot.defaultLeaseMinutes)
              }
              onCommitRequested: function(id) {
                if (!panelRoot.isPreview && panelRoot.svc) panelRoot.svc.commitLease(id)
              }
              onRevertRequested: function(id) {
                if (!panelRoot.isPreview && panelRoot.svc) panelRoot.svc.revertLease(id)
              }
              onReloadPolicyRequested: {
                if (!panelRoot.isPreview && panelRoot.svc) panelRoot.svc.reloadPolicy()
              }
            }
          }

          // --- Section: Scenes ---
          PanelSeparator {
            visible: panelRoot.hasData && panelRoot.sceneRows.length > 0
            foreground: panelRoot.foreground
          }

          Column {
            id: scenesSection
            visible: panelRoot.hasData && panelRoot.sceneRows.length > 0
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.scenes")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            Repeater {
              model: panelRoot.sceneRows

              delegate: PranaUi.SegmentedRow {
                required property var modelData
                required property int index
                readonly property bool isActiveSceneRow: panelRoot.cursorActive
                  && panelRoot.cursorRow === "scenes"
                  && Math.floor(panelRoot.sceneCursorIndex / 4) === index
                width: scenesSection.width
                options: modelData
                value: panelRoot.activeSceneName
                busy: panelRoot.isAnyScenePending
                hasCursor: isActiveSceneRow
                cursorIndex: isActiveSceneRow ? (panelRoot.sceneCursorIndex % 4) : -1
                moveGate: moveGate
                foreground: panelRoot.foreground
                background: panelRoot.background
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                fontSize: Style.font.bodySmall
                onIsActiveSceneRowChanged: if (isActiveSceneRow) panelRoot.ensureCursorVisible(this)
                onPicked: function(name) { panelRoot.activateScene(name) }
                onChipHovered: function(chipIdx) {
                  panelRoot.sceneCursorIndex = index * 4 + chipIdx
                  panelRoot.setCursor("scenes")
                }
              }
            }
          }

          // --- Section: Controls ---
          PanelSeparator {
            visible: panelRoot.hasData && panelRoot.ctlData !== null
            foreground: panelRoot.foreground
          }

          Column {
            id: controlsSection
            visible: panelRoot.hasData && panelRoot.ctlData !== null
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.controls")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            // Temporary Lease TTL picker (shown when connected to daemon)
            RowLayout {
              id: ttlRow
              visible: panelRoot.daemonConnected
              width: parent.width
              spacing: Style.space(8)

              PlainText {
                text: strings.t("ttl.label")
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
              }

              PranaUi.SegmentedRow {
                Layout.fillWidth: true
                options: panelRoot.ttlOptions
                value: String(panelRoot.selectedTtlMinutes)
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "ttl"
                moveGate: moveGate
                foreground: panelRoot.foreground
                background: panelRoot.background
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                fontSize: Style.font.caption
                padY: Style.space(3)
                onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(ttlRow)
                onPicked: function(v) {
                  panelRoot._ttlUserPicked = true
                  panelRoot.selectedTtlMinutes = Number(v)
                }
                onChipHovered: panelRoot.setCursor("ttl")
              }
            }

            // Power Preset / Platform Profile segmented selector
            PranaUi.SegmentedRow {
              id: presetPicker
              visible: panelRoot.presetOptions.length > 0
              width: parent.width
              options: panelRoot.presetOptions
              value: panelRoot.effectivePreset
              locked: !panelRoot.canWritePresets
              lockedTooltip: strings.t("control.lockedTooltip")
              busy: panelRoot.isPending("preset") || panelRoot.isPending("profile") || panelRoot.isPending("platform_profile")
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "preset"
              moveGate: moveGate
              foreground: panelRoot.foreground
              background: panelRoot.background
              accent: panelRoot.accent
              fontFamily: panelRoot.fontFamily
              fontSize: Style.font.bodySmall
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(presetPicker)
              onPicked: function(v) { panelRoot.applyPresetOrProfile(v) }
              onChipHovered: panelRoot.setCursor("preset")
            }

            // Cross-OEM gated hardware toggles
            Column {
              width: parent.width
              spacing: Style.space(2)

              PranaUi.ControlSwitchRow {
                id: conservationRow
                visible: panelRoot.hasConservationControl
                width: parent.width
                rowKey: "conservation"
                iconText: Model.ICON_CONSERVE
                label: strings.t("control.conservation")
                checked: panelRoot.hasConservationControl
                  && !!panelRoot.optimistic("conservation_mode", panelRoot.ctlData.conservation)
                writable: panelRoot.isKnobWritable("conservation_mode")
                busy: panelRoot.isPending("conservation_mode")
                lockedTooltip: strings.t("control.lockedTooltip")
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "conservation"
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                moveGate: moveGate
                onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(conservationRow)
                onRowHovered: function(k) { panelRoot.setCursor(k) }
                onToggled: panelRoot.toggleControl("conservation", "conservation_mode", checked)
              }

              PranaUi.ControlSwitchRow {
                id: cameraRow
                visible: panelRoot.hasCameraControl
                width: parent.width
                rowKey: "camera"
                iconText: Model.ICON_CAMERA
                label: strings.t("control.camera")
                checked: panelRoot.hasCameraControl
                  && !!panelRoot.optimistic("camera_power", panelRoot.ctlData.camera)
                writable: panelRoot.isKnobWritable("camera_power")
                busy: panelRoot.isPending("camera_power")
                lockedTooltip: strings.t("control.lockedTooltip")
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "camera"
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                moveGate: moveGate
                onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(cameraRow)
                onRowHovered: function(k) { panelRoot.setCursor(k) }
                onToggled: panelRoot.toggleControl("camera", "camera_power", checked)
              }

              PranaUi.ControlSwitchRow {
                id: fnLockRow
                visible: panelRoot.hasFnLockControl
                width: parent.width
                rowKey: "fnLock"
                iconText: Model.ICON_FNLOCK
                label: strings.t("control.fnLock")
                checked: panelRoot.hasFnLockControl
                  && !!panelRoot.optimistic("fn_lock", panelRoot.ctlData.fnLock)
                writable: panelRoot.isKnobWritable("fn_lock")
                busy: panelRoot.isPending("fn_lock")
                lockedTooltip: strings.t("control.lockedTooltip")
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "fnLock"
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                moveGate: moveGate
                onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(fnLockRow)
                onRowHovered: function(k) { panelRoot.setCursor(k) }
                onToggled: panelRoot.toggleControl("fn-lock", "fn_lock", checked)
              }

              PranaUi.ControlSwitchRow {
                id: usbRow
                visible: panelRoot.hasUsbControl
                width: parent.width
                rowKey: "usbCharging"
                iconText: Model.ICON_USB
                label: strings.t("control.usbCharging")
                checked: panelRoot.hasUsbControl
                  && !!panelRoot.optimistic("usb_charging", panelRoot.ctlData.usbCharging)
                writable: panelRoot.isKnobWritable("usb_charging")
                busy: panelRoot.isPending("usb_charging")
                lockedTooltip: strings.t("control.lockedTooltip")
                hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "usbCharging"
                foreground: panelRoot.foreground
                accent: panelRoot.accent
                fontFamily: panelRoot.fontFamily
                moveGate: moveGate
                onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(usbRow)
                onRowHovered: function(k) { panelRoot.setCursor(k) }
                onToggled: panelRoot.toggleControl("usb-charging", "usb_charging", checked)
              }
            }

            // Keyboard Backlight — compact 3-step segmented (<=2 levels) or stepped slider (>2 levels)
            CursorSurface {
              id: kbdRow
              visible: panelRoot.hasKbdControl
              width: parent.width
              implicitHeight: kbdSegmentedMode
                ? Math.max(Style.space(34), kbdSegRow.implicitHeight + Style.space(6))
                : (kbdSliderCol.implicitHeight + Style.space(10))
              foreground: panelRoot.foreground
              accent: panelRoot.accent
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "kbd"
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(kbdRow)

              readonly property bool kbdSegmentedMode: panelRoot.ctlData !== null
                && Number(panelRoot.ctlData.kbdMaxBrightness || 2) <= 2
              readonly property bool kbdWritable: panelRoot.isKnobWritable("kbd_backlight")

              // Compact inline segmented mode (Off / Low / High)
              RowLayout {
                id: kbdSegRow
                visible: kbdRow.kbdSegmentedMode
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                PlainText {
                  text: Model.ICON_KBD
                  color: kbdRow.kbdWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.55)
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.iconSmall
                  elide: Text.ElideNone
                }

                PlainText {
                  Layout.fillWidth: true
                  text: strings.t("control.kbdLight")
                  color: kbdRow.kbdWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.65)
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.body
                }

                PranaUi.SegmentedRow {
                  Layout.preferredWidth: Math.round(controlsSection.width * 0.48)
                  options: panelRoot.kbdSegmentOptions
                  value: String(panelRoot.effectiveKbdLevel)
                  locked: !kbdRow.kbdWritable
                  lockedTooltip: strings.t("control.lockedTooltip")
                  busy: panelRoot.isPending("kbd_backlight")
                  moveGate: moveGate
                  foreground: panelRoot.foreground
                  background: panelRoot.background
                  accent: panelRoot.accent
                  fontFamily: panelRoot.fontFamily
                  fontSize: Style.font.caption
                  padY: Style.space(3)
                  onPicked: function(v) { panelRoot.applyKbdLevel(Number(v)) }
                  onChipHovered: panelRoot.setCursor("kbd")
                }
              }

              // Multi-level stepped slider mode (>2 levels)
              Column {
                id: kbdSliderCol
                visible: !kbdRow.kbdSegmentedMode
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  PlainText {
                    text: Model.ICON_KBD
                    color: kbdRow.kbdWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.55)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.iconSmall
                    elide: Text.ElideNone
                  }

                  PlainText {
                    Layout.fillWidth: true
                    text: strings.t("control.kbdLight")
                    color: kbdRow.kbdWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.65)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.body
                  }

                  PlainText {
                    visible: !kbdRow.kbdWritable
                    text: Model.ICON_LOCK || "\u{F033E}"
                    color: Util.alpha(panelRoot.foreground, 0.48)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideNone
                  }

                  PlainText {
                    horizontalAlignment: Qt.AlignTrailing
                    text: Commons.I18n.formatNumber(Math.round(kbdSlider.liveValue))
                      + "/"
                      + Commons.I18n.formatNumber(panelRoot.ctlData ? Number(panelRoot.ctlData.kbdMaxBrightness || 0) : 0)
                    color: panelRoot.dim
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                PanelSlider {
                  id: kbdSlider
                  property bool _dragArmed: false
                  width: parent.width
                  bar: panelRoot.bar
                  enabled: kbdRow.kbdWritable && !panelRoot.isPending("kbd_backlight")
                  opacity: kbdRow.kbdWritable ? 1.0 : 0.45
                  minimum: 0
                  maximum: panelRoot.ctlData ? Math.max(1, Number(panelRoot.ctlData.kbdMaxBrightness || 1)) : 1
                  step: 1
                  integer: true
                  tickCount: Math.min(11, Math.round(maximum) + 1)
                  value: panelRoot.effectiveKbdLevel
                  trackColor: Style.selectedFillFor(panelRoot.foreground, panelRoot.accent)
                  fillColor: panelRoot.accent
                  knobColor: panelRoot.foreground
                  tickColor: panelRoot.background
                  onDraggingChanged: if (dragging) _dragArmed = true
                  onMoved: if (!dragging) { _dragArmed = false; liveValue = value }
                  onReleased: function(v) {
                    if (!_dragArmed) {
                      liveValue = value
                      return
                    }
                    _dragArmed = false
                    panelRoot.applyKbdLevel(Math.round(v))
                  }

                  Item {
                    anchors.fill: parent
                    z: 1
                    WheelScroll {
                      flickable: panelFlick
                      gate: moveGate
                      enabled: !panelRoot.confirmAudioRestartOpen
                    }
                  }
                }
              }

              HoverHandler {
                id: kbdHover
                onPointChanged: {
                  if (hovered && moveGate.moved(kbdRow, point.position)) {
                    panelRoot.setCursor("kbd")
                  }
                }
              }

              PanelToolTip {
                visible: !kbdRow.kbdWritable && kbdHover.hovered
                text: Model.sanitizePlainText(strings.t("control.lockedTooltip"), 160)
                fontFamily: panelRoot.fontFamily
              }
            }

            // Generic Battery Charge Start Threshold
            CursorSurface {
              id: chargeStartRow
              visible: panelRoot.hasChargeStartControl
              width: parent.width
              implicitHeight: chargeStartCol.implicitHeight + Style.space(8)
              foreground: panelRoot.foreground
              accent: panelRoot.accent
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "chargeStart"
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(chargeStartRow)

              readonly property bool startWritable: panelRoot.isKnobWritable("charge_control_start_threshold")

              Column {
                id: chargeStartCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  PlainText {
                    Layout.fillWidth: true
                    text: strings.t("label.chargeStart")
                    color: chargeStartRow.startWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.65)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }

                  PlainText {
                    visible: !chargeStartRow.startWritable
                    text: Model.ICON_LOCK || "\u{F033E}"
                    color: Util.alpha(panelRoot.foreground, 0.48)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideNone
                  }

                  PlainText {
                    horizontalAlignment: Qt.AlignTrailing
                    text: strings.t("label.percentValue").arg(
                      Commons.I18n.formatNumber(
                        chargeStartRow.startWritable
                          ? Math.round(chargeStartSlider.liveValue)
                          : panelRoot.effectiveChargeStart
                      )
                    )
                    color: panelRoot.dim
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                PanelSlider {
                  id: chargeStartSlider
                  property bool _dragArmed: false
                  visible: chargeStartRow.startWritable
                  width: parent.width
                  bar: panelRoot.bar
                  enabled: chargeStartRow.startWritable && !panelRoot.isPending("charge_control_start_threshold")
                  minimum: 20
                  maximum: 95
                  step: 5
                  integer: true
                  value: panelRoot.effectiveChargeStart
                  trackColor: Style.selectedFillFor(panelRoot.foreground, panelRoot.accent)
                  fillColor: panelRoot.accent
                  knobColor: panelRoot.foreground
                  tickColor: panelRoot.background
                  onDraggingChanged: if (dragging) _dragArmed = true
                  onMoved: if (!dragging) { _dragArmed = false; liveValue = value }
                  onReleased: function(v) {
                    if (!_dragArmed) {
                      liveValue = value
                      return
                    }
                    _dragArmed = false
                    panelRoot.applyChargeThreshold("start", Math.round(v / 5) * 5)
                  }

                  Item {
                    anchors.fill: parent
                    z: 1
                    WheelScroll {
                      flickable: panelFlick
                      gate: moveGate
                      enabled: !panelRoot.confirmAudioRestartOpen
                    }
                  }
                }
              }

              HoverHandler {
                id: chargeStartHover
                onPointChanged: {
                  if (hovered && moveGate.moved(chargeStartRow, point.position)) {
                    panelRoot.setCursor("chargeStart")
                  }
                }
              }

              PanelToolTip {
                visible: !chargeStartRow.startWritable && chargeStartHover.hovered
                text: Model.sanitizePlainText(strings.t("control.lockedTooltip"), 160)
                fontFamily: panelRoot.fontFamily
              }
            }

            // Generic Battery Charge Stop Threshold
            CursorSurface {
              id: chargeEndRow
              visible: panelRoot.hasChargeEndControl
              width: parent.width
              implicitHeight: chargeEndCol.implicitHeight + Style.space(8)
              foreground: panelRoot.foreground
              accent: panelRoot.accent
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "chargeEnd"
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(chargeEndRow)

              readonly property bool endWritable: panelRoot.isKnobWritable("charge_control_end_threshold")

              Column {
                id: chargeEndCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)

                  PlainText {
                    Layout.fillWidth: true
                    text: strings.t("label.chargeEnd")
                    color: chargeEndRow.endWritable ? panelRoot.foreground : Util.alpha(panelRoot.foreground, 0.65)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }

                  PlainText {
                    visible: !chargeEndRow.endWritable
                    text: Model.ICON_LOCK || "\u{F033E}"
                    color: Util.alpha(panelRoot.foreground, 0.48)
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideNone
                  }

                  PlainText {
                    horizontalAlignment: Qt.AlignTrailing
                    text: strings.t("label.percentValue").arg(
                      Commons.I18n.formatNumber(
                        chargeEndRow.endWritable
                          ? Math.round(chargeEndSlider.liveValue)
                          : panelRoot.effectiveChargeEnd
                      )
                    )
                    color: panelRoot.dim
                    font.family: panelRoot.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                PanelSlider {
                  id: chargeEndSlider
                  property bool _dragArmed: false
                  visible: chargeEndRow.endWritable
                  width: parent.width
                  bar: panelRoot.bar
                  enabled: chargeEndRow.endWritable && !panelRoot.isPending("charge_control_end_threshold")
                  minimum: 40
                  maximum: 100
                  step: 5
                  integer: true
                  value: panelRoot.effectiveChargeEnd
                  trackColor: Style.selectedFillFor(panelRoot.foreground, panelRoot.accent)
                  fillColor: panelRoot.accent
                  knobColor: panelRoot.foreground
                  tickColor: panelRoot.background
                  onDraggingChanged: if (dragging) _dragArmed = true
                  onMoved: if (!dragging) { _dragArmed = false; liveValue = value }
                  onReleased: function(v) {
                    if (!_dragArmed) {
                      liveValue = value
                      return
                    }
                    _dragArmed = false
                    panelRoot.applyChargeThreshold("end", Math.round(v / 5) * 5)
                  }

                  Item {
                    anchors.fill: parent
                    z: 1
                    WheelScroll {
                      flickable: panelFlick
                      gate: moveGate
                      enabled: !panelRoot.confirmAudioRestartOpen
                    }
                  }
                }
              }

              HoverHandler {
                id: chargeEndHover
                onPointChanged: {
                  if (hovered && moveGate.moved(chargeEndRow, point.position)) {
                    panelRoot.setCursor("chargeEnd")
                  }
                }
              }

              PanelToolTip {
                visible: !chargeEndRow.endWritable && chargeEndHover.hovered
                text: Model.sanitizePlainText(strings.t("control.lockedTooltip"), 160)
                fontFamily: panelRoot.fontFamily
              }
            }

            // Read-only guidance hint
            PlainText {
              visible: panelRoot.ctlData !== null && !panelRoot.ctlData.anyWritable
              width: parent.width
              text: strings.t("control.readOnlyHint")
              color: panelRoot.dim
              font.family: panelRoot.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            // Control mutation error banner
            BorderSurface {
              visible: panelRoot.controlError !== ""
              width: parent.width
              implicitHeight: controlErrText.implicitHeight + Style.space(10)
              radius: Style.cornerRadius
              color: Util.alpha(panelRoot.urgent, 0.12)
              borderSpec: Border.flat(Util.alpha(panelRoot.urgent, 0.45), 1)

              PlainText {
                id: controlErrText
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Style.space(8)
                text: panelRoot.controlError
                color: panelRoot.urgent
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }
          }

          // --- Section: Display Hz / VRR / HDR & AC/Battery Switch ---
          PanelSeparator {
            visible: panelRoot.hasDisplaySection
            foreground: panelRoot.foreground
          }

          Column {
            id: displaySectionWrap
            visible: panelRoot.hasDisplaySection
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.display")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.DisplaySection {
              id: displaySection
              width: parent.width
              displayData: panelRoot.displayData
              acOnline: !!(panelRoot.doctorData && panelRoot.doctorData.acOnline)
              activeMode: panelRoot.activeDisplayMode
              pendingControls: panelRoot.pendingControls
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "display"
              moveGate: moveGate
              foreground: panelRoot.foreground
              background: panelRoot.background
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              vrrOnLabel: strings.t("display.vrrOn")
              vrrOffLabel: strings.t("display.vrrOff")
              vrrRangeTemplate: strings.t("display.vrrRange")
              hdrLabel: strings.t("display.hdr")
              dgpuWiredLabel: strings.t("display.dgpuWired")
              dgpuWiredTooltipTemplate: strings.t("display.dgpuWiredTooltip")
              switchAcLabel: strings.t("display.switchAc")
              switchBatteryLabel: strings.t("display.switchBattery")
              hzTemplate: strings.t("display.hz")
              resolutionHzTemplate: strings.t("display.resolutionHz")
              onHasCursorChanged: if (hasCursor) panelRoot.ensureCursorVisible(displaySectionWrap)
              onSwitchModeRequested: function(mode) { panelRoot.applyDisplaySwitch(mode) }
              onRowHovered: panelRoot.setCursor("display")
            }
          }

          // --- Section: Audio Rescue, Bluetooth Codecs & Speaker Modes ---
          PanelSeparator {
            visible: panelRoot.hasAudioSection
            foreground: panelRoot.foreground
          }

          Column {
            id: audioSectionWrap
            visible: panelRoot.hasAudioSection
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.speakers")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.AudioSection {
              id: audioSection
              width: parent.width
              audioData: panelRoot.audioData
              audioHealth: panelRoot.audioHealthData
              audioBt: panelRoot.audioBtData
              audioList: panelRoot.audioListData
              effectiveAudioMode: panelRoot.effectiveAudioMode
              pendingControls: panelRoot.pendingControls
              hasCursor: panelRoot.cursorActive && (
                panelRoot.cursorRow === "audioRescue"
                || panelRoot.cursorRow === "audioBt"
                || panelRoot.cursorRow === "audio"
              )
              cursorSubRow: panelRoot.cursorRow === "audioRescue"
                ? "rescue"
                : (panelRoot.cursorRow === "audioBt" ? "btCodec" : "speakers")
              moveGate: moveGate
              foreground: panelRoot.foreground
              background: panelRoot.background
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              rescueTitle: strings.t("audio.rescueTitle")
              rescueSubtitleTemplate: strings.t("audio.rescueSubtitle")
              rescueGenericSubtitle: strings.t("audio.rescueGenericSubtitle")
              rescueButtonLabel: strings.t("audio.rescueButton")
              dummyOutputWarning: strings.t("audio.dummyOutputWarning")
              xrunsWarningText: {
                var xruns = panelRoot.audioHealthData
                  ? Math.max(0, Math.round(Number(panelRoot.audioHealthData.totalXruns || 0)))
                  : 0
                return xruns > 0
                  ? strings.tn("audio.xrunsWarning", xruns).arg(Commons.I18n.formatNumber(xruns))
                  : ""
              }
              errorsWarningText: {
                var errs = panelRoot.audioHealthData
                  ? Math.max(0, Math.round(Number(panelRoot.audioHealthData.totalErrors || 0)))
                  : 0
                return errs > 0
                  ? strings.tn("audio.errorsWarning", errs).arg(Commons.I18n.formatNumber(errs))
                  : ""
              }
              clockInfoTemplate: strings.t("audio.clockInfo")
              btHeaderLabel: strings.t("audio.btHeader")
              btStuckBadge: strings.t("audio.btStuckBadge")
              speakerModesLabel: strings.t("audio.speakerModes")
              restartNoticeText: strings.t("audio.restartNotice")
              modeMusicLabel: strings.t("audio.music")
              modeDynamicLabel: strings.t("audio.dynamic")
              modeOffLabel: strings.t("audio.off")
              onActiveItemChanged: function(item) { panelRoot.ensureCursorVisible(item) }
              onRescueRequested: function(devId) { panelRoot.rescueBluetooth(devId) }
              onBtCodecRequested: function(codec, devId) { panelRoot.applyBtCodec(codec, devId) }
              onSpeakerModeRequested: function(mode, requiresRestart) {
                panelRoot.requestSpeakerMode(mode, requiresRestart)
              }
              onSubRowHovered: function(subRow) {
                if (subRow === "rescue") panelRoot.setCursor("audioRescue")
                else if (subRow === "btCodec") panelRoot.setCursor("audioBt")
                else panelRoot.setCursor("audio")
              }
            }
          }

          // --- Section: Discrete GPU (hidden on iGPU-only systems) ---
          PanelSeparator {
            visible: panelRoot.hasDgpu
            foreground: panelRoot.foreground
          }

          Column {
            visible: panelRoot.hasDgpu
            width: parent.width
            spacing: Style.space(6)

            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              PanelSectionHeader {
                text: strings.t("section.gpu")
                foreground: panelRoot.foreground
                fontFamily: panelRoot.fontFamily
              }

              Item { Layout.fillWidth: true }

              BorderSurface {
                readonly property color badgeColor: panelRoot.dgpuStatus === "active"
                  ? (panelRoot.discharging ? panelRoot.urgent : panelRoot.warningColor)
                  : (panelRoot.dgpuStatus === "suspended" ? panelRoot.accent : panelRoot.dim)

                implicitWidth: dgpuBadgeText.implicitWidth + Style.space(12)
                implicitHeight: dgpuBadgeText.implicitHeight + Style.space(4)
                radius: Style.cornerRadius
                color: Util.alpha(badgeColor, 0.14)
                borderSpec: Border.flat(Util.alpha(badgeColor, 0.4), 1)

                PlainText {
                  id: dgpuBadgeText
                  anchors.centerIn: parent
                  text: panelRoot.formatDgpuLabel()
                  color: parent.badgeColor
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  elide: Text.ElideNone
                }
              }
            }

            // No active clients
            PlainText {
              visible: panelRoot.gpuData !== null && panelRoot.gpuData.totalClients === 0
              width: parent.width
              text: strings.t("label.noClients")
              color: panelRoot.dim
              font.family: panelRoot.fontFamily
              font.pixelSize: Style.font.caption
            }

            // Hydrating active client PIDs (avoids flickering "+N more")
            PlainText {
              visible: panelRoot.gpuData !== null
                && panelRoot.gpuData.totalClients > 0
                && !panelRoot.gpuData.clientsHydrated
                && (!Array.isArray(panelRoot.gpuData.clients) || panelRoot.gpuData.clients.length === 0)
              width: parent.width
              text: strings.t("label.clientsLoading")
              color: panelRoot.dim
              font.family: panelRoot.fontFamily
              font.pixelSize: Style.font.caption
            }

            // Hydrated active client list
            Column {
              visible: panelRoot.gpuData !== null
                && panelRoot.gpuData.totalClients > 0
                && (panelRoot.gpuData.clientsHydrated
                    || (Array.isArray(panelRoot.gpuData.clients) && panelRoot.gpuData.clients.length > 0))
              width: parent.width
              spacing: Style.space(3)

              PlainText {
                width: parent.width
                text: panelRoot.gpuData
                  ? strings.tn("label.clientsCount", panelRoot.gpuData.totalClients)
                      .arg(Commons.I18n.formatNumber(panelRoot.gpuData.totalClients))
                  : ""
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Repeater {
                model: panelRoot.gpuData && Array.isArray(panelRoot.gpuData.clients)
                  ? panelRoot.gpuData.clients
                  : []

                delegate: PlainText {
                  required property var modelData
                  width: contentCol.width
                  text: Model.formatTemplate(
                    strings.t("label.clientRow"),
                    [modelData.comm, Commons.I18n.formatNumber(modelData.pid)]
                  )
                  color: panelRoot.foreground
                  font.family: panelRoot.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              PlainText {
                visible: panelRoot.gpuData !== null && Number(panelRoot.gpuData.overflowCount || 0) > 0
                width: parent.width
                text: panelRoot.gpuData
                  ? strings.t("label.clientsOverflow")
                      .arg(Commons.I18n.formatNumber(panelRoot.gpuData.overflowCount))
                  : ""
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            // Honest observability-gap notice for unreadable root-owned PIDs
            Row {
              visible: panelRoot.gpuData !== null && Number(panelRoot.gpuData.unreadablePids || 0) > 0
              width: parent.width
              spacing: Style.space(5)

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: Model.ICON_WARN || Model.ICON_ALERT
                color: panelRoot.warningColor
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideNone
              }

              PlainText {
                width: Math.max(0, parent.width - Style.space(20))
                text: panelRoot.gpuData
                  ? strings.tn("label.unreadablePids", panelRoot.gpuData.unreadablePids)
                      .arg(Commons.I18n.formatNumber(panelRoot.gpuData.unreadablePids))
                  : ""
                color: panelRoot.dim
                font.family: panelRoot.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.WordWrap
              }
            }
          }

          // --- Section: Actionable Diagnostics (Explain + Tier-1 Safe Fix) ---
          PanelSeparator {
            visible: panelRoot.hasDiagnosticsSection
            foreground: panelRoot.foreground
          }

          Column {
            id: diagSectionWrap
            visible: panelRoot.hasDiagnosticsSection
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.findings")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.DiagnosticsSection {
              id: diagSection
              width: parent.width
              findings: panelRoot.findings
              explainData: panelRoot.explainData
              explainLoading: panelRoot.explainLoading
              explainSupported: panelRoot.explainSupported
              fixSupported: panelRoot.fixSupported
              pendingControls: panelRoot.pendingControls
              defaultExpandAll: panelRoot.previewExpandDiagnostics
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "diagnostics"
              cursorIndex: panelRoot.diagCursorIndex
              moveGate: moveGate
              foreground: panelRoot.foreground
              background: panelRoot.background
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              confidenceTemplate: strings.t("diag.confidence")
              safeFixLabel: strings.t("diag.safeFix")
              fixPendingLabel: strings.t("diag.fixPending")
              humanGatedBadge: strings.t("diag.humanGated")
              observeBadge: strings.t("diag.observe")
              rebootRequiredBadge: strings.t("diag.rebootRequired")
              evidenceHeader: strings.t("diag.evidence")
              hintLabel: strings.t("diag.hint")
              loadingExplainText: strings.t("diag.loading")
              observabilityGapLabel: strings.t("diag.observabilityGap")
              expandTooltip: strings.t("diag.expandTooltip")
              collapseTooltip: strings.t("diag.collapseTooltip")
              humanGatedTooltip: strings.t("diag.humanGatedTooltip")
              safeFixShortcutHint: strings.t("diag.safeFixShortcutHint")
              onItemCountChanged: {
                var maxIdx = Math.max(0, itemCount - 1)
                if (panelRoot.diagCursorIndex > maxIdx) panelRoot.diagCursorIndex = maxIdx
              }
              onActiveItemChanged: function(item) { panelRoot.ensureCursorVisible(item) }
              onRowHovered: function(idx) {
                panelRoot.diagCursorIndex = idx
                panelRoot.setCursor("diagnostics")
              }
              onExpandToggled: function(itemKey, expanded) {
                if (expanded && !panelRoot.isPreview && panelRoot.svc && panelRoot.explainSupported && !panelRoot.svc.explainLoaded) {
                  panelRoot.svc.refreshExplain(false)
                }
              }
              onSafeFixRequested: function(remId) { panelRoot.applySafeFix(remId) }
            }
          }

          // --- Section: Utility & Terminal Launchers Footer ---
          PanelSeparator {
            visible: panelRoot.hasData
            foreground: panelRoot.foreground
          }

          Column {
            id: footerSectionWrap
            visible: panelRoot.hasData
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              horizontalAlignment: Qt.AlignLeading
              text: strings.t("section.tools")
              foreground: panelRoot.foreground
              fontFamily: panelRoot.fontFamily
            }

            PranaUi.ActionFooter {
              id: actionFooter
              width: parent.width
              daemonConnected: panelRoot.daemonConnected
              supportsV3: panelRoot.supportsV3
              pendingControls: panelRoot.pendingControls
              lastBundlePath: panelRoot.lastBundlePath
              hasCursor: panelRoot.cursorActive && panelRoot.cursorRow === "footer"
              cursorIndex: panelRoot.footerCursorIndex
              moveGate: moveGate
              foreground: panelRoot.foreground
              background: panelRoot.background
              accent: panelRoot.accent
              warningColor: panelRoot.warningColor
              urgentColor: panelRoot.urgent
              fontFamily: panelRoot.fontFamily
              cockpitLabel: strings.t("footer.cockpit")
              cockpitTooltip: strings.t("footer.cockpitTooltip")
              bundleLabel: strings.t("footer.bundle")
              bundleTooltip: strings.t("footer.bundleTooltip")
              passportLabel: strings.t("footer.passport")
              passportTooltip: strings.t("footer.passportTooltip")
              fwLabel: strings.t("footer.firmware")
              fwTooltip: strings.t("footer.firmwareTooltip")
              securityLabel: strings.t("footer.security")
              securityTooltip: strings.t("footer.securityTooltip")
              historyLabel: strings.t("footer.history")
              historyTooltip: strings.t("footer.historyTooltip")
              setupLabel: strings.t("footer.setup")
              setupTooltip: strings.t("footer.setupTooltip")
              requiresV3Tooltip: strings.t("footer.requiresV3")
              bundleSavedTemplate: strings.t("footer.bundleSaved")
              onActiveItemChanged: function(item) { panelRoot.ensureCursorVisible(item) }
              onActionHovered: function(idx) {
                panelRoot.footerCursorIndex = idx
                panelRoot.setCursor("footer")
              }
              onCockpitRequested: panelRoot.openLiveCockpit()
              onBundleRequested: panelRoot.captureBundle()
              onPassportRequested: panelRoot.copyPassport()
              onQuickToolRequested: function(toolKey, title) {
                panelRoot.launchQuickTool(toolKey, title)
              }
            }
          }
        }
      }
    }
  }
}
