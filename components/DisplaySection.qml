import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Compact Display Hz / VRR / HDR quick status card paired with an AC/Battery
// display-mode switcher (complementing omarchy.monitor without duplicating
// brightness sliders or multi-monitor layout editors).
Column {
  id: root

  property var displayData: null
  property bool acOnline: false
  property string activeMode: ""
  property var pendingControls: ({})
  property bool hasCursor: false
  property var moveGate: null
  property color foreground: Commons.Color.popups.text
  property color background: Commons.Color.popups.background
  property color accent: Commons.Color.accent
  property color warningColor: Commons.Color.warning
  property color urgentColor: Commons.Color.urgent
  property string fontFamily: Style.font.family

  // Localized labels passed from Panel.qml
  property string vrrOnLabel: "VRR"
  property string vrrOffLabel: "VRR off"
  property string vrrRangeTemplate: "VRR %1\u2013%2 Hz"
  property string hdrLabel: "HDR"
  property string dgpuWiredLabel: "dGPU wired"
  property string dgpuWiredTooltipTemplate: "Connected via discrete GPU: %1"
  property string switchAcLabel: "AC Mode"
  property string switchBatteryLabel: "Battery Mode"
  property string hzTemplate: "%1 Hz"
  property string resolutionHzTemplate: "%1\u00D7%2 \u00B7 %3"

  signal switchModeRequested(string mode)
  signal rowHovered()

  function _isList(value) {
    return !!(value && typeof value.length === "number" && typeof value !== "string")
  }

  readonly property var primary: displayData && displayData.primary ? displayData.primary : null
  readonly property bool hasContent: !!(displayData && (primary !== null || displayData.anyDgpuWired))
  readonly property bool showSwitch: !!(displayData && displayData.hyprlandAvailable === true)

  readonly property var switchOptions: [
    { value: "ac", label: switchAcLabel },
    { value: "battery", label: switchBatteryLabel }
  ]

  // Visual highlight tracks last switched mode or current power source while both buttons remain clickable.
  readonly property string activeSwitchHint: activeMode !== "" ? activeMode : (acOnline ? "ac" : "battery")

  readonly property int primaryRefreshHz: {
    if (!primary) return 0
    if (primary.refreshHzRounded !== undefined && primary.refreshHzRounded !== null && isFinite(Number(primary.refreshHzRounded))) {
      return Math.round(Number(primary.refreshHzRounded))
    }
    if (primary.refreshHz !== undefined && primary.refreshHz !== null && isFinite(Number(primary.refreshHz))) {
      return Math.round(Number(primary.refreshHz))
    }
    return 0
  }

  readonly property string primaryModeText: {
    if (!primary) return ""
    var w = primary.width !== undefined && primary.width !== null ? Math.round(Number(primary.width)) : 0
    var h = primary.height !== undefined && primary.height !== null ? Math.round(Number(primary.height)) : 0
    var hz = primaryRefreshHz
    if (w > 0 && h > 0 && hz > 0) {
      return root.resolutionHzTemplate
        .arg(Commons.I18n.formatNumber(w))
        .arg(Commons.I18n.formatNumber(h))
        .arg(root.hzTemplate.arg(Commons.I18n.formatNumber(hz)))
    }
    if (hz > 0) {
      return root.hzTemplate.arg(Commons.I18n.formatNumber(hz))
    }
    return ""
  }

  readonly property bool showVrrPill: !!(primary && (primary.vrrSupported === true || primary.vrrActive === true))
  readonly property bool vrrActive: !!(primary && primary.vrrActive === true)
  readonly property string vrrRangeTooltip: {
    if (!primary) return ""
    var minHz = Number(primary.vrrMinHz || 0)
    var maxHz = Number(primary.vrrMaxHz || 0)
    if (!isFinite(minHz) || !isFinite(maxHz) || minHz <= 0 || maxHz <= 0) return ""
    return root.vrrRangeTemplate
      .arg(Commons.I18n.formatNumber(Math.round(minHz)))
      .arg(Commons.I18n.formatNumber(Math.round(maxHz)))
  }

  readonly property bool showHdrPill: !!(primary && primary.hdrSupported === true)
  readonly property bool showDgpuBadge: !!((primary && primary.dgpuWired === true)
    || (displayData && displayData.anyDgpuWired === true))
  readonly property bool showCapabilityRow: showVrrPill || showHdrPill || showDgpuBadge

  readonly property string dgpuWiredTooltip: {
    var names = []
    if (displayData && _isList(displayData.dgpuWiredOutputs)) {
      for (var i = 0; i < displayData.dgpuWiredOutputs.length; i++) {
        var outName = String(displayData.dgpuWiredOutputs[i] || "")
        if (outName !== "") names.push(outName)
      }
    }
    if (names.length === 0 && primary && primary.dgpuWired === true && primary.name) {
      names.push(String(primary.name))
    }
    if (names.length === 0) return ""
    return root.dgpuWiredTooltipTemplate.arg(names.join(", "))
  }

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(6)

  // Compact primary display status card
  BorderSurface {
    visible: root.hasContent
    width: parent.width
    implicitHeight: cardCol.implicitHeight + Style.space(14)
    radius: Style.cornerRadius
    color: Style.normalFillFor(root.foreground, root.accent)
    borderSpec: Border.controlSpec("normal", root.foreground, root.accent)

    Column {
      id: cardCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.topMargin: Style.space(7)
      spacing: Style.space(6)

      // Row 1: monitor icon, primary output name, resolution & refresh rate
      RowLayout {
        visible: root.primary !== null
        width: parent.width
        spacing: Style.space(6)

        PlainText {
          text: Model.ICON_MONITOR || "\u{F0379}"
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.iconSmall
          elide: Text.ElideNone
        }

        PlainText {
          Layout.maximumWidth: Math.round(cardCol.width * 0.45)
          text: root.primary && root.primary.name ? String(root.primary.name) : ""
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        PlainText {
          Layout.fillWidth: true
          horizontalAlignment: Qt.AlignTrailing
          text: root.primaryModeText
          color: Util.alpha(root.foreground, 0.82)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      // Row 2: VRR, HDR, and dGPU-wired capability pills
      Flow {
        visible: root.showCapabilityRow
        width: parent.width
        spacing: Style.space(6)

        // VRR pill
        BorderSurface {
          visible: root.showVrrPill
          implicitWidth: vrrLabelText.implicitWidth + Style.space(10)
          implicitHeight: vrrLabelText.implicitHeight + Style.space(4)
          radius: Style.cornerRadius
          color: root.vrrActive
            ? Util.alpha(root.accent, 0.14)
            : Util.alpha(root.foreground, 0.08)
          borderSpec: root.vrrActive
            ? Border.flat(Util.alpha(root.accent, 0.40), 1)
            : Border.none()

          PlainText {
            id: vrrLabelText
            anchors.centerIn: parent
            text: root.vrrActive ? root.vrrOnLabel : root.vrrOffLabel
            color: root.vrrActive ? root.accent : Util.alpha(root.foreground, 0.68)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: root.vrrActive
            elide: Text.ElideNone
          }

          MouseArea {
            id: vrrHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.ArrowCursor
          }

          PanelToolTip {
            visible: vrrHover.containsMouse && root.vrrRangeTooltip !== ""
            text: Model.sanitizePlainText(root.vrrRangeTooltip, 160)
            fontFamily: root.fontFamily
          }
        }

        // HDR pill
        BorderSurface {
          visible: root.showHdrPill
          implicitWidth: hdrLabelText.implicitWidth + Style.space(10)
          implicitHeight: hdrLabelText.implicitHeight + Style.space(4)
          radius: Style.cornerRadius
          color: Util.alpha(root.accent, 0.12)
          borderSpec: Border.flat(Util.alpha(root.accent, 0.34), 1)

          PlainText {
            id: hdrLabelText
            anchors.centerIn: parent
            text: root.hdrLabel
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideNone
          }
        }

        // dGPU-wired output warning badge
        BorderSurface {
          visible: root.showDgpuBadge
          implicitWidth: dgpuRow.implicitWidth + Style.space(10)
          implicitHeight: dgpuRow.implicitHeight + Style.space(4)
          radius: Style.cornerRadius
          color: Util.alpha(root.warningColor, 0.14)
          borderSpec: Border.flat(Util.alpha(root.warningColor, 0.42), 1)

          Row {
            id: dgpuRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: Model.ICON_DGPU || "\u{F08AE}"
              color: root.warningColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideNone
            }

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: root.dgpuWiredLabel
              color: root.warningColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              elide: Text.ElideNone
            }
          }

          MouseArea {
            id: dgpuHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.ArrowCursor
          }

          PanelToolTip {
            visible: dgpuHover.containsMouse && root.dgpuWiredTooltip !== ""
            text: Model.sanitizePlainText(root.dgpuWiredTooltip, 160)
            fontFamily: root.fontFamily
          }
        }
      }
    }
  }

  // AC / Battery display-mode switch
  SegmentedRow {
    visible: root.showSwitch
    width: parent.width
    options: root.switchOptions
    value: root.activeSwitchHint
    busy: !!(root.pendingControls && root.pendingControls["display_switch"] === true)
    hasCursor: root.hasCursor
    moveGate: root.moveGate
    foreground: root.foreground
    background: root.background
    accent: root.accent
    fontFamily: root.fontFamily
    fontSize: Style.font.bodySmall
    onPicked: function(val) {
      if (!(root.pendingControls && root.pendingControls["display_switch"] === true)) {
        root.switchModeRequested(val)
      }
    }
    onChipHovered: root.rowHovered()
  }
}
