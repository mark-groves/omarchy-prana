import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Aligned toggle-switch control row built on Omarchy's CursorSurface and
// ToggleSwitch. Shows a subtle lock icon and sanitized tooltip when read-only.
CursorSurface {
  id: row

  property string rowKey: ""
  property string iconText: ""
  property string label: ""
  property bool checked: false
  property bool writable: true
  property bool busy: false
  property string lockedTooltip: ""
  property string hint: ""
  property string fontFamily: Style.font.family
  property var moveGate: null

  readonly property string activeTooltip: !writable ? lockedTooltip : hint

  signal toggled()
  signal rowHovered(string rowKey)

  width: parent ? parent.width : Style.space(260)
  implicitHeight: Style.space(32)
  foreground: Commons.Color.popups.text
  accent: Commons.Color.accent

  PlainText {
    id: iconGlyph
    visible: row.iconText !== ""
    anchors.left: parent.left
    anchors.leftMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    text: row.iconText
    color: row.writable ? row.foreground : Util.alpha(row.foreground, 0.55)
    font.family: row.fontFamily
    font.pixelSize: Style.font.iconSmall
    elide: Text.ElideNone
  }

  PlainText {
    anchors.left: iconGlyph.visible ? iconGlyph.right : parent.left
    anchors.leftMargin: Style.space(8)
    anchors.right: trailingGroup.left
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    text: row.label
    color: row.writable ? row.foreground : Util.alpha(row.foreground, 0.65)
    font.family: row.fontFamily
    font.pixelSize: Style.font.body
  }

  Row {
    id: trailingGroup
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(6)

    PlainText {
      visible: !row.writable
      anchors.verticalCenter: parent.verticalCenter
      text: Model.ICON_LOCK || "\u{F033E}"
      color: Util.alpha(row.foreground, 0.48)
      font.family: row.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideNone
    }

    ToggleSwitch {
      id: toggle
      anchors.verticalCenter: parent.verticalCenter
      interactive: false
      trackHeight: Style.space(18)
      checked: row.checked
      busy: row.busy
      foreground: row.foreground
      accent: row.accent
      opacity: row.writable ? (row.busy ? 0.72 : 1.0) : 0.45

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }
    }
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: row.writable && !row.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
    onPositionChanged: function(mouse) {
      if (!row.moveGate || row.moveGate.moved(rowMouse, mouse)) {
        row.rowHovered(row.rowKey)
      }
    }
    onClicked: {
      if (row.writable && !row.busy) row.toggled()
    }
  }

  PanelToolTip {
    visible: rowMouse.containsMouse && row.activeTooltip !== ""
    text: Model.sanitizePlainText(row.activeTooltip, 160)
    fontFamily: row.fontFamily
  }
}
