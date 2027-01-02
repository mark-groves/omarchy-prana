import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Upgraded Audio section: prominent Bluetooth HFP stuck-headset rescue banner,
// PipeWire audio-health warning strip, compact Bluetooth A2DP codec picker, and
// dynamic speaker tuning presets (with graceful fallback to v0.2 availableModes).
Column {
  id: root

  property var audioData: null
  property var audioHealth: null
  property var audioBt: null
  property var audioList: null
  property string effectiveAudioMode: ""
  property var pendingControls: ({})
  property bool hasCursor: false
  property string cursorSubRow: ""
  property var moveGate: null
  property color foreground: Commons.Color.popups.text
  property color background: Commons.Color.popups.background
  property color accent: Commons.Color.accent
  property color warningColor: Commons.Color.warning
  property color urgentColor: Commons.Color.urgent
  property string fontFamily: Style.font.family

  // Localized labels passed from Panel.qml
  property string rescueTitle: "Muffled headset detected"
  property string rescueSubtitleTemplate: "%1 stuck in HFP mode"
  property string rescueGenericSubtitle: "Bluetooth headset stuck in HFP call profile"
  property string rescueButtonLabel: "Fix Muffled Headset \u2192 A2DP"
  property string dummyOutputWarning: "Dummy Output active \u2014 no hardware audio sink"
  property string xrunsWarningText: ""
  property string errorsWarningText: ""
  property string clockInfoTemplate: "%1 kHz \u00B7 %2"
  property string btHeaderLabel: "Bluetooth Codec"
  property string btStuckBadge: "HFP"
  property string speakerModesLabel: "Speaker Tuning"
  property string restartNoticeText: "Switching restarts PipeWire"
  property string modeMusicLabel: "Music"
  property string modeDynamicLabel: "Dynamic"
  property string modeOffLabel: "Off"

  signal rescueRequested(int deviceId)
  signal btCodecRequested(string codec, int deviceId)
  signal speakerModeRequested(string mode, bool requiresRestart)
  signal subRowHovered(string subRow)
  signal activeItemChanged(Item item)

  function _isList(value) {
    return !!(value && typeof value.length === "number" && typeof value !== "string")
  }

  function _isPending(key) {
    return !!(pendingControls && pendingControls[key] === true)
  }

  function _chunkRows(items, maxPerRow) {
    var rows = []
    if (!_isList(items) || items.length === 0) return rows
    var step = maxPerRow > 0 ? maxPerRow : 4
    for (var start = 0; start < items.length; start += step) {
      var chunk = []
      var end = Math.min(start + step, items.length)
      for (var i = start; i < end; i++) {
        chunk.push(items[i])
      }
      if (chunk.length > 0) rows.push(chunk)
    }
    return rows
  }

  function _speakerOption(value, customLabel, customTooltip) {
    var val = String(value || "")
    var lower = val.toLowerCase()
    var lbl = customLabel && String(customLabel) !== "" ? String(customLabel) : ""
    var icon = ""
    if (lower === "music") {
      lbl = root.modeMusicLabel
      icon = Model.ICON_MUSIC || "\u{F0387}"
    } else if (lower === "dynamic") {
      lbl = root.modeDynamicLabel
      icon = Model.ICON_DYNAMIC || "\u{F0EA2}"
    } else if (lower === "off") {
      lbl = root.modeOffLabel
      icon = ""
    } else {
      if (lbl === "") {
        lbl = typeof Model.humanizeToken === "function" ? Model.humanizeToken(val) : val
      }
      icon = ""
    }
    return {
      value: val,
      label: lbl,
      icon: icon,
      tooltip: customTooltip ? String(customTooltip) : ""
    }
  }

  readonly property var btDevices: audioBt && _isList(audioBt.devices) ? audioBt.devices : []

  readonly property var primaryBtDevice: {
    if (btDevices.length === 0) return null
    for (var i = 0; i < btDevices.length; i++) {
      if (btDevices[i] && btDevices[i].hfpStuckWarning === true) return btDevices[i]
    }
    return btDevices[0] || null
  }

  readonly property int primaryBtDeviceId: primaryBtDevice && primaryBtDevice.deviceId !== undefined && primaryBtDevice.deviceId !== null
    ? Number(primaryBtDevice.deviceId)
    : 0

  readonly property bool showRescueBanner: !!(primaryBtDevice && primaryBtDevice.hfpStuckWarning)
    || !!(audioBt && audioBt.hasStuckDevice)
    || !!(audioHealth && Number(audioHealth.btHfpStuckCount || 0) > 0)

  readonly property bool showHealthWarning: !!(audioHealth
    && (audioHealth.dummyOutputActive === true
      || Number(audioHealth.totalXruns || 0) > 0
      || Number(audioHealth.totalErrors || 0) > 0))

  readonly property string healthPrimaryText: {
    if (!audioHealth) return ""
    if (audioHealth.dummyOutputActive === true) return root.dummyOutputWarning
    var xruns = Number(audioHealth.totalXruns || 0)
    if (xruns > 0) return root.xrunsWarningText
    var errs = Number(audioHealth.totalErrors || 0)
    if (errs > 0) return root.errorsWarningText
    return ""
  }

  readonly property string healthClockText: {
    if (!audioHealth) return ""
    var rawRate = audioHealth.sampleRateHz !== undefined && audioHealth.sampleRateHz !== null
      ? Number(audioHealth.sampleRateHz)
      : (audioHealth.clockRate !== undefined && audioHealth.clockRate !== null
          ? Number(audioHealth.clockRate)
          : (audioHealth.rateHz !== undefined && audioHealth.rateHz !== null ? Number(audioHealth.rateHz) : 0))
    var rawQuantum = audioHealth.quantum !== undefined && audioHealth.quantum !== null
      ? Number(audioHealth.quantum)
      : (audioHealth.clockQuantum !== undefined && audioHealth.clockQuantum !== null ? Number(audioHealth.clockQuantum) : 0)
    if (!isFinite(rawRate) || rawRate <= 0 || !isFinite(rawQuantum) || rawQuantum <= 0) return ""
    var khz = rawRate >= 1000 ? (rawRate / 1000.0) : rawRate
    var khzStr = Math.abs(khz - Math.round(khz)) < 0.01
      ? Commons.I18n.formatNumber(Math.round(khz))
      : Commons.I18n.formatNumber(khz, 1)
    return root.clockInfoTemplate.arg(khzStr).arg(Commons.I18n.formatNumber(Math.round(rawQuantum)))
  }

  readonly property string healthSecondaryText: {
    if (!audioHealth) return ""
    var parts = []
    var xruns = Number(audioHealth.totalXruns || 0)
    var errs = Number(audioHealth.totalErrors || 0)
    if (audioHealth.dummyOutputActive === true && xruns > 0 && root.xrunsWarningText !== "") {
      parts.push(root.xrunsWarningText)
    }
    if (errs > 0 && (audioHealth.dummyOutputActive === true || xruns > 0) && root.errorsWarningText !== "") {
      parts.push(root.errorsWarningText)
    }
    if (healthClockText !== "") parts.push(healthClockText)
    return parts.join(" \u00B7 ")
  }

  readonly property var btCodecOptionRows: {
    if (!primaryBtDevice || !_isList(primaryBtDevice.availableCodecOptions)) return []
    var opts = []
    for (var i = 0; i < primaryBtDevice.availableCodecOptions.length; i++) {
      var item = primaryBtDevice.availableCodecOptions[i]
      if (!item) continue
      if (typeof item === "string") {
        opts.push({ value: item, label: item.toUpperCase(), tooltip: "" })
      } else {
        var val = item.value ? String(item.value) : (item.codec ? String(item.codec) : "")
        if (val === "") continue
        var lbl = item.label ? String(item.label) : val.toUpperCase()
        opts.push({
          value: val,
          label: lbl,
          tooltip: item.tooltip ? String(item.tooltip) : ""
        })
      }
    }
    return _chunkRows(opts, 4)
  }

  readonly property string activeBtCodecValue: {
    if (!primaryBtDevice) return ""
    var raw = primaryBtDevice.activeCodecSlug
      ? String(primaryBtDevice.activeCodecSlug)
      : (primaryBtDevice.activeCodecValue
          ? String(primaryBtDevice.activeCodecValue)
          : (primaryBtDevice.activeCodec
              ? String(primaryBtDevice.activeCodec)
              : (primaryBtDevice.codec ? String(primaryBtDevice.codec) : "")))
    if (raw === "") return ""
    var normalized = typeof Model.normalizeBtCodec === "function" ? Model.normalizeBtCodec(raw) : ""
    var target = normalized !== "" ? normalized : raw
    var lower = target.toLowerCase()
    for (var r = 0; r < btCodecOptionRows.length; r++) {
      var row = btCodecOptionRows[r]
      for (var c = 0; c < row.length; c++) {
        if (String(row[c].value) === target || String(row[c].value).toLowerCase() === lower) {
          return String(row[c].value)
        }
      }
    }
    return target
  }

  readonly property string activeBtBadgeText: {
    if (!primaryBtDevice) return ""
    if (primaryBtDevice.hfpStuckWarning === true) return root.btStuckBadge
    if (primaryBtDevice.activeCodecLabel) return String(primaryBtDevice.activeCodecLabel)
    var val = activeBtCodecValue
    if (val !== "") {
      for (var r = 0; r < btCodecOptionRows.length; r++) {
        var row = btCodecOptionRows[r]
        for (var c = 0; c < row.length; c++) {
          if (String(row[c].value) === val && row[c].label) {
            return String(row[c].label)
          }
        }
      }
      return val.toUpperCase()
    }
    return ""
  }

  readonly property var speakerOptionRows: {
    var opts = []
    if (audioList && _isList(audioList.presets) && audioList.presets.length > 0) {
      for (var i = 0; i < audioList.presets.length; i++) {
        var preset = audioList.presets[i]
        if (!preset) continue
        if (typeof preset === "string") {
          if (preset !== "") opts.push(_speakerOption(preset, "", ""))
        } else {
          var pVal = preset.name
            ? String(preset.name)
            : (preset.value ? String(preset.value) : (preset.id ? String(preset.id) : ""))
          if (pVal === "") continue
          opts.push(_speakerOption(
            pVal,
            preset.label ? String(preset.label) : "",
            preset.description ? String(preset.description) : ""
          ))
        }
      }
    } else if (audioData && audioData.ready !== false && _isList(audioData.availableModes) && audioData.availableModes.length > 0) {
      for (var m = 0; m < audioData.availableModes.length; m++) {
        var mode = String(audioData.availableModes[m] || "")
        if (mode !== "") opts.push(_speakerOption(mode, "", ""))
      }
    }
    return _chunkRows(opts, 4)
  }

  readonly property bool hasSelectableBtCodecs: primaryBtDevice !== null && btCodecOptionRows.length > 0
  readonly property bool hasSpeakerModes: speakerOptionRows.length > 0
  readonly property bool restartFree: audioList
    ? (audioList.restartFree === true)
    : (audioData ? (audioData.restartFree === true) : true)
  readonly property bool hasAnyContent: showRescueBanner || showHealthWarning || hasSelectableBtCodecs || hasSpeakerModes
  readonly property bool showSpeakerHeader: showRescueBanner || showHealthWarning || hasSelectableBtCodecs || !restartFree

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(8)

  // 1. Bluetooth HFP stuck-headset rescue banner
  BorderSurface {
    id: rescueCard
    visible: root.showRescueBanner
    readonly property bool subRowHasCursor: root.hasCursor && root.cursorSubRow === "rescue"
    onSubRowHasCursorChanged: if (subRowHasCursor) root.activeItemChanged(rescueCard)
    width: parent.width
    implicitHeight: rescueCol.implicitHeight + Style.space(16)
    radius: Style.cornerRadius
    color: Util.alpha(root.warningColor, 0.14)
    borderSpec: subRowHasCursor
      ? Border.controlSpec("hover-cursor", root.foreground, root.accent)
      : Border.flat(Util.alpha(root.warningColor, 0.55), 1)

    Column {
      id: rescueCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.topMargin: Style.space(8)
      spacing: Style.space(7)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        PlainText {
          text: Model.ICON_HEADSET || "\u{F02CE}"
          color: root.warningColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.icon
          elide: Text.ElideNone
        }

        Column {
          Layout.fillWidth: true
          spacing: Style.space(2)

          PlainText {
            width: parent.width
            text: root.rescueTitle
            color: root.warningColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            wrapMode: Text.WordWrap
          }

          PlainText {
            width: parent.width
            text: root.primaryBtDevice && root.primaryBtDevice.description
              ? root.rescueSubtitleTemplate.arg(String(root.primaryBtDevice.description))
              : root.rescueGenericSubtitle
            color: Util.alpha(root.foreground, 0.82)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }

      Button {
        id: rescueBtn
        width: parent.width
        text: root.rescueButtonLabel
        iconText: Model.ICON_HEADPHONES || "\u{F02CB}"
        bordered: true
        hasCursor: rescueCard.subRowHasCursor
        enabled: !root._isPending("bt_codec")
        opacity: rescueBtn.enabled ? 1.0 : 0.68
        foreground: root.foreground
        background: Util.alpha(root.warningColor, 0.16)
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        iconSize: Style.font.iconSmall
        horizontalPadding: Style.spacing.sm
        verticalPadding: Style.space(5)
        tooltipText: Model.sanitizePlainText(root.rescueButtonLabel, 160)

        Behavior on opacity {
          NumberAnimation {
            duration: Style.duration(120)
            easing.type: Easing.OutCubic
          }
        }

        onClicked: {
          if (!root._isPending("bt_codec")) {
            root.rescueRequested(root.primaryBtDeviceId)
          }
        }

        HoverHandler {
          onPointChanged: {
            if (hovered && (!root.moveGate || root.moveGate.moved(rescueBtn, point.position))) {
              root.subRowHovered("rescue")
            }
          }
        }
      }
    }
  }

  // 2. PipeWire audio-health warning strip
  BorderSurface {
    visible: root.showHealthWarning
    width: parent.width
    implicitHeight: healthRow.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: Util.alpha(root.warningColor, 0.10)
    borderSpec: Border.flat(Util.alpha(root.warningColor, 0.38), 1)

    RowLayout {
      id: healthRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(6)

      PlainText {
        text: Model.ICON_WARN || "\u{F0026}"
        color: root.warningColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.iconSmall
        elide: Text.ElideNone
      }

      Column {
        Layout.fillWidth: true
        spacing: Style.space(2)

        PlainText {
          width: parent.width
          text: root.healthPrimaryText
          color: root.warningColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          wrapMode: Text.WordWrap
        }

        PlainText {
          visible: root.healthSecondaryText !== ""
          width: parent.width
          text: root.healthSecondaryText
          color: Util.alpha(root.foreground, 0.72)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }

  // 3. Bluetooth A2DP codec picker
  Column {
    id: btCodecSection
    visible: root.hasSelectableBtCodecs
    readonly property bool subRowHasCursor: root.hasCursor && root.cursorSubRow === "btCodec"
    onSubRowHasCursorChanged: if (subRowHasCursor) root.activeItemChanged(btCodecSection)
    width: parent.width
    spacing: Style.space(5)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      PlainText {
        text: Model.ICON_BLUETOOTH_AUDIO || "\u{F00B0}"
        color: root.primaryBtDevice && root.primaryBtDevice.hfpStuckWarning
          ? root.warningColor
          : root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.iconSmall
        elide: Text.ElideNone
      }

      PlainText {
        Layout.fillWidth: true
        text: root.primaryBtDevice && root.primaryBtDevice.description
          ? String(root.primaryBtDevice.description)
          : root.btHeaderLabel
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      BorderSurface {
        visible: root.activeBtBadgeText !== ""
        readonly property color badgeColor: (root.primaryBtDevice && root.primaryBtDevice.hfpStuckWarning)
          ? root.warningColor
          : root.accent

        implicitWidth: Math.min(Math.round(root.width * 0.42), btBadgeText.implicitWidth + Style.space(10))
        implicitHeight: btBadgeText.implicitHeight + Style.space(3)
        radius: Style.cornerRadius
        color: Util.alpha(badgeColor, 0.14)
        borderSpec: Border.flat(Util.alpha(badgeColor, 0.40), 1)

        PlainText {
          id: btBadgeText
          anchors.centerIn: parent
          width: Math.min(implicitWidth, Math.max(0, Math.round(root.width * 0.42) - Style.space(10)))
          text: root.activeBtBadgeText
          color: parent.badgeColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    Repeater {
      model: root.btCodecOptionRows

      delegate: SegmentedRow {
        required property var modelData
        width: root.width
        options: modelData
        value: root.activeBtCodecValue
        busy: root._isPending("bt_codec")
        hasCursor: btCodecSection.subRowHasCursor
        moveGate: root.moveGate
        foreground: root.foreground
        background: root.background
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        padY: Style.space(4)
        onPicked: function(val) {
          if (!root._isPending("bt_codec")) {
            root.btCodecRequested(val, root.primaryBtDeviceId)
          }
        }
        onChipHovered: root.subRowHovered("btCodec")
      }
    }
  }

  // 4. Dynamic speaker tuning modes (v0.3 presets + v0.2 availableModes fallback)
  Column {
    id: speakerSection
    visible: root.hasSpeakerModes
    readonly property bool subRowHasCursor: root.hasCursor && root.cursorSubRow === "speakers"
    onSubRowHasCursorChanged: if (subRowHasCursor) root.activeItemChanged(speakerSection)
    width: parent.width
    spacing: Style.space(5)

    RowLayout {
      visible: root.showSpeakerHeader
      width: parent.width
      spacing: Style.space(6)

      PlainText {
        Layout.fillWidth: true
        text: root.speakerModesLabel
        color: Util.alpha(root.foreground, 0.74)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      BorderSurface {
        visible: !root.restartFree && root.restartNoticeText !== ""
        implicitWidth: Math.min(Math.round(root.width * 0.62), restartText.implicitWidth + Style.space(10))
        implicitHeight: restartText.implicitHeight + Style.space(3)
        radius: Style.cornerRadius
        color: Util.alpha(root.warningColor, 0.10)
        borderSpec: Border.flat(Util.alpha(root.warningColor, 0.34), 1)

        PlainText {
          id: restartText
          anchors.centerIn: parent
          width: Math.min(implicitWidth, Math.max(0, Math.round(root.width * 0.62) - Style.space(10)))
          text: root.restartNoticeText
          color: root.warningColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    Repeater {
      model: root.speakerOptionRows

      delegate: SegmentedRow {
        required property var modelData
        width: root.width
        options: modelData
        value: root.effectiveAudioMode
        busy: root._isPending("audio_mode")
        hasCursor: speakerSection.subRowHasCursor
        moveGate: root.moveGate
        foreground: root.foreground
        background: root.background
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        onPicked: function(mode) {
          if (mode !== root.effectiveAudioMode && !root._isPending("audio_mode")) {
            root.speakerModeRequested(mode, !root.restartFree)
          }
        }
        onChipHovered: root.subRowHovered("speakers")
      }
    }
  }
}
