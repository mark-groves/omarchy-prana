import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Expandable diagnostics section unifying `prana explain` causal chains
// (confidence pill, evidence bullets, tiered remediations) with raw doctor
// findings. Enforces Tier-1/Tier-2 safety: ONLY `autonomous_safe` items with
// `canApplySafe === true` render a clickable Safe Fix action.
Column {
  id: root

  property var findings: []
  property var explainData: null
  property bool explainLoading: false
  property bool explainSupported: true
  property bool fixSupported: true
  property var pendingControls: ({})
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
  property string confidenceTemplate: "%1%"
  property string safeFixLabel: "Safe Fix"
  property string fixPendingLabel: "Applying\u2026"
  property string humanGatedBadge: "Requires root"
  property string observeBadge: "Inspect"
  property string rebootRequiredBadge: "Reboot"
  property string evidenceHeader: "Evidence"
  property string hintLabel: "Hint"
  property string loadingExplainText: "Analyzing causal chains\u2026"
  property string observabilityGapLabel: "Observability note"
  property string expandTooltip: "Show details"
  property string collapseTooltip: "Hide details"
  property string humanGatedTooltip: "Manual root command required \u2014 not executed from panel"
  property string safeFixShortcutHint: ""

  signal expandToggled(string itemKey, bool expanded)
  signal safeFixRequested(string remediationId)
  signal rowHovered(int index)
  signal activeItemChanged(Item item)

  property var expandedKeys: ({})
  property bool defaultExpandAll: false

  onHasCursorChanged: {
    if (hasCursor && itemCount === 0) activeItemChanged(root)
  }

  function _isList(value) {
    return !!(value && typeof value.length === "number" && typeof value !== "string")
  }

  function _itemCanExpand(item) {
    if (!item) return false
    if (root.explainSupported && root.explainData === null) return true
    if (item.summary && String(item.summary) !== "") return true
    if (item.detail && String(item.detail) !== "") return true
    if (item.hint && String(item.hint) !== "") return true
    if (_isList(item.evidence) && item.evidence.length > 0) return true
    if (_isList(item.remediations) && item.remediations.length > 0) return true
    return false
  }

  function isExpanded(key) {
    if (!key) return false
    if (expandedKeys && Object.prototype.hasOwnProperty.call(expandedKeys, key)) {
      return expandedKeys[key] === true
    }
    return defaultExpandAll
  }

  function toggleItem(key) {
    if (!key) return
    var next = {}
    if (expandedKeys) {
      for (var k in expandedKeys) {
        if (Object.prototype.hasOwnProperty.call(expandedKeys, k)) {
          next[k] = expandedKeys[k] === true
        }
      }
    }
    var nowExpanded = !isExpanded(key)
    next[key] = nowExpanded
    expandedKeys = next
    expandToggled(key, nowExpanded)
  }

  function toggleItemAt(idx) {
    if (idx < 0 || idx >= displayItems.length) return
    var item = displayItems[idx]
    if (item && item.key && _itemCanExpand(item)) toggleItem(String(item.key))
  }

  function firstSafeFixIdAt(idx) {
    if (idx < 0 || idx >= displayItems.length) return ""
    var item = displayItems[idx]
    if (!item || !item.key || !isExpanded(String(item.key)) || !root.fixSupported) return ""
    if (!_isList(item.remediations)) return ""
    for (var i = 0; i < item.remediations.length; i++) {
      var rem = item.remediations[i]
      if (!rem) continue
      var tier = rem.tier ? String(rem.tier) : ""
      var remId = rem.id ? String(rem.id) : ""
      if (tier === "autonomous_safe" && rem.canApplySafe === true && remId !== "" && !_isFixPending(remId)) {
        return remId
      }
    }
    return ""
  }

  function _evidenceLine(entry) {
    if (entry === undefined || entry === null) return ""
    if (typeof entry === "string") return entry
    if (entry.text) return String(entry.text)
    if (entry.summary) return String(entry.summary)
    if (entry.detail) return String(entry.detail)
    if (entry.label) return String(entry.label)
    return String(entry)
  }

  function _isFixPending(remId) {
    if (!remId || !pendingControls) return false
    return pendingControls["fix:" + remId] === true
  }

  readonly property var displayItems: {
    var out = []
    var findingsById = {}
    var matchedIds = {}
    var hasFindings = _isList(findings)

    if (hasFindings) {
      for (var fi = 0; fi < findings.length; fi++) {
        var fEntry = findings[fi]
        if (fEntry && fEntry.id) {
          findingsById[String(fEntry.id)] = fEntry
        }
      }
    }

    if (explainData && _isList(explainData.chains)) {
      for (var ci = 0; ci < explainData.chains.length; ci++) {
        var chain = explainData.chains[ci]
        if (!chain) continue
        var cid = chain.id ? String(chain.id) : ""
        var matched = cid !== "" ? (findingsById[cid] || null) : null
        if (matched) matchedIds[cid] = true

        var chainSummary = chain.summary ? String(chain.summary) : ""
        var matchedDetail = matched && matched.detail ? String(matched.detail) : ""
        var chainDetail = chain.detail ? String(chain.detail) : ""
        var mergedDetail = chainDetail !== "" ? chainDetail : matchedDetail
        var mergedHint = (chain.hint ? String(chain.hint) : "")
          || (matched && matched.hint ? String(matched.hint) : "")
        var mergedCategory = (chain.category ? String(chain.category) : "")
          || (matched && matched.category ? String(matched.category) : "")

        var rawConf = chain.confidencePct !== undefined && chain.confidencePct !== null
          ? Number(chain.confidencePct)
          : 0
        var confPct = isFinite(rawConf) && rawConf > 0 ? Math.round(rawConf) : 0

        var sev = chain.severity === "fail"
          ? "fail"
          : (chain.severity === "warn"
              ? "warn"
              : (matched && matched.severity === "fail" ? "fail" : "warn"))

        out.push({
          key: cid !== "" ? ("id:" + cid) : ("chain:" + ci),
          kind: "chain",
          id: cid,
          severity: sev,
          title: chain.title ? String(chain.title) : (matched && matched.title ? String(matched.title) : (cid !== "" ? cid : String(ci))),
          confidencePct: confPct,
          summary: chainSummary,
          detail: mergedDetail,
          hint: mergedHint,
          category: mergedCategory,
          evidence: _isList(chain.evidence) ? chain.evidence : [],
          remediations: _isList(chain.remediations) ? chain.remediations : []
        })
      }
    }

    if (hasFindings) {
      for (var idx = 0; idx < findings.length; idx++) {
        var f = findings[idx]
        if (!f) continue
        var fid = f.id ? String(f.id) : ""
        if (fid !== "" && matchedIds[fid] === true) continue
        out.push({
          key: fid !== "" ? ("id:" + fid) : ("finding:" + idx),
          kind: "finding",
          id: fid,
          severity: f.severity === "fail" ? "fail" : "warn",
          title: f.title ? String(f.title) : fid,
          confidencePct: 0,
          summary: "",
          detail: f.detail ? String(f.detail) : "",
          hint: f.hint ? String(f.hint) : "",
          category: f.category ? String(f.category) : "",
          evidence: [],
          remediations: []
        })
      }
    }

    return out
  }

  readonly property int itemCount: displayItems.length

  readonly property var observabilityGaps: {
    if (!explainData || !_isList(explainData.observabilityGaps)) return []
    var gaps = []
    for (var i = 0; i < explainData.observabilityGaps.length; i++) {
      var line = _evidenceLine(explainData.observabilityGaps[i])
      if (line !== "") gaps.push(line)
    }
    return gaps
  }

  readonly property bool hasAnyContent: itemCount > 0 || explainLoading || observabilityGaps.length > 0

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(6)

  Repeater {
    model: root.displayItems

    delegate: BorderSurface {
      id: card
      required property var modelData
      required property int index

      readonly property string itemKey: modelData && modelData.key ? String(modelData.key) : ("item:" + index)
      readonly property bool expanded: root.isExpanded(itemKey)
      readonly property bool cursorHere: root.hasCursor && root.cursorIndex === index
      readonly property bool isFail: !!(modelData && modelData.severity === "fail")
      readonly property color sevColor: isFail ? root.urgentColor : root.warningColor
      readonly property int confPct: modelData && Number(modelData.confidencePct || 0) > 0
        ? Math.round(Number(modelData.confidencePct))
        : 0
      readonly property string itemCategory: modelData && modelData.category ? String(modelData.category) : ""
      readonly property string itemSummary: modelData && modelData.summary ? String(modelData.summary) : ""
      readonly property string itemDetail: modelData && modelData.detail ? String(modelData.detail) : ""
      readonly property bool showDetail: itemDetail !== ""
        && (itemSummary === "" || (itemDetail !== itemSummary && itemSummary.length < itemDetail.length))
      readonly property string itemHint: modelData && modelData.hint ? String(modelData.hint) : ""
      readonly property var itemEvidence: modelData && root._isList(modelData.evidence) ? modelData.evidence : []
      readonly property var itemRemediations: modelData && root._isList(modelData.remediations) ? modelData.remediations : []
      readonly property bool hasBodyContent: itemSummary !== ""
        || showDetail
        || itemHint !== ""
        || itemEvidence.length > 0
        || itemRemediations.length > 0
      readonly property bool canExpand: card.hasBodyContent || (root.explainSupported && root.explainData === null)
      onCursorHereChanged: if (cursorHere) root.activeItemChanged(card)

      width: root.width
      implicitHeight: cardCol.implicitHeight
      radius: Style.cornerRadius
      color: cursorHere
        ? Style.hoverFillFor(root.foreground, root.accent)
        : (expanded && hasBodyContent
            ? Util.alpha(sevColor, 0.08)
            : Style.normalFillFor(root.foreground, root.accent))
      borderSpec: cursorHere
        ? Border.controlSpec("hover-cursor", root.foreground, root.accent)
        : (expanded && hasBodyContent
            ? Border.flat(Util.alpha(sevColor, 0.42), 1)
            : Border.controlSpec("normal", root.foreground, root.accent))

      Behavior on color {
        ColorAnimation { duration: Style.duration(120) }
      }

      Column {
        id: cardCol
        width: parent.width
        spacing: 0

        // Clickable diagnostic header row
        Item {
          id: headerArea
          width: parent.width
          implicitHeight: headerRow.implicitHeight + Style.space(12)

          RowLayout {
            id: headerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(6)

            PlainText {
              text: card.isFail
                ? (Model.ICON_FAIL || "\u{F0028}")
                : (Model.ICON_WARN || "\u{F0026}")
              color: card.sevColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.iconSmall
              elide: Text.ElideNone
            }

            PlainText {
              Layout.fillWidth: true
              text: card.modelData && card.modelData.title ? String(card.modelData.title) : ""
              color: card.isFail ? root.urgentColor : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: card.expanded
              wrapMode: Text.WordWrap
            }

            // Category pill (only when no confidence % pill is displayed)
            BorderSurface {
              visible: card.itemCategory !== "" && card.confPct <= 0
              implicitWidth: Math.min(Math.round(root.width * 0.34), catLabel.implicitWidth + Style.space(8))
              implicitHeight: catLabel.implicitHeight + Style.space(3)
              radius: Style.cornerRadius
              color: Util.alpha(root.foreground, 0.08)
              borderSpec: Border.none()

              PlainText {
                id: catLabel
                anchors.centerIn: parent
                width: Math.min(implicitWidth, Math.max(0, Math.round(root.width * 0.34) - Style.space(8)))
                text: typeof Model.humanizeToken === "function"
                  ? Model.humanizeToken(card.itemCategory)
                  : card.itemCategory
                color: Util.alpha(root.foreground, 0.72)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            // Confidence % pill (causal chains)
            BorderSurface {
              visible: card.confPct > 0
              implicitWidth: confLabel.implicitWidth + Style.space(8)
              implicitHeight: confLabel.implicitHeight + Style.space(3)
              radius: Style.cornerRadius
              color: Util.alpha(card.sevColor, 0.14)
              borderSpec: Border.flat(Util.alpha(card.sevColor, 0.36), 1)

              PlainText {
                id: confLabel
                anchors.centerIn: parent
                text: root.confidenceTemplate.arg(Commons.I18n.formatNumber(card.confPct))
                color: card.sevColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideNone
              }
            }

            // RTL-aware expand/collapse chevron
            PlainText {
              visible: card.canExpand
              text: card.expanded
                ? (Model.ICON_CHEVRON_DOWN || "\u{F0140}")
                : (Commons.I18n.rightToLeft
                    ? (Model.ICON_CHEVRON_LEFT || "\u{F0141}")
                    : (Model.ICON_CHEVRON_RIGHT || "\u{F0142}"))
              color: Util.alpha(root.foreground, 0.65)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideNone
            }
          }

          MouseArea {
            id: headerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: card.canExpand ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: function(mouse) {
              if (!root.moveGate || root.moveGate.moved(headerMouse, mouse)) {
                root.rowHovered(card.index)
              }
            }
            onClicked: {
              if (card.canExpand) root.toggleItem(card.itemKey)
            }
          }

          PanelToolTip {
            visible: card.canExpand && headerMouse.containsMouse && (card.expanded ? root.collapseTooltip : root.expandTooltip) !== ""
            text: Model.sanitizePlainText(card.expanded ? root.collapseTooltip : root.expandTooltip, 160)
            fontFamily: root.fontFamily
          }
        }

        // Hairline separator between header and expanded body
        Rectangle {
          visible: card.expanded && card.hasBodyContent
          width: parent.width
          height: 1
          color: Util.alpha(root.foreground, 0.10)
        }

        // Expanded details body
        Item {
          visible: card.expanded && card.hasBodyContent
          width: parent.width
          implicitHeight: visible ? (bodyCol.implicitHeight + Style.space(14)) : 0

          Column {
            id: bodyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            anchors.topMargin: Style.space(6)
            spacing: Style.space(6)

            // Causal chain summary
            PlainText {
              visible: card.itemSummary !== ""
              width: parent.width
              text: card.itemSummary
              color: Util.alpha(root.foreground, 0.84)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            // Finding detail (shown when no summary or when finding detail adds longer context)
            PlainText {
              visible: card.showDetail
              width: parent.width
              text: card.itemDetail
              color: Util.alpha(root.foreground, 0.78)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            // Actionable hint
            PlainText {
              visible: card.itemHint !== ""
              width: parent.width
              text: root.hintLabel !== "" ? (root.hintLabel + ": " + card.itemHint) : card.itemHint
              color: Util.alpha(root.foreground, 0.72)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            // Evidence bullets
            Column {
              visible: card.itemEvidence.length > 0
              width: parent.width
              spacing: Style.space(3)

              PlainText {
                width: parent.width
                text: root.evidenceHeader
                color: Util.alpha(root.foreground, 0.58)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Repeater {
                model: card.itemEvidence

                delegate: PlainText {
                  id: evItem
                  required property var modelData
                  readonly property string evLine: root._evidenceLine(evItem.modelData)
                  visible: evLine !== ""
                  width: bodyCol.width
                  text: "\u2022 " + evLine
                  color: Util.alpha(root.foreground, 0.78)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.WordWrap
                }
              }
            }

            // Tiered remediations
            Column {
              visible: card.itemRemediations.length > 0
              width: parent.width
              spacing: Style.space(5)

              Repeater {
                model: card.itemRemediations

                delegate: Item {
                  id: remItem
                  required property var modelData

                  readonly property string remTier: modelData && modelData.tier ? String(modelData.tier) : ""
                  readonly property string remId: modelData && modelData.id ? String(modelData.id) : ""
                  readonly property string remTitle: modelData && modelData.title ? String(modelData.title) : ""
                  readonly property string remPolkit: modelData && modelData.polkitReason ? String(modelData.polkitReason) : ""
                  readonly property string remArgv: modelData && modelData.argvPreview ? String(modelData.argvPreview) : ""
                  readonly property bool remReboot: !!(modelData && (modelData.rebootRequired === true || modelData.requiresReboot === true))
                  readonly property bool isSafeFix: remTier === "autonomous_safe"
                    && !!(modelData && modelData.canApplySafe === true)
                    && remId !== ""
                    && root.fixSupported
                  readonly property bool isHumanGated: remTier === "human_gated"
                  readonly property bool isObserve: !isSafeFix && !isHumanGated
                  readonly property bool fixPending: isSafeFix && root._isFixPending(remId)

                  width: bodyCol.width
                  implicitHeight: isSafeFix
                    ? safeFixCol.implicitHeight
                    : (isHumanGated ? gatedCard.implicitHeight : observeCol.implicitHeight)

                  // Tier 1: autonomous_safe (ONLY tier allowed to render a clickable fix button)
                  Column {
                    id: safeFixCol
                    visible: remItem.isSafeFix
                    width: parent.width
                    spacing: Style.space(4)

                    PlainText {
                      visible: remItem.remTitle !== ""
                      width: parent.width
                      text: remItem.remTitle
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                    }

                    Button {
                      width: parent.width
                      text: remItem.fixPending ? root.fixPendingLabel : root.safeFixLabel
                      iconText: Model.ICON_WRENCH || "\u{F05B7}"
                      bordered: true
                      enabled: !remItem.fixPending
                      opacity: remItem.fixPending ? 0.72 : 1.0
                      foreground: root.foreground
                      background: root.background
                      accent: root.accent
                      fontFamily: root.fontFamily
                      fontSize: Style.font.caption
                      iconSize: Style.font.iconSmall
                      horizontalPadding: Style.spacing.sm
                      verticalPadding: Style.space(4)
                      tooltipText: Model.sanitizePlainText(
                        (remItem.remTitle !== "" ? remItem.remTitle : root.safeFixLabel)
                          + (root.safeFixShortcutHint !== "" ? (" (" + root.safeFixShortcutHint + ")") : ""),
                        160
                      )

                      Behavior on opacity {
                        NumberAnimation {
                          duration: Style.duration(120)
                          easing.type: Easing.OutCubic
                        }
                      }

                      onClicked: {
                        if (remItem.isSafeFix && !remItem.fixPending) {
                          root.safeFixRequested(remItem.remId)
                        }
                      }
                    }
                  }

                  // Tier 2: human_gated (strictly non-clickable informational badge + preview)
                  BorderSurface {
                    id: gatedCard
                    visible: remItem.isHumanGated
                    width: parent.width
                    implicitHeight: gatedCol.implicitHeight + Style.space(12)
                    radius: Style.cornerRadius
                    color: Util.alpha(root.foreground, 0.05)
                    borderSpec: Border.flat(Util.alpha(root.foreground, 0.16), 1)

                    Column {
                      id: gatedCol
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      anchors.leftMargin: Style.space(7)
                      anchors.rightMargin: Style.space(7)
                      anchors.topMargin: Style.space(6)
                      spacing: Style.space(4)

                      Flow {
                        width: parent.width
                        spacing: Style.space(5)

                        BorderSurface {
                          implicitWidth: gatedBadgeRow.implicitWidth + Style.space(8)
                          implicitHeight: gatedBadgeRow.implicitHeight + Style.space(3)
                          radius: Style.cornerRadius
                          color: Util.alpha(root.foreground, 0.10)
                          borderSpec: Border.none()

                          Row {
                            id: gatedBadgeRow
                            anchors.centerIn: parent
                            spacing: Style.space(4)

                            PlainText {
                              anchors.verticalCenter: parent.verticalCenter
                              text: Model.ICON_LOCK || "\u{F033E}"
                              color: Util.alpha(root.foreground, 0.72)
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.caption
                              elide: Text.ElideNone
                            }

                            PlainText {
                              anchors.verticalCenter: parent.verticalCenter
                              text: root.humanGatedBadge
                              color: Util.alpha(root.foreground, 0.78)
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.caption
                              font.bold: true
                              elide: Text.ElideNone
                            }
                          }
                        }

                        BorderSurface {
                          visible: remItem.remReboot
                          implicitWidth: rebootLabel.implicitWidth + Style.space(8)
                          implicitHeight: rebootLabel.implicitHeight + Style.space(3)
                          radius: Style.cornerRadius
                          color: Util.alpha(root.warningColor, 0.14)
                          borderSpec: Border.flat(Util.alpha(root.warningColor, 0.36), 1)

                          PlainText {
                            id: rebootLabel
                            anchors.centerIn: parent
                            text: root.rebootRequiredBadge
                            color: root.warningColor
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: true
                            elide: Text.ElideNone
                          }
                        }
                      }

                      PlainText {
                        visible: remItem.remTitle !== ""
                        width: parent.width
                        text: remItem.remTitle
                        color: Util.alpha(root.foreground, 0.84)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.WordWrap
                      }

                      PlainText {
                        visible: remItem.remPolkit !== ""
                        width: parent.width
                        text: remItem.remPolkit
                        color: Util.alpha(root.foreground, 0.65)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.WordWrap
                      }

                      PlainText {
                        visible: remItem.remArgv !== ""
                        width: parent.width
                        text: remItem.remArgv
                        color: Util.alpha(root.foreground, 0.68)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.Wrap
                      }
                    }

                    MouseArea {
                      id: gatedHover
                      anchors.fill: parent
                      hoverEnabled: true
                      acceptedButtons: Qt.NoButton
                      cursorShape: Qt.ArrowCursor
                    }

                    PanelToolTip {
                      visible: gatedHover.containsMouse && root.humanGatedTooltip !== ""
                      text: Model.sanitizePlainText(root.humanGatedTooltip, 160)
                      fontFamily: root.fontFamily
                    }
                  }

                  // Tier 0: observe (subtle read-only inspection caption)
                  Column {
                    id: observeCol
                    visible: remItem.isObserve
                    width: parent.width
                    spacing: Style.space(2)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(5)

                      BorderSurface {
                        implicitWidth: obsBadgeText.implicitWidth + Style.space(8)
                        implicitHeight: obsBadgeText.implicitHeight + Style.space(2)
                        radius: Style.cornerRadius
                        color: Util.alpha(root.foreground, 0.08)
                        borderSpec: Border.none()

                        PlainText {
                          id: obsBadgeText
                          anchors.centerIn: parent
                          text: root.observeBadge
                          color: Util.alpha(root.foreground, 0.68)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideNone
                        }
                      }

                      PlainText {
                        Layout.fillWidth: true
                        visible: remItem.remTitle !== ""
                        text: remItem.remTitle
                        color: Util.alpha(root.foreground, 0.78)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.WordWrap
                      }
                    }

                    PlainText {
                      visible: remItem.remArgv !== ""
                      width: parent.width
                      text: remItem.remArgv
                      color: Util.alpha(root.foreground, 0.62)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.Wrap
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // Subtle causal-chain loading indicator
  PlainText {
    visible: root.explainLoading
    width: parent.width
    text: root.loadingExplainText
    color: Util.alpha(root.foreground, 0.62)
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  // Subtle observability-gap notes from `prana explain`
  BorderSurface {
    visible: root.observabilityGaps.length > 0
    width: parent.width
    implicitHeight: gapCol.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: Util.alpha(root.foreground, 0.04)
    borderSpec: Border.flat(Util.alpha(root.foreground, 0.14), 1)

    Column {
      id: gapCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.topMargin: Style.space(6)
      spacing: Style.space(3)

      PlainText {
        width: parent.width
        text: root.observabilityGapLabel
        color: Util.alpha(root.foreground, 0.62)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Repeater {
        model: root.observabilityGaps

        delegate: PlainText {
          required property var modelData
          width: gapCol.width
          text: "\u2022 " + String(modelData || "")
          color: Util.alpha(root.foreground, 0.68)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
