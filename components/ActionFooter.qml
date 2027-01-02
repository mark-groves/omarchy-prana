import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Compact keyboard-navigable utility and terminal launcher footer keeping deep
// diagnostics and Tier-2 root workflows cleanly out of QML forms.
Column {
  id: root

  property bool daemonConnected: false
  property bool supportsV3: true
  property var pendingControls: ({})
  property string lastBundlePath: ""
  property bool hasCursor: false
  property int cursorIndex: 0
  property var moveGate: null
  property color foreground: Commons.Color.popups.text
  property color background: Commons.Color.popups.background
  property color accent: Commons.Color.accent
  property color warningColor: Commons.Color.warning
  property color urgentColor: Commons.Color.urgent
  property string fontFamily: Style.font.family

  // Localized labels passed from Panel.qml
  property string cockpitLabel: "Cockpit"
  property string cockpitTooltip: "Open live prana watch cockpit in terminal"
  property string bundleLabel: "Bundle"
  property string bundleTooltip: "Capture redacted incident bundle"
  property string passportLabel: "Passport"
  property string passportTooltip: "Copy redacted Markdown hardware passport"
  property string fwLabel: "Firmware"
  property string fwTooltip: "Run prana fw check in terminal"
  property string securityLabel: "Security"
  property string securityTooltip: "Run prana security audit in terminal"
  property string historyLabel: "History"
  property string historyTooltip: "Run prana history in terminal"
  property string setupLabel: "Setup"
  property string setupTooltip: "Run prana setup in terminal"
  property string requiresV3Tooltip: "Requires Prana 0.3.0 or newer"
  property string bundleSavedTemplate: "Saved: %1"

  signal cockpitRequested()
  signal bundleRequested()
  signal passportRequested()
  signal quickToolRequested(string toolKey, string title)
  signal actionHovered(int index)
  signal activeItemChanged(Item item)

  readonly property int actionCount: 7

  onHasCursorChanged: {
    if (hasCursor) activeItemChanged(cursorIndex < 3 ? primaryRow : toolRow)
  }
  onCursorIndexChanged: {
    if (hasCursor) activeItemChanged(cursorIndex < 3 ? primaryRow : toolRow)
  }

  function _isPending(key) {
    return !!(pendingControls && pendingControls[key] === true)
  }

  function activateAt(idx) {
    switch (idx) {
    case 0:
      cockpitRequested()
      break
    case 1:
      if (!_isPending("bundle")) bundleRequested()
      break
    case 2:
      if (supportsV3 && !_isPending("passport")) passportRequested()
      break
    case 3:
      quickToolRequested("fw-check", fwLabel)
      break
    case 4:
      if (supportsV3) quickToolRequested("security", securityLabel)
      break
    case 5:
      if (supportsV3) quickToolRequested("history", historyLabel)
      break
    case 6:
      if (supportsV3) quickToolRequested("setup", setupLabel)
      break
    }
  }

  readonly property var primaryActions: [
    {
      actionIndex: 0,
      label: cockpitLabel,
      icon: Model.ICON_TERMINAL || "\u{F07B7}",
      enabled: true,
      locked: false,
      busy: false,
      tooltip: cockpitTooltip
    },
    {
      actionIndex: 1,
      label: bundleLabel,
      icon: Model.ICON_BUNDLE || "\u{F03D7}",
      enabled: !_isPending("bundle"),
      locked: false,
      busy: _isPending("bundle"),
      tooltip: bundleTooltip
    },
    {
      actionIndex: 2,
      label: passportLabel,
      icon: Model.ICON_COPY || "\u{F018F}",
      enabled: supportsV3 && !_isPending("passport"),
      locked: !supportsV3,
      busy: _isPending("passport"),
      tooltip: supportsV3 ? passportTooltip : requiresV3Tooltip
    }
  ]

  readonly property var quickToolActions: [
    {
      actionIndex: 3,
      label: fwLabel,
      icon: Model.ICON_CHIP || "\u{F061A}",
      enabled: true,
      locked: false,
      tooltip: fwTooltip
    },
    {
      actionIndex: 4,
      label: securityLabel,
      icon: Model.ICON_SHIELD || "\u{F0565}",
      enabled: supportsV3,
      locked: !supportsV3,
      tooltip: supportsV3 ? securityTooltip : requiresV3Tooltip
    },
    {
      actionIndex: 5,
      label: historyLabel,
      icon: Model.ICON_HISTORY || "\u{F02DA}",
      enabled: supportsV3,
      locked: !supportsV3,
      tooltip: supportsV3 ? historyTooltip : requiresV3Tooltip
    },
    {
      actionIndex: 6,
      label: setupLabel,
      icon: Model.ICON_WRENCH || "\u{F05B7}",
      enabled: supportsV3,
      locked: !supportsV3,
      tooltip: supportsV3 ? setupTooltip : requiresV3Tooltip
    }
  ]

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(6)

  // Row 1: Primary utilities (Cockpit / Bundle / Passport)
  Row {
    id: primaryRow
    width: parent.width
    spacing: Style.spacing.sm

    readonly property int itemCount: root.primaryActions.length
    readonly property int cellWidth: itemCount > 0
      ? Math.max(0, Math.floor((width - spacing * (itemCount - 1)) / itemCount))
      : 0

    Repeater {
      model: root.primaryActions

      delegate: Item {
        id: primaryWrap
        required property var modelData
        required property int index

        width: index === primaryRow.itemCount - 1
          ? Math.max(0, primaryRow.width - (primaryRow.cellWidth + primaryRow.spacing) * index)
          : primaryRow.cellWidth
        height: primaryBtn.implicitHeight
        implicitHeight: primaryBtn.implicitHeight

        Button {
          id: primaryBtn
          anchors.fill: parent
          text: primaryWrap.modelData.label
          iconText: primaryWrap.modelData.icon
          bordered: true
          hasCursor: root.hasCursor && root.cursorIndex === primaryWrap.modelData.actionIndex
          enabled: primaryWrap.modelData.enabled
          opacity: primaryWrap.modelData.locked ? 0.52 : (primaryWrap.modelData.busy ? 0.72 : 1.0)
          horizontalPadding: Style.spacing.sm
          verticalPadding: Style.space(5)
          foreground: root.foreground
          background: root.background
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          iconSize: Style.font.iconSmall
          tooltipText: Model.sanitizePlainText(primaryWrap.modelData.tooltip, 160)

          Behavior on opacity {
            NumberAnimation {
              duration: Style.duration(120)
              easing.type: Easing.OutCubic
            }
          }

          onClicked: root.activateAt(primaryWrap.modelData.actionIndex)
        }

        // Passive hover overlay so disabled/v0.2-locked buttons still explain why.
        MouseArea {
          id: primaryDisabledHover
          anchors.fill: parent
          visible: !primaryWrap.modelData.enabled
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
          cursorShape: Qt.ArrowCursor
        }

        HoverHandler {
          onPointChanged: {
            if (hovered && (!root.moveGate || root.moveGate.moved(primaryWrap, point.position))) {
              root.actionHovered(primaryWrap.modelData.actionIndex)
            }
          }
        }

        PanelToolTip {
          visible: primaryDisabledHover.visible
            && primaryDisabledHover.containsMouse
            && primaryWrap.modelData.tooltip !== ""
          text: Model.sanitizePlainText(primaryWrap.modelData.tooltip, 160)
          fontFamily: root.fontFamily
        }
      }
    }
  }

  // Row 2: Compact terminal quick-tools (Firmware / Security / History / Setup)
  Row {
    id: toolRow
    width: parent.width
    spacing: Style.spacing.sm

    readonly property int itemCount: root.quickToolActions.length
    readonly property int cellWidth: itemCount > 0
      ? Math.max(0, Math.floor((width - spacing * (itemCount - 1)) / itemCount))
      : 0

    Repeater {
      model: root.quickToolActions

      delegate: Item {
        id: toolWrap
        required property var modelData
        required property int index

        width: index === toolRow.itemCount - 1
          ? Math.max(0, toolRow.width - (toolRow.cellWidth + toolRow.spacing) * index)
          : toolRow.cellWidth
        height: toolBtn.implicitHeight
        implicitHeight: toolBtn.implicitHeight

        Button {
          id: toolBtn
          anchors.fill: parent
          text: toolWrap.modelData.label
          iconText: toolWrap.modelData.icon
          bordered: true
          hasCursor: root.hasCursor && root.cursorIndex === toolWrap.modelData.actionIndex
          enabled: toolWrap.modelData.enabled
          opacity: toolWrap.modelData.locked ? 0.52 : 1.0
          horizontalPadding: Style.spacing.xs
          verticalPadding: Style.space(4)
          foreground: root.foreground
          background: root.background
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          iconSize: Style.font.caption
          tooltipText: Model.sanitizePlainText(toolWrap.modelData.tooltip, 160)

          Behavior on opacity {
            NumberAnimation {
              duration: Style.duration(120)
              easing.type: Easing.OutCubic
            }
          }

          onClicked: root.activateAt(toolWrap.modelData.actionIndex)
        }

        MouseArea {
          id: toolDisabledHover
          anchors.fill: parent
          visible: !toolWrap.modelData.enabled
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
          cursorShape: Qt.ArrowCursor
        }

        HoverHandler {
          onPointChanged: {
            if (hovered && (!root.moveGate || root.moveGate.moved(toolWrap, point.position))) {
              root.actionHovered(toolWrap.modelData.actionIndex)
            }
          }
        }

        PanelToolTip {
          visible: toolDisabledHover.visible
            && toolDisabledHover.containsMouse
            && toolWrap.modelData.tooltip !== ""
          text: Model.sanitizePlainText(toolWrap.modelData.tooltip, 160)
          fontFamily: root.fontFamily
        }
      }
    }
  }

  // Optional saved incident-bundle path caption (single-line middle-elided)
  Item {
    visible: root.lastBundlePath !== ""
    width: parent.width
    implicitHeight: visible ? savedCaption.implicitHeight : 0

    PlainText {
      id: savedCaption
      anchors.left: parent.left
      anchors.right: parent.right
      text: root.bundleSavedTemplate.arg(root.lastBundlePath)
      color: Util.alpha(root.foreground, 0.65)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideMiddle
    }

    MouseArea {
      id: savedHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      cursorShape: Qt.ArrowCursor
    }

    PanelToolTip {
      visible: savedHover.containsMouse && root.lastBundlePath !== ""
      text: Model.sanitizePlainText(root.bundleSavedTemplate.arg(root.lastBundlePath), 160)
      fontFamily: root.fontFamily
    }
  }
}
