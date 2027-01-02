import QtQuick
import qs.Commons
import qs.Commons as Commons

// Always renders as PlainText so untrusted CLI/sysfs strings can never trigger
// Qt's AutoText rich-text parser or load external resources. Single-line labels
// elide automatically; multi-line labels that opt into wrapMode disable elide
// so wrapping behaves cleanly.
Text {
  textFormat: Text.PlainText
  color: Commons.Color.popups.text
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  horizontalAlignment: Qt.AlignLeading
  elide: wrapMode === Text.NoWrap ? Text.ElideRight : Text.ElideNone
}
