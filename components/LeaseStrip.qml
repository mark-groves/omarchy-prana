import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Active timed lease rows (Extend / Commit / Revert) plus optional daemon
// policy summary strip with one-click reload.
Column {
  id: strip

  property var leases: []
  property var policyStatus: null
  property double refMonotonicNs: 0
  property double refWallMs: 0
  property double nowWallMs: 0
  property var pendingControls: ({})
  property string extendTooltip: ""
  property string commitTooltip: ""
  property string revertTooltip: ""
  property string reloadPolicyTooltip: ""
  property string ownerManualLabel: "Manual"
  property string ownerPolicyLabel: "Policy"
  property string policySummaryText: ""
  property var formatKnobFn: null
  property var formatRemainingFn: null
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color warningColor: Commons.Color.warning
  property color urgentColor: Commons.Color.urgent
  property string fontFamily: Style.font.family

  signal extendRequested(int leaseId)
  signal commitRequested(int leaseId)
  signal revertRequested(int leaseId)
  signal reloadPolicyRequested()

  readonly property var leaseList: leases && typeof leases.length === "number" ? leases : []
  readonly property bool hasPolicy: !!(policyStatus && (policyStatus.loaded === true || policyStatus.ruleCount > 0))

  function remainingMsFor(lease) {
    if (!lease) return 0
    if (typeof Model.leaseRemainingMs === "function") {
      return Model.leaseRemainingMs(lease, strip.refMonotonicNs, strip.refWallMs, strip.nowWallMs)
    }
    var ms = Number(lease.remainingMs)
    return isFinite(ms) && ms > 0 ? ms : 0
  }

  function isLeasePending(leaseId) {
    if (!pendingControls) return false
    return pendingControls["lease:" + leaseId] === true || pendingControls["lease_" + leaseId] === true
  }

  function leaseTitle(lease) {
    if (!lease) return ""
    var knobRaw = lease.knob ? String(lease.knob) : ""
    var knobText = typeof formatKnobFn === "function"
      ? String(formatKnobFn(knobRaw))
      : (typeof Model.humanizeToken === "function" ? Model.humanizeToken(knobRaw) : knobRaw)
    var valRaw = lease.applied !== undefined && lease.applied !== null && String(lease.applied) !== ""
      ? String(lease.applied)
      : (lease.value !== undefined && lease.value !== null ? String(lease.value) : "")
    var valText = valRaw !== ""
      ? (typeof Model.humanizeToken === "function" ? Model.humanizeToken(valRaw) : valRaw)
      : ""
    return valText !== "" ? (knobText + " \u2192 " + valText) : knobText
  }

  function leaseOwnerText(lease) {
    var owner = lease && lease.owner ? String(lease.owner).toLowerCase() : ""
    var isPolicy = !!(lease && (lease.isPolicy === true || owner === "policy" || owner.indexOf("policy") === 0))
    return isPolicy ? ownerPolicyLabel : ownerManualLabel
  }

  function remainingLabel(ms) {
    if (typeof formatRemainingFn === "function") return String(formatRemainingFn(ms))
    var totalSec = Math.max(0, Math.round(ms / 1000))
    if (totalSec < 60) return Commons.I18n.formatNumber(totalSec) + "s"
    var mins = Math.floor(totalSec / 60)
    return Commons.I18n.formatNumber(mins) + "m"
  }

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(6)

  Repeater {
    model: strip.leaseList

    delegate: BorderSurface {
      id: leaseCard
      required property var modelData
      readonly property int leaseId: modelData && modelData.id !== undefined ? Number(modelData.id) : 0
      readonly property double remMs: strip.remainingMsFor(modelData)
      readonly property bool pending: strip.isLeasePending(leaseId)
      readonly property bool expiringSoon: remMs > 0 && remMs < 60000

      width: strip.width
      implicitHeight: Math.max(leaseInfo.implicitHeight, leaseActions.implicitHeight) + Style.space(12)
      radius: Style.cornerRadius
      color: Style.normalFillFor(strip.foreground, strip.accent)
      borderSpec: Border.controlSpec("normal", strip.foreground, strip.accent)
      opacity: pending ? 0.68 : 1.0

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(120)
          easing.type: Easing.OutCubic
        }
      }

      PlainText {
        id: timerIcon
        anchors.left: parent.left
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: Model.ICON_TIMER || "\u{F051F}"
        color: leaseCard.expiringSoon ? strip.warningColor : strip.accent
        font.family: strip.fontFamily
        font.pixelSize: Style.font.iconSmall
        elide: Text.ElideNone
      }

      Column {
        id: leaseInfo
        anchors.left: timerIcon.right
        anchors.leftMargin: Style.space(8)
        anchors.right: leaseActions.left
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        PlainText {
          width: parent.width
          text: strip.leaseTitle(leaseCard.modelData)
          color: strip.foreground
          font.family: strip.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Row {
          anchors.left: parent.left
          spacing: Style.space(6)

          BorderSurface {
            implicitWidth: ownerText.implicitWidth + Style.space(8)
            implicitHeight: ownerText.implicitHeight + Style.space(2)
            radius: Style.cornerRadius
            color: Util.alpha(strip.foreground, 0.1)
            borderSpec: Border.none()

            PlainText {
              id: ownerText
              anchors.centerIn: parent
              text: strip.leaseOwnerText(leaseCard.modelData)
              color: Util.alpha(strip.foreground, 0.78)
              font.family: strip.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideNone
            }
          }

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: strip.remainingLabel(leaseCard.remMs)
            color: leaseCard.expiringSoon ? strip.warningColor : Util.alpha(strip.foreground, 0.72)
            font.family: strip.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: leaseCard.expiringSoon
            elide: Text.ElideNone
          }
        }
      }

      Row {
        id: leaseActions
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        PanelActionButton {
          iconText: Model.ICON_EXTEND || "\u{F0415}"
          foreground: strip.foreground
          fontFamily: strip.fontFamily
          fontSize: Style.font.iconSmall
          enabled: !leaseCard.pending
          tooltipText: Model.sanitizePlainText(strip.extendTooltip, 160)
          onClicked: strip.extendRequested(leaseCard.leaseId)
        }

        PanelActionButton {
          iconText: Model.ICON_COMMIT || "\u{F012C}"
          foreground: strip.foreground
          fontFamily: strip.fontFamily
          fontSize: Style.font.iconSmall
          enabled: !leaseCard.pending
          tooltipText: Model.sanitizePlainText(strip.commitTooltip, 160)
          onClicked: strip.commitRequested(leaseCard.leaseId)
        }

        PanelActionButton {
          iconText: Model.ICON_REVERT || "\u{F054C}"
          foreground: strip.foreground
          hoverColor: strip.urgentColor
          fontFamily: strip.fontFamily
          fontSize: Style.font.iconSmall
          enabled: !leaseCard.pending
          tooltipText: Model.sanitizePlainText(strip.revertTooltip, 160)
          onClicked: strip.revertRequested(leaseCard.leaseId)
        }
      }
    }
  }

  // Policy summary strip
  BorderSurface {
    visible: strip.hasPolicy
    width: parent.width
    implicitHeight: Math.max(policyRow.implicitHeight, reloadBtn.implicitHeight) + Style.space(8)
    radius: Style.cornerRadius
    color: Util.alpha(strip.foreground, 0.04)
    borderSpec: Border.controlSpec("normal", strip.foreground, strip.accent)

    Row {
      id: policyRow
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.right: reloadBtn.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: Model.ICON_POLICY || "\u{F0498}"
        color: Util.alpha(strip.foreground, 0.72)
        font.family: strip.fontFamily
        font.pixelSize: Style.font.iconSmall
        elide: Text.ElideNone
      }

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, parent.width - Style.space(20))
        text: strip.policySummaryText
        color: Util.alpha(strip.foreground, 0.78)
        font.family: strip.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    PanelActionButton {
      id: reloadBtn
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      iconText: Model.ICON_REFRESH
      foreground: strip.foreground
      fontFamily: strip.fontFamily
      fontSize: Style.font.iconSmall
      enabled: !(strip.pendingControls && strip.pendingControls["policy_reload"] === true)
      tooltipText: Model.sanitizePlainText(strip.reloadPolicyTooltip, 160)
      onClicked: strip.reloadPolicyRequested()
    }
  }
}
