import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "../Model.js" as Model

// Daemon-hydrated interactive multi-metric sparkline chart with clickable
// metric tabs, semantic bar colors, RTL mirroring, and instant hover tooltip.
Column {
  id: chart

  property var samples: []
  property string activeMetric: "watts"
  property string wattsLabel: "Watts"
  property string tempLabel: "Temp"
  property string fansLabel: "Fans"
  property string dgpuLabel: "dGPU"
  property var metricLabels: ({
    watts: wattsLabel,
    temp: tempLabel,
    fans: fansLabel,
    dgpu: dgpuLabel
  })
  property string tempUnit: "%1 °C"
  property string wattsUnit: "%1 W"
  property string rpmUnit: "%1 RPM"
  property string pctUnit: "%1%"
  property string dgpuActiveLabel: "active"
  property string dgpuIdleLabel: "suspended"
  property string tooltipTemplate: "%1 · %2"
  property var formatReadingFn: null
  property color foreground: Commons.Color.popups.text
  property color accent: Commons.Color.accent
  property color warningColor: Commons.Color.warning
  property color urgentColor: Commons.Color.urgent
  property string fontFamily: Style.font.family
  property bool animate: true
  property bool hasCursor: false
  property int cursorIndex: -1
  property var moveGate: null

  signal metricSelected(string metric)
  signal tabHovered(int index)

  readonly property var sampleList: samples && typeof samples.length === "number" ? samples : []
  readonly property int sampleCount: sampleList.length
  readonly property var metrics: ["watts", "temp", "fans", "dgpu"]

  readonly property real scaleMax: {
    var peak = 0
    for (var i = 0; i < sampleCount; i++) {
      var v = sampleValue(sampleList[i], activeMetric)
      if (v !== null && v > peak) peak = v
    }
    if (activeMetric === "temp") return 100
    if (activeMetric === "dgpu") return 100
    if (activeMetric === "fans") return Math.max(3000, peak * 1.1)
    return Math.max(15, peak * 1.15)
  }

  readonly property int hoveredIndex: {
    if (!chartMouse.containsMouse || sampleCount <= 0 || plotArea.slotWidth <= 0) return -1
    var raw = Math.floor(chartMouse.mouseX / plotArea.slotWidth)
    var clamped = Math.max(0, Math.min(sampleCount - 1, raw))
    return LayoutMirroring.enabled ? (sampleCount - 1 - clamped) : clamped
  }
  readonly property var hoveredSample: hoveredIndex >= 0 && hoveredIndex < sampleCount
    ? sampleList[hoveredIndex]
    : null
  readonly property var latestSample: sampleCount > 0 ? sampleList[sampleCount - 1] : null

  function labelForMetric(key) {
    if (key === "watts") return wattsLabel
    if (key === "temp") return tempLabel
    if (key === "fans") return fansLabel
    if (key === "dgpu") return dgpuLabel
    return metricLabels && metricLabels[key] ? String(metricLabels[key]) : key
  }

  function sampleValue(sample, metric) {
    if (!sample) return null
    if (metric === "watts") {
      if (sample.batteryPowerUw !== undefined && sample.batteryPowerUw !== null && isFinite(Number(sample.batteryPowerUw)) && Number(sample.batteryPowerUw) > 0)
        return Number(sample.batteryPowerUw) / 1000000.0
      if (sample.raplPkgPowerUw !== undefined && sample.raplPkgPowerUw !== null && isFinite(Number(sample.raplPkgPowerUw)) && Number(sample.raplPkgPowerUw) > 0)
        return Number(sample.raplPkgPowerUw) / 1000000.0
      if (sample.batteryPowerUw !== undefined && sample.batteryPowerUw !== null && isFinite(Number(sample.batteryPowerUw)))
        return Math.max(0, Number(sample.batteryPowerUw) / 1000000.0)
      if (sample.watts !== undefined && sample.watts !== null && isFinite(Number(sample.watts)))
        return Math.max(0, Number(sample.watts))
      if (sample.powerW !== undefined && sample.powerW !== null && isFinite(Number(sample.powerW)))
        return Math.max(0, Number(sample.powerW))
      if (sample.batPowerUw !== undefined && sample.batPowerUw !== null && isFinite(Number(sample.batPowerUw)))
        return Math.max(0, Number(sample.batPowerUw) / 1000000.0)
      if (sample.powerUw !== undefined && sample.powerUw !== null && isFinite(Number(sample.powerUw)))
        return Math.max(0, Number(sample.powerUw) / 1000000.0)
      return null
    }
    if (metric === "temp") {
      if (sample.tempC !== undefined && sample.tempC !== null && isFinite(Number(sample.tempC)))
        return Number(sample.tempC)
      if (sample.pkgTempC !== undefined && sample.pkgTempC !== null && isFinite(Number(sample.pkgTempC)))
        return Number(sample.pkgTempC)
      if (sample.pkgTempMc !== undefined && sample.pkgTempMc !== null && isFinite(Number(sample.pkgTempMc)))
        return Number(sample.pkgTempMc) / 1000.0
      return null
    }
    if (metric === "fans") {
      if (sample.fanRpm !== undefined && sample.fanRpm !== null && isFinite(Number(sample.fanRpm)))
        return Math.max(0, Number(sample.fanRpm))
      if (sample.fanMaxRpm !== undefined && sample.fanMaxRpm !== null && isFinite(Number(sample.fanMaxRpm)))
        return Math.max(0, Number(sample.fanMaxRpm))
      var f1 = sample.fan1Rpm !== undefined && sample.fan1Rpm !== null && isFinite(Number(sample.fan1Rpm)) ? Number(sample.fan1Rpm) : null
      var f2 = sample.fan2Rpm !== undefined && sample.fan2Rpm !== null && isFinite(Number(sample.fan2Rpm)) ? Number(sample.fan2Rpm) : null
      if (f1 !== null && f2 !== null) return Math.max(0, Math.max(f1, f2))
      if (f1 !== null) return Math.max(0, f1)
      if (f2 !== null) return Math.max(0, f2)
      return null
    }
    if (metric === "dgpu") {
      if (sample.dgpuActivePct !== undefined && sample.dgpuActivePct !== null && isFinite(Number(sample.dgpuActivePct)))
        return Math.max(0, Math.min(100, Number(sample.dgpuActivePct)))
      if (sample.dgpuPct !== undefined && sample.dgpuPct !== null && isFinite(Number(sample.dgpuPct)))
        return Math.max(0, Math.min(100, Number(sample.dgpuPct)))
      if (typeof sample.dgpuActive === "boolean") return sample.dgpuActive ? 100 : 0
      if (typeof sample.dgpuStatus === "string") {
        if (sample.dgpuStatus === "active") return 100
        if (sample.dgpuStatus === "resuming" || sample.dgpuStatus === "suspending") return 50
        return 0
      }
      return 0
    }
    return null
  }

  function isDischarging(sample) {
    return !!(sample && (
      sample.discharging === true ||
      sample.onBattery === true ||
      sample.batteryStatus === "Discharging" ||
      sample.acOnline === false
    ))
  }

  function sampleTime(sample) {
    if (!sample) return ""
    if (sample.localTime) return String(sample.localTime)
    if (sample.timeLabel) return String(sample.timeLabel)
    var rawMs = sample.wallMs !== undefined ? sample.wallMs : (sample.timestampMs !== undefined ? sample.timestampMs : sample.ts)
    if (rawMs !== undefined && rawMs !== null && isFinite(Number(rawMs)) && Number(rawMs) > 0) {
      var ms = Number(rawMs) > 1e12 ? Number(rawMs) : Number(rawMs) * 1000
      return Qt.locale(Commons.I18n.formatLocale).toString(new Date(ms), "HH:mm:ss")
    }
    return ""
  }

  function formatReading(sample, metric) {
    if (!sample) return "—"
    if (typeof formatReadingFn === "function") return String(formatReadingFn(sample, metric))
    var val = sampleValue(sample, metric)
    if (val === null) return "—"
    if (metric === "watts") return wattsUnit.arg(Commons.I18n.formatNumber(val, 1))
    if (metric === "temp") return tempUnit.arg(Commons.I18n.formatNumber(Math.round(val)))
    if (metric === "fans") return rpmUnit.arg(Commons.I18n.formatNumber(Math.round(val)))
    if (metric === "dgpu") {
      if (val >= 90) return dgpuActiveLabel
      if (val > 0) return pctUnit.arg(Commons.I18n.formatNumber(Math.round(val)))
      return dgpuIdleLabel
    }
    return Commons.I18n.formatNumber(val)
  }

  function barFraction(sample) {
    var val = sampleValue(sample, activeMetric)
    if (val === null) return 0
    if (activeMetric === "temp") return Math.max(0.08, Math.min(1, (val - 30) / 70))
    if (activeMetric === "dgpu") return val > 0 ? Math.max(0.28, val / 100) : 0.1
    return val <= 0 ? 0.06 : Math.max(0.08, Math.min(1, val / Math.max(1, scaleMax)))
  }

  function barColor(sample) {
    var val = sampleValue(sample, activeMetric)
    if (val === null) return Util.alpha(foreground, 0.16)
    if (activeMetric === "temp") {
      if (val >= 95) return urgentColor
      if (val >= 80) return warningColor
      return accent
    }
    if (activeMetric === "watts") {
      if (val >= 35 && isDischarging(sample)) return urgentColor
      if (val >= 20) return warningColor
      return accent
    }
    if (activeMetric === "dgpu") {
      if (val > 0) return isDischarging(sample) ? urgentColor : warningColor
      return Util.alpha(foreground, 0.24)
    }
    if (activeMetric === "fans") {
      if (val >= 4500) return warningColor
      return Util.alpha(foreground, 0.78)
    }
    return accent
  }

  function hoveredTooltipText() {
    if (!hoveredSample) return ""
    var timeStr = sampleTime(hoveredSample)
    var valStr = formatReading(hoveredSample, activeMetric)
    if (timeStr !== "") return tooltipTemplate.arg(timeStr).arg(valStr)
    return valStr
  }

  width: parent ? parent.width : Style.space(320)
  spacing: Style.space(6)

  // Compact metric selector tabs + live reading summary
  Item {
    width: parent.width
    implicitHeight: Math.max(tabRow.implicitHeight, summaryLabel.implicitHeight)

    Row {
      id: tabRow
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Repeater {
        model: chart.metrics

        delegate: BorderSurface {
          id: tabPill
          required property string modelData
          required property int index
          readonly property bool isSelected: chart.activeMetric === modelData
          readonly property bool isCursorTab: chart.hasCursor
            && (chart.cursorIndex >= 0 ? chart.cursorIndex === index : isSelected)

          implicitWidth: tabText.implicitWidth + Style.space(10)
          implicitHeight: tabText.implicitHeight + Style.space(4)
          radius: Style.cornerRadius
          color: isCursorTab
            ? Style.hoverFillFor(chart.foreground, chart.accent)
            : (isSelected
                ? Style.selectedFillFor(chart.foreground, chart.accent)
                : (tabMouse.containsMouse ? Style.hoverFillFor(chart.foreground, chart.accent) : "transparent"))
          borderSpec: isCursorTab
            ? Border.controlSpec("hover-cursor", chart.foreground, chart.accent)
            : (isSelected
                ? Border.controlSpec("selected", chart.foreground, chart.accent)
                : (tabMouse.containsMouse
                    ? Border.controlSpec("hover-cursor", chart.foreground, chart.accent)
                    : Border.controlSpec("normal", chart.foreground, chart.accent)))

          Behavior on color {
            enabled: chart.animate
            ColorAnimation { duration: Style.duration(120) }
          }

          PlainText {
            id: tabText
            anchors.centerIn: parent
            text: chart.labelForMetric(tabPill.modelData)
            color: tabPill.isSelected
              ? Style.selectedStateColor(chart.foreground, chart.accent)
              : Util.alpha(chart.foreground, 0.72)
            font.family: chart.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: tabPill.isSelected
            elide: Text.ElideNone
          }

          MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              chart.activeMetric = tabPill.modelData
              chart.metricSelected(tabPill.modelData)
            }
          }

          HoverHandler {
            onPointChanged: {
              if (hovered && (!chart.moveGate || chart.moveGate.moved(tabPill, point.position))) {
                chart.tabHovered(tabPill.index)
              }
            }
          }
        }
      }
    }

    PlainText {
      id: summaryLabel
      anchors.left: tabRow.right
      anchors.leftMargin: Style.space(6)
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Qt.AlignTrailing
      text: chart.formatReading(chart.hoveredSample || chart.latestSample, chart.activeMetric)
      color: Util.alpha(chart.foreground, 0.78)
      font.family: chart.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }
  }

  // Bar plot area
  Item {
    id: plotArea
    width: parent.width
    height: Style.space(40)

    readonly property real slotWidth: chart.sampleCount > 0 ? width / chart.sampleCount : 0
    readonly property int visualHoveredIndex: chart.hoveredIndex >= 0
      ? (LayoutMirroring.enabled ? (chart.sampleCount - 1 - chart.hoveredIndex) : chart.hoveredIndex)
      : -1

    // Subtle baseline rule
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Util.alpha(chart.foreground, 0.14)
    }

    Repeater {
      model: chart.sampleCount

      delegate: Item {
        id: colItem
        required property int index
        readonly property var sample: chart.sampleList[index]
        readonly property int visualIndex: LayoutMirroring.enabled
          ? (chart.sampleCount - 1 - index)
          : index
        readonly property real frac: chart.barFraction(sample)

        x: Math.round(visualIndex * plotArea.slotWidth)
        width: Math.max(1, Math.round((visualIndex + 1) * plotArea.slotWidth) - x - (plotArea.slotWidth >= 4 ? 1 : 0))
        height: plotArea.height

        Rectangle {
          visible: chart.hoveredIndex === colItem.index
          x: -1
          y: 0
          width: parent.width + 2
          height: parent.height
          radius: Style.space(2)
          color: Util.alpha(chart.foreground, 0.14)
        }

        Rectangle {
          visible: colItem.frac > 0
          width: parent.width
          height: Math.max(2, Math.round((plotArea.height - Style.space(3)) * colItem.frac))
          y: plotArea.height - 1 - height
          radius: Math.min(Style.space(2), width / 2)
          color: chart.barColor(colItem.sample)
          opacity: chart.hoveredIndex < 0 || chart.hoveredIndex === colItem.index ? 0.92 : 0.55

          Behavior on height {
            enabled: chart.animate
            NumberAnimation {
              duration: Style.duration(160)
              easing.type: Easing.OutCubic
            }
          }

          Behavior on color {
            enabled: chart.animate
            ColorAnimation { duration: Style.duration(140) }
          }
        }
      }
    }

    MouseArea {
      id: chartMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      delay: 0
      visible: chart.hoveredIndex >= 0 && chart.hoveredSample !== null
      fontFamily: chart.fontFamily
      x: Math.max(
        0,
        Math.min(
          plotArea.width - width,
          (plotArea.visualHoveredIndex + 0.5) * plotArea.slotWidth - width / 2
        )
      )
      y: -height - Style.space(6)
      text: Model.sanitizePlainText(chart.hoveredTooltipText(), 160)
    }
  }
}
