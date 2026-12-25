pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Charts.js" as Charts

// One chart of the battery history under its heading: a label, and the value
// now or at the time pointed at. Time runs left to right in every language.
Item {
  id: root

  property string label: ""
  property string value: ""
  // "level", "power", "health" or "cycles".
  property string metric: "level"
  // What Charts.parse() gives, or null to show the heading alone.
  property var history: null
  // The slot pointed at in any of the charts, or -1.
  property int pointed: -1
  property real plotHeight: Style.space(72)
  property int timeLabels: 7
  // Charging, running down, neither.
  property var colors: []

  readonly property color ink: Commons.Color.popups.text
  // Room for the numbers of the axis, the same in every chart so they line up.
  readonly property real gutter: Style.space(30)
  readonly property real plotWidth: Math.max(0, Math.floor(width - gutter))

  readonly property var rows: history ? history.rows : []
  readonly property bool drawn: rows.length > 0
  readonly property var axis: {
    if (!drawn) return { low: 0, high: 1, step: 1 }
    if (metric === "level") return { low: 0, high: 100, step: 50 }
    if (metric === "power") {
      const highest = group => rows.reduce((most, row) => row.power[group] ? Math.max(most, row.power[group].high) : most, 0)
      return Charts.axis(-highest(1), Math.max(highest(0), highest(2)), 4, 5)
    }
    const low = rows.reduce((least, row) => Math.min(least, row[metric].low), Infinity)
    const high = rows.reduce((most, row) => Math.max(most, row[metric].high), -Infinity)
    return Charts.axis(low, high, 3, 1)
  }
  readonly property var times: drawn ? Charts.timeTicks(history.from, history.to, timeLabels) : { times: [], format: "" }

  signal pointedAt(int slot)

  function yOf(value) { return plotHeight * (1 - (value - axis.low) / (axis.high - axis.low)) }
  function xOf(time) { return plotWidth * (time - history.from) / Math.max(1, history.to - history.from) }

  implicitHeight: heading.implicitHeight + (history ? Style.space(8) + plotHeight + Style.space(4) + timeRow.height : 0)

  component Label: Text {
    textFormat: Text.PlainText
    color: root.ink
    opacity: 0.6
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  Item {
    id: heading
    width: parent.width
    implicitHeight: valueText.implicitHeight

    Text {
      textFormat: Text.PlainText
      anchors.left: parent.left
      text: root.label
      color: root.ink
      opacity: 0.7
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    Text {
      id: valueText
      textFormat: Text.PlainText
      anchors.right: parent.right
      text: root.value
      color: root.ink
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
  }

  Item {
    id: plot
    visible: root.history !== null
    x: root.width - width
    y: heading.height + Style.space(8)
    width: root.plotWidth
    height: root.plotHeight

    Repeater {
      model: root.drawn ? Charts.axisTicks(root.axis) : []

      Item {
        id: tick
        required property real modelData
        y: Math.round(root.yOf(modelData))

        Rectangle {
          width: root.plotWidth
          height: 1
          color: root.ink
          opacity: root.metric === "power" && tick.modelData === 0 ? 0.35 : 0.12
        }
        Label {
          x: -width - Style.space(6)
          y: -height / 2
          text: Commons.I18n.formatNumber(Math.abs(tick.modelData))
        }
      }
    }

    Canvas {
      id: canvas
      anchors.fill: parent

      readonly property var look: [root.history, root.axis, root.colors, root.ink, root.metric]
      onLookChanged: requestPaint()

      onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        if (!root.drawn) return
        if (root.metric === "power") paintPower(ctx)
        else paintLine(ctx)
      }

      readonly property real slotWidth: root.history ? width / root.history.slots : 1

      // Bars from zero: charging upwards, running down downwards. Solid up to
      // the mean, and light up to the highest.
      function paintPower(ctx) {
        const zero = root.yOf(0)
        ;[2, 1, 0].forEach(group => {
          ctx.fillStyle = root.colors[group]
          ;[["high", 0.4], ["mean", 1]].forEach(([which, opacity]) => {
            ctx.globalAlpha = opacity
            // One path, or the seams between bars would show.
            ctx.beginPath()
            for (const row of root.rows) {
              if (!row.power[group]) continue
              // A reading of zero still shows, unlike a gap.
              const height = Math.max(1.5, Math.abs(zero - root.yOf(row.power[group][which])))
              ctx.rect(row.slot * slotWidth, group === 1 ? zero : zero - height, slotWidth, height)
            }
            ctx.fill()
          })
        })
      }

      // A line through the means, over a light band from lowest to highest. It
      // stops at every gap.
      function paintLine(ctx) {
        const level = root.metric === "level"
        const middle = row => (row.slot + 0.5) * slotWidth
        const groups = level ? [2, 1, 0] : [2]
        const color = group => level ? root.colors[group] : root.ink
        const mine = (row, group) => !level || row.doing === group + 1

        for (const group of groups) {
          ctx.fillStyle = color(group)
          ctx.globalAlpha = 0.35
          ctx.beginPath()
          for (const row of root.rows) {
            if (!mine(row, group)) continue
            const top = root.yOf(row[root.metric].high)
            ctx.rect(row.slot * slotWidth, top, slotWidth, root.yOf(row[root.metric].low) - top)
          }
          ctx.fill()
          // Charging is shaded down to the axis too, so colour is not all that tells it.
          if (level && group === 0) {
            ctx.globalAlpha = 0.18
            ctx.beginPath()
            for (const row of root.rows) {
              if (mine(row, group)) ctx.rect(row.slot * slotWidth, root.yOf(row.level.low), slotWidth, height - root.yOf(row.level.low))
            }
            ctx.fill()
          }
        }

        ctx.globalAlpha = 1
        ctx.lineWidth = 2
        ctx.lineCap = "round"
        ctx.lineJoin = "round"
        for (const group of groups) {
          ctx.strokeStyle = color(group)
          ctx.beginPath()
          root.rows.forEach((row, i) => {
            if (!mine(row, group)) return
            const before = root.rows[i - 1]
            const x = middle(row), y = root.yOf(row[root.metric].mean)
            if (Charts.joined(before, row)) {
              ctx.moveTo(middle(before), root.yOf(before[root.metric].mean))
              ctx.lineTo(x, y)
            } else {
              // A sample on its own is a dot.
              ctx.moveTo(x - 0.1, y)
              ctx.lineTo(x + 0.1, y)
            }
          })
          ctx.stroke()
        }
      }
    }

    Rectangle {
      visible: root.drawn && root.pointed >= 0
      x: Math.round((root.pointed + 0.5) * canvas.slotWidth)
      width: 1
      height: parent.height
      color: root.ink
      opacity: 0.5
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.drawn
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      onPositionChanged: mouse => root.pointedAt(Math.max(0, Math.min(root.history.slots - 1, Math.floor(mouse.x / canvas.slotWidth))))
      onExited: root.pointedAt(-1)
    }
  }

  Item {
    id: timeRow
    visible: root.history !== null
    x: plot.x
    y: plot.y + plot.height + Style.space(4)
    width: plot.width
    height: Style.font.caption + Style.space(3)

    Repeater {
      model: root.times.times

      Label {
        id: timeLabel
        required property real modelData
        readonly property real middle: root.drawn ? root.xOf(modelData) : 0
        // One cut off by the edge is left out: it would seem to name another time.
        visible: middle >= width / 2 - Style.space(8) && middle <= root.plotWidth - width / 2 + 1
        x: middle - width / 2
        text: new Date(modelData * 1000).toLocaleString(Qt.locale(Commons.I18n.formatLocale), root.times.format)
      }
    }
  }
}
