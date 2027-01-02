import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../Model.js" as Model

// Equal-width segmented picker built on Omarchy's Button. Properly dims locked
// or read-only options (including selected ones) and surfaces a sanitized lock
// tooltip on hover without looking clickable.
Row {
  id: seg

  property var options: []
  property string value: ""
  property bool interactive: true
  property bool busy: false
  property bool locked: false
  property string lockedTooltip: ""
  property bool hasCursor: false
  property int cursorIndex: -1
  property var moveGate: null
  property color foreground: Commons.Color.popups.text
  property color background: Commons.Color.popups.background
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.bodySmall
  property real padY: Style.space(5)

  readonly property int optionCount: options && typeof options.length === "number" ? options.length : 0
  readonly property int selectedIndex: {
    if (!options || typeof options.length !== "number") return -1
    for (var i = 0; i < options.length; i++) {
      if (options[i] && String(options[i].value) === value) return i
    }
    return -1
  }
  readonly property int chipWidth: optionCount > 0
    ? Math.max(0, Math.floor((width - spacing * (optionCount - 1)) / optionCount))
    : 0

  signal picked(string value)
  signal chipHovered(int index)

  spacing: Style.spacing.sm

  Repeater {
    model: seg.optionCount > 0 ? seg.options : []

    delegate: Item {
      id: chipWrap
      required property var modelData
      required property int index

      readonly property bool optionDisabled: !!(modelData && modelData.disabled)
      readonly property bool isDisabled: seg.locked || !seg.interactive || optionDisabled
      readonly property bool isSelected: !!(modelData && String(modelData.value) === seg.value)
      readonly property string optionTip: modelData && modelData.tooltip ? String(modelData.tooltip) : ""
      readonly property string effectiveTooltip: isDisabled
        ? (optionTip !== "" ? optionTip : seg.lockedTooltip)
        : optionTip

      // The last chip absorbs rounding remainder so the row ends flush.
      width: index === seg.optionCount - 1
        ? Math.max(0, seg.width - (seg.chipWidth + seg.spacing) * index)
        : seg.chipWidth
      height: chipBtn.implicitHeight
      implicitHeight: chipBtn.implicitHeight

      Button {
        id: chipBtn
        anchors.fill: parent
        text: modelData && modelData.label ? String(modelData.label) : ""
        iconText: modelData && modelData.icon ? String(modelData.icon) : ""
        selected: chipWrap.isSelected
        hasCursor: seg.hasCursor && chipWrap.index === (seg.cursorIndex >= 0 ? seg.cursorIndex : (seg.selectedIndex >= 0 ? seg.selectedIndex : 0))
        bordered: true
        enabled: !chipWrap.isDisabled && !seg.busy
        opacity: chipWrap.isDisabled ? 0.52 : (seg.busy ? 0.78 : 1.0)
        horizontalPadding: Style.spacing.sm
        verticalPadding: seg.padY
        foreground: seg.foreground
        background: seg.background
        accent: seg.accent
        fontFamily: seg.fontFamily
        fontSize: seg.fontSize
        iconSize: Math.max(Style.font.iconSmall, seg.fontSize + 1)
        tooltipText: Model.sanitizePlainText(chipWrap.effectiveTooltip, 160)

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(120)
            easing.type: Easing.OutCubic
          }
        }

        onClicked: {
          if (!chipWrap.isDisabled && !seg.busy && modelData) {
            seg.picked(String(modelData.value))
          }
        }
      }

      // Disabled Button disables its internal MouseArea; overlay a passive
      // hover target so locked/read-only chips still explain why they cannot
      // be clicked while keeping an arrow cursor.
      MouseArea {
        id: lockHover
        anchors.fill: parent
        visible: chipWrap.isDisabled
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.ArrowCursor
      }

      HoverHandler {
        onPointChanged: {
          if (hovered && (!seg.moveGate || seg.moveGate.moved(chipWrap, point.position))) {
            seg.chipHovered(chipWrap.index)
          }
        }
      }

      PanelToolTip {
        visible: lockHover.visible && lockHover.containsMouse && chipWrap.effectiveTooltip !== ""
        text: Model.sanitizePlainText(chipWrap.effectiveTooltip, 160)
        fontFamily: seg.fontFamily
      }
    }
  }
}
