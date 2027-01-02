import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../Model.js" as Model

// Compact horizontal pill meter with optional threshold markers and sanitized
// hover tooltip. Mirrors cleanly under LayoutMirroring.enabled.
Item {
  id: meter

  property real fraction: 0
  property color fillColor: Commons.Color.popups.text
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property real thickness: Style.space(5)
  property var markers: []
  property string tooltipText: ""
  property string fontFamily: Style.font.family
  property bool animate: true

  readonly property real clampedFraction: {
    var n = Number(fraction)
    if (!isFinite(n)) return 0
    return Math.max(0, Math.min(1, n))
  }

  implicitWidth: Style.space(120)
  implicitHeight: Math.max(Style.space(10), thickness + Style.space(4))

  Rectangle {
    id: track
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    height: meter.thickness
    radius: height / 2
    color: Util.alpha(meter.foreground, 0.14)
  }

  Rectangle {
    id: fill
    anchors.left: track.left
    anchors.verticalCenter: track.verticalCenter
    height: track.height
    radius: height / 2
    color: meter.fillColor
    width: meter.clampedFraction > 0
      ? Math.min(track.width, Math.max(track.height, Math.round(track.width * meter.clampedFraction)))
      : 0

    Behavior on width {
      enabled: meter.animate
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.OutCubic
      }
    }

    Behavior on color {
      enabled: meter.animate
      ColorAnimation {
        duration: Style.duration(180)
      }
    }
  }

  Repeater {
    model: meter.markers && typeof meter.markers.length === "number" ? meter.markers : []

    delegate: Rectangle {
      required property var modelData
      readonly property real pos: {
        var p = modelData && modelData.position !== undefined ? Number(modelData.position) : -1
        return isFinite(p) ? p : -1
      }
      readonly property real along: Math.round(track.width * Math.max(0, Math.min(1, pos)) - width / 2)

      visible: pos > 0 && pos < 1
      width: Math.max(2, Style.space(2))
      height: track.height + Style.space(4)
      radius: 1
      anchors.verticalCenter: track.verticalCenter
      x: LayoutMirroring.enabled
        ? Math.max(0, Math.min(track.width - width, track.width - width - along))
        : Math.max(0, Math.min(track.width - width, along))
      color: (modelData && modelData.color) ? modelData.color : Util.alpha(meter.foreground, 0.72)
    }
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
  }

  PanelToolTip {
    visible: hoverArea.containsMouse && meter.tooltipText !== ""
    text: Model.sanitizePlainText(meter.tooltipText, 160)
    fontFamily: meter.fontFamily
  }
}
