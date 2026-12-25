pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Charts.js" as Charts

// What the battery panel shows: the readings with their charts.
PanelKeyCatcher {
  id: root

  // BarWidget.qml, which has the service and the texts about it.
  required property var widget
  readonly property var service: widget.service
  readonly property alias history: reader

  readonly property var ranges: ["day", "week", "month", "all"]
  readonly property bool little: reader.current && reader.result.rows.length < Charts.FEWEST_SLOTS
  readonly property string historyMessage: reader.failed ? strings.t("historyFailed")
    : !little ? "" : strings.t(reader.result.rows.length === 0 ? "historyEmpty" : "historyLittle")
  // While another range is read, the charts of the last one stay, dimmed.
  // Before the first one, they are blank rather than missing, so nothing jumps.
  readonly property var shown: historyMessage !== "" ? null : reader.result || { from: 0, to: 0, slots: 0, rows: [] }
  readonly property bool charted: shown !== null && shown.rows.length > 0

  readonly property var colors: [
    Commons.Color.accent,
    Charts.furthest(Commons.Color.accent, Commons.Color.warning, Commons.Color.popups.text),
    Qt.alpha(Commons.Color.popups.text, 0.5)
  ]

  // The slot pointed at, by the mouse or the keys, and its row unless it is a gap.
  property int pointed: -1
  readonly property var pointedRow: charted && pointed >= 0 ? shown.rows.find(row => row.slot === pointed) || null : null
  onShownChanged: if (shown === null || pointed >= shown.slots) pointed = -1

  readonly property bool changing: service !== null && service.changing
  readonly property bool limitOffered: service !== null && (service.canChangeLimit || changing)
  onLimitOfferedChanged: if (!limitOffered && cursor === "limit") moveTo("range")

  // The keyboard cursor: on the charge limit's button, on a range or on the charts.
  // Nowhere until an arrow key is pressed, and again once the panel closes.
  property string cursor: ""
  property int rangeCursor: 0

  implicitHeight: column.implicitHeight

  // The panel stays loaded while it is closed.
  readonly property bool opened: widget.opened
  onOpenedChanged: if (!opened) moveTo("")

  onMoveRequested: (dx, dy) => {
    if (cursor === "") return moveTo("range")
    if (dy !== 0) {
      const stops = [limitOffered ? "limit" : "", "range", charted ? "charts" : ""].filter(stop => stop !== "")
      moveTo(stops[Math.max(0, Math.min(stops.length - 1, stops.indexOf(cursor) + dy))])
    } else if (cursor === "range") {
      rangeCursor = Math.max(0, Math.min(ranges.length - 1, rangeCursor + dx))
    } else if (cursor === "charts") {
      pointed = Math.max(0, Math.min(shown.slots - 1, pointed + dx * Math.ceil(shown.slots / 96)))
    }
  }
  onActivateRequested: {
    if (cursor === "range") reader.range = ranges[rangeCursor]
    else if (cursor === "limit") {
      // A held key asks again and again, and must press only once.
      moveTo("")
      service.changeLimit()
    }
  }
  onCloseRequested: widget.close()
  onTabRequested: direction => widget.switchPanel(direction)

  function moveTo(stop) {
    if (stop === cursor) return
    cursor = stop
    if (stop === "range") rangeCursor = ranges.indexOf(reader.range)
    pointed = stop === "charts" ? shown.slots - 1 : -1
  }

  function percent(value, decimals) { return Commons.I18n.formatNumber(value, decimals || 0) + "%" }
  function duration(seconds) {
    const minutes = Math.max(1, Math.round(seconds / 60))
    const rest = Commons.I18n.formatNumber(minutes % 60)
    return minutes < 60 ? strings.t("minutes").arg(rest) : strings.t("hoursMinutes").arg(Commons.I18n.formatNumber(Math.floor(minutes / 60))).arg(rest)
  }
  function watts(value) { return Commons.I18n.formatNumber(value, 1) + " W" }

  // A chart's value: at the time pointed at, or else now.
  function reading(now, then) {
    if (pointed >= 0) return pointedRow ? then(pointedRow) : "–"
    return widget.ready ? now(service) : "–"
  }
  function spread(values, decimals) {
    const low = percent(values.low, decimals), high = percent(values.high, decimals)
    return low === high ? high : low + " – " + high
  }
  function powerAt(row) {
    // Without the peaks, which would not fit twice.
    if (row.power[0] && row.power[1])
      return strings.t("doing.charging") + " " + watts(row.power[0].mean) + " · " + strings.t("doing.battery") + " " + watts(row.power[1].mean)
    const power = row.power[row.doing - 1]
    if (!power) return "–"
    const mean = watts(power.mean), high = watts(power.high)
    return mean === high ? mean : strings.t("powerPeak").arg(mean).arg(high)
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  History {
    id: reader
    folder: root.service ? root.service.stateDir + "/history" : ""
    active: root.widget.opened && root.service !== null
    slots: level.plotWidth
  }

  component Words: Text {
    textFormat: Text.PlainText
    width: parent.width
    wrapMode: Text.WordWrap
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Chart: HistoryChart {
    history: root.shown
    colors: root.colors
    pointed: root.pointed
    opacity: reader.current || !root.charted ? 1 : 0.4
    onPointedAt: slot => root.pointed = slot
  }

  Column {
    id: column
    width: parent.width
    spacing: Style.spacing.xxl

    Item {
      width: parent.width
      // Always as high as with the button, so that nothing jumps when it comes or goes.
      implicitHeight: Math.max(title.implicitHeight, limitButton.implicitHeight)

      Words {
        id: title
        anchors.verticalCenter: parent.verticalCenter
        text: root.widget.statusText || strings.t("title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      Words {
        objectName: "timeLeft"
        anchors.verticalCenter: parent.verticalCenter
        visible: root.widget.ready && !root.service.readFailed && root.service.status === "battery" && root.service.secondsLeft > 0
        horizontalAlignment: Text.AlignRight
        text: visible ? strings.t("timeLeft").arg(root.duration(root.service.secondsLeft)) : ""
      }
      Button {
        id: limitButton
        objectName: "limitButton"
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: root.limitOffered
        enabled: !root.changing
        opacity: enabled ? 1 : 0.6
        bordered: true
        hasCursor: root.cursor === "limit"
        foreground: Commons.Color.popups.text
        text: root.changing ? strings.t("limitChanging")
          : strings.t(root.service !== null && root.service.nextLimit === "on" ? "limitStop" : "limitOnce")
        onClicked: root.service.changeLimit()
      }
    }

    Words {
      objectName: "limitError"
      visible: root.service !== null && root.service.changeFailed
      text: strings.t(root.service !== null && root.service.leftOff && root.service.limit === "off" ? "limitLeftOff" : "limitFailed")
      color: Commons.Color.urgent
    }

    Words {
      visible: text !== ""
      text: root.widget.errorText
      color: Commons.Color.urgent
    }

    ButtonGroup {
      focusable: false
      options: root.ranges.map(range => ({ value: range, label: strings.t("range." + range) }))
      value: reader.range
      cursorIndex: root.cursor === "range" ? root.rangeCursor : -1
      foreground: Commons.Color.popups.text
      onChanged: value => reader.range = value
    }

    // The legend, and the time pointed at.
    Item {
      visible: root.shown !== null
      width: parent.width
      implicitHeight: legend.implicitHeight

      Row {
        id: legend
        anchors.left: parent.left
        spacing: Style.spacing.xxl

        Repeater {
          model: ["doing.charging", "doing.battery", "doing.idle"]

          Row {
            id: entry
            required property string modelData
            required property int index
            spacing: Style.spacing.md

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(8)
              height: width
              color: root.colors[entry.index]
            }
            Text {
              textFormat: Text.PlainText
              text: strings.t(entry.modelData)
              color: Commons.Color.popups.text
              opacity: 0.7
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
      Text {
        textFormat: Text.PlainText
        anchors.right: parent.right
        visible: root.charted && root.pointed >= 0
        text: visible ? new Date((root.shown.from + (root.pointed + 0.5) * (root.shown.to - root.shown.from) / root.shown.slots) * 1000)
          .toLocaleString(Qt.locale(Commons.I18n.formatLocale), root.shown.to - root.shown.from > 365 * 86400 ? "d MMM yyyy HH:mm" : "d MMM HH:mm") : ""
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Words {
      visible: text !== ""
      text: root.historyMessage
      color: reader.failed ? Commons.Color.urgent : Commons.Color.popups.text
    }

    Chart {
      id: level
      width: parent.width
      metric: "level"
      label: strings.t("level")
      value: root.reading(now => root.percent(Math.round(now.level)), then => root.spread(then.level))
    }

    Chart {
      width: parent.width
      metric: "power"
      label: strings.t("power")
      value: root.reading(now => root.watts(now.watts), then => root.powerAt(then))
    }

    Row {
      width: parent.width
      spacing: Style.spacing.xxl

      Chart {
        width: (parent.width - parent.spacing) / 2
        metric: "health"
        plotHeight: Style.space(48)
        timeLabels: 4
        label: strings.t("health")
        value: root.reading(now => root.percent(now.health, 1), then => root.percent(then.health.mean, 1))
      }

      Chart {
        width: (parent.width - parent.spacing) / 2
        metric: "cycles"
        plotHeight: Style.space(48)
        timeLabels: 4
        label: strings.t("cycles")
        value: root.reading(now => Commons.I18n.formatNumber(now.cycles), then => Commons.I18n.formatNumber(then.cycles.high))
      }
    }

    Words {
      visible: text !== ""
      text: root.widget.historyText
      color: root.service !== null && root.service.recordFailed ? Commons.Color.urgent : Commons.Color.popups.text
      opacity: root.service !== null && root.service.recordFailed ? 1 : 0.7
    }
  }
}
