import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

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
  property var gpuData: null
  property string lastError: ""
  property string controlError: ""
  property bool doctorGotOutput: false

  readonly property string pranaBinary: Model.resolveBinary(setting("binary", ""))
  readonly property int refreshSeconds: Model.clampRefreshSeconds(setting("refreshSeconds", 0))
  readonly property bool isPreview: previewState !== ""

  readonly property bool refreshing: doctorProc.running || ctlProc.running || gpuProc.running || controlProc.running
  readonly property string dgpuStatus: gpuData ? gpuData.dgpuStatus : (doctorData ? doctorData.dgpuStatus : "unknown")
  readonly property bool discharging: doctorData ? doctorData.discharging : false
  readonly property int failCount: doctorData ? doctorData.failCount : 0
  readonly property int warnCount: doctorData ? doctorData.warnCount : 0
  readonly property bool hasError: lastError !== ""
  readonly property bool urgentActive: Model.isUrgentState(dgpuStatus, discharging, failCount, hasError)

  function close() {
    popupOpen = false
  }

  function applyPreview() {
    doctorProc.running = false
    ctlProc.running = false
    gpuProc.running = false
    var snap = Model.previewSnapshot(previewState)
    doctorData = snap.doctor
    ctlData = snap.ctl
    gpuData = snap.gpu
    lastError = ""
    controlError = ""
  }

  function refreshAll() {
    if (previewState !== "") {
      applyPreview()
      return
    }
    controlError = ""
    if (!doctorProc.running) {
      doctorGotOutput = false
      doctorProc.command = [root.pranaBinary, "doctor", "--json"]
      doctorProc.running = true
    }
    if (!ctlProc.running) {
      ctlProc.command = [root.pranaBinary, "ctl", "status", "--json"]
      ctlProc.running = true
    }
    if (!gpuProc.running) {
      gpuProc.command = [root.pranaBinary, "gpu", "clients", "--json"]
      gpuProc.running = true
    }
  }

  function runControlCommand(argv) {
    if (isPreview || !argv || controlProc.running) return
    controlError = ""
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
      parts.push(Commons.I18n.formatNumber(doctorData.batPowerUw / 1000000.0, 1) + " W")
    } else if (doctorData.batHealthX10 !== null) {
      parts.push(Commons.I18n.formatNumber(doctorData.batHealthX10 / 10.0, 1) + "%")
    }
    return parts.join(" · ")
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

  function profileLabel(name) {
    var key = "profile." + name
    var translated = strings.t(key)
    return translated === key ? name : translated
  }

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
      var counts = strings.t("label.healthSummary")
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
    else refreshAll()
  }

  onPopupOpenChanged: {
    if (popupOpen) refreshAll()
  }

  Component.onCompleted: {
    if (previewState !== "") applyPreview()
    else refreshAll()
  }

  // Live refresh only while the popup card is open.
  Timer {
    id: openRefreshTimer
    interval: 5000
    repeat: true
    running: root.popupOpen && !root.isPreview
    onTriggered: root.refreshAll()
  }

  // Optional background refresh strictly opt-in via `refreshSeconds` setting.
  Timer {
    id: bgRefreshTimer
    interval: root.refreshSeconds * 1000
    repeat: true
    running: root.refreshSeconds > 0 && !root.popupOpen && !root.isPreview
    onTriggered: root.refreshAll()
  }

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
          root.lastError = ""
        } else if (text && text.trim().length > 0) {
          root.doctorGotOutput = true
          root.lastError = strings.t("error.invalidJson")
        }
      }
    }
    onExited: function(exitCode) {
      if (root.isPreview) return
      if (!root.doctorGotOutput && exitCode !== 0) {
        root.lastError = strings.t("error.binaryMissing")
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
    id: gpuProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.isPreview) return
        var parsed = Model.parseGpuClients(text)
        if (parsed) root.gpuData = parsed
      }
    }
  }

  Process {
    id: controlProc
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.controlError = strings.t("error.controlFailed").arg(Commons.I18n.formatNumber(exitCode))
      } else {
        root.controlError = ""
      }
      root.refreshAll()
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
        root.refreshAll()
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
            text: root.doctorData
              ? strings.t("subtitle.modelBios").arg(root.doctorData.model).arg(root.doctorData.bios)
              : strings.t("subtitle.loading")
            font.pixelSize: Style.font.caption
            opacity: 0.72
          }
        }

        Button {
          iconText: Model.ICON_REFRESH
          iconSpinning: root.refreshing
          tooltipText: Model.sanitizePlainText(strings.t("action.refresh"), 80)
          bordered: true
          onClicked: root.refreshAll()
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

      PanelSeparator {
        visible: root.ctlData !== null
        foreground: Commons.Color.popups.text
      }

      // Controls section
      PanelSectionHeader {
        visible: root.ctlData !== null
        text: strings.t("section.controls")
        foreground: Commons.Color.popups.text
      }

      RowLayout {
        visible: root.ctlData !== null && root.ctlData.profileChoices.length > 0
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.ctlData ? root.ctlData.profileChoices : []
          delegate: Button {
            required property string modelData
            Layout.fillWidth: true
            text: root.profileLabel(modelData)
            fontSize: Style.font.caption
            bordered: true
            selected: root.ctlData !== null && root.ctlData.profile === modelData
            enabled: root.isKnobWritable("platform_profile") && !controlProc.running
            opacity: enabled || selected ? 1.0 : 0.55
            onClicked: root.runControlCommand(Model.buildProfileCommand(root.pranaBinary, modelData))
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
        fontSize: Style.font.caption
        bordered: true
        selected: !!(root.ctlData && root.ctlData.kbdBrightness > 0)
        enabled: root.isKnobWritable("kbd_backlight") && !controlProc.running
        opacity: enabled || selected ? 1.0 : 0.55
        onClicked: {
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
        foreground: Commons.Color.popups.text
      }

      // dGPU section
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
          visible: !root.gpuData || root.gpuData.clients.length === 0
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
            text: (modelData.severity === "fail" ? "[FAIL] " : "[WARN] ") + modelData.title
            color: modelData.severity === "fail" ? Commons.Color.urgent : Commons.Color.popups.text
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }
      }
    }
  }
}
