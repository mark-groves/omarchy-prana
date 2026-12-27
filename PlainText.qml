import QtQuick
import qs.Commons
import qs.Commons as Commons

// Always renders as PlainText so untrusted CLI/sysfs strings can never trigger
// Qt's AutoText rich-text parser or load external resources.
Text {
  textFormat: Text.PlainText
  color: Commons.Color.popups.text
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  elide: Text.ElideRight
}
