import QtQuick
import Quickshell

// Drives the plugin's real BarWidget.qml and its panel on the made-up history of
// tests/battery-charts.test.sh. Prints one ok / not ok line per check, and saves
// pictures of the panel when PICTURES says where.
ShellRoot {
  id: root

  readonly property string work: Quickshell.env("WORK")
  readonly property string pictures: Quickshell.env("PICTURES") || ""
  readonly property real now: Number(Quickshell.env("NOW"))
  property var widget: null
  property var steps: []
  property double deadline: 0

  readonly property var panel: widget ? Array.from(widget.children).find(child => child.objectName === "panel") : null
  readonly property var content: panel ? panel.loadedContent : null
  readonly property var history: content ? content.history : null

  function check(description, actual, expected) {
    const same = JSON.stringify(actual) === JSON.stringify(expected)
    console.log((same ? "ok - " : "not ok - ") + description
      + (same ? "" : " (got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected) + ")"))
  }

  QtObject {
    id: service
    property string stateDir: root.work + "/state"
    property bool ready: true
    property string status: "held"
    property real level: 95
    property real watts: 0
    property real health: 95.7
    property int cycles: 670
    property bool readFailed: false
    property bool recordFailed: false
    property double recordingSince: 1767571200000
    property int refreshes: 0
    function refresh() { refreshes++ }
  }

  FloatingWindow {
    implicitWidth: 700
    implicitHeight: 900
    Item { id: stage; anchors.fill: parent }
  }

  // The panel at the made-up time, closed and opened again.
  function open(stateDir) {
    if (widget) widget.destroy()
    service.stateDir = work + "/" + stateDir
    const component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - widget loads: " + component.errorString())
      Qt.exit(1)
      return
    }
    widget = component.createObject(stage, { service: service })
    widget.open()
    history.clock = () => now * 1000
  }

  function settled() { return history !== null && history.current && !history.reading() }
  function step(act, checks, until) { steps.push({ act: act, checks: checks, until: until || settled }) }

  function press(...keys) {
    for (const key of keys) {
      if (key === "enter") content.activateRequested(0)
      else if (key === "escape") content.closeRequested()
      else content.moveRequested(...({ left: [-1, 0], right: [1, 0], up: [0, -1], down: [0, 1] })[key])
    }
  }

  // A picture, once the panel has been drawn again.
  property int saving: 0
  Timer {
    id: drawn
    property string name
    interval: 300
    onTriggered: root.panel.grabToImage(image => { image.saveToFile(root.pictures + "-" + name + ".png"); root.saving-- })
  }
  function picture(name) {
    if (pictures === "") return
    step(() => { saving++; drawn.name = name; drawn.start() }, () => {}, () => saving === 0)
  }

  Timer {
    id: pump
    property var pending: null
    interval: 10
    repeat: true
    running: true
    onTriggered: {
      if (pending) {
        if (!pending.until()) {
          if (Date.now() < root.deadline) return
          console.log("not ok - the panel settled in time")
          Qt.exit(1)
          return
        }
        pending.checks()
        pending = null
      }
      if (root.steps.length === 0) {
        console.log("driver finished")
        Qt.exit(0)
        return
      }
      pending = root.steps.shift()
      root.deadline = Date.now() + 10000
      pending.act()
    }
  }

  // The items of the panel for which `wanted` holds.
  function find(wanted, item) {
    return Array.from((item || content).children).reduce((all, child) => all.concat(find(wanted, child)), wanted(item || content) ? [item || content] : [])
  }
  function chart(metric) { return find(item => item.metric === metric)[0] }

  // Seconds from the start and the end of the range to the samples nearest to them.
  function edges() {
    const rows = history.result.rows
    return [rows[0].first - history.result.from, history.result.to - rows[rows.length - 1].last]
  }
  function days() { return (history.result.to - history.result.from) / 86400 }

  Component.onCompleted: {
    step(() => open("state"), () => {
      check("the panel opens on the last day", [history.range, days(), history.result.to], ["day", 1, now])
      check("opening it asks for a reading", service.refreshes, 1)
      check("the day has its samples up to now", edges()[1], 0)
      check("the day is thinned to the width of a chart", history.result.slots > 300 && history.result.rows.length <= history.result.slots, true)
      const rows = history.result.rows
      check("the night is a gap", rows.some((row, i) => i > 0 && row.first - rows[i - 1].last > 8 * 3600), true)
      check("charging and running down are told apart", [1, 2, 3].every(doing => rows.some(row => row.doing === doing)), true)
      check("there is nothing to say about the history", content.historyMessage, "")
    })
    picture("day")

    // By keyboard.
    step(() => press("down", "down", "left", "left", "left"), () => {
      check("the keys point at a time", content.pointedRow !== null && content.pointed < history.result.slots - 1, true)
    })
    picture("day-pointed")
    step(() => { press("up", "right") }, () => {
      check("leaving the charts points at nothing", content.pointed, -1)
      check("moving over a range does not pick it", history.range, "day")
    })
    step(() => press("enter"), () => {
      check("the week is read", [history.range, days()], ["week", 7])
      check("the week has several days", new Set(history.result.rows.map(row => Math.floor(row.first / 86400))).size >= 7, true)
    })
    picture("week")
    step(() => press("right", "enter"), () => {
      check("the month is read", [history.range, days()], ["month", 30])
      check("the month spans both kinds of file", history.result.rows[0].first < Date.UTC(2026, 11, 1) / 1000, true)
    })
    picture("month")
    step(() => press("right", "enter"), () => {
      check("everything is read, from the oldest sample to now", [history.range, edges()], ["all", [0, 0]])
      check("everything is longer than a month", days() > 38, true)
    })
    picture("everything")
    step(() => press("down", "down", "enter"), () => check("the charts are the last stop for the keys", [content.cursor, history.range], ["charts", "all"]))
    step(() => press("up", "up", "left", "enter", "left", "enter", "left", "enter"), () => {
      check("of ranges picked in a row, the last one is shown", [history.range, history.resultRange, days()], ["day", "day", 1])
    })

    // Closed.
    step(() => { content.pointed = 5; press("escape") }, () => {
      check("the panel closes", widget.opened, false)
    }, () => !history.reading())
    let waited = 0
    step(() => { history.range = "week"; waited = Date.now() + 200 }, () => {
      check("nothing is read while it is closed", [history.reading(), history.resultRange], [false, "day"])
    }, () => Date.now() > waited)

    // Two hours of samples, none missing.
    step(() => open("young-panel"), () => {})
    step(() => { history.range = "all" }, () => {
      const blank = Array.from({ length: history.result.slots }, (_, slot) => slot).filter(slot => {
        content.pointed = slot
        return content.pointedRow === null
      })
      content.pointed = -1
      check("a short history without gaps shows none", [history.result.slots > 50, blank], [true, []])
    })
    picture("everything-two-hours")

    // Eight hundred days.
    step(() => open("years"), () => {})
    step(() => { history.range = "all" }, () => {
      content.pointed = 0
      check("over a year of history, the time pointed at has its year", find(item => /\d:\d\d$/.test(item.text || "")).map(item => item.text), ["22 Oct 2024 21:07"])
      check("a slot with charging and running down says which power is which", chart("power").value, "Charging 45.0 W · On battery 12.5 W")
    })
    picture("everything-years-pointed")

    // Nothing to draw.
    const messages = {}
    step(() => open("none"), () => {
      check("no history is said", content.historyMessage !== "" && !content.charted && content.shown === null, true)
      messages.none = content.historyMessage
      press("down", "down")
      check("without charts the keys stay on the ranges", content.cursor, "range")
    })
    picture("no-history")
    step(() => open("new"), () => {
      check("little history is said, in other words", content.historyMessage !== "" && content.historyMessage !== messages.none && content.shown === null, true)
      check("little history is not called none", history.result.rows.length > 0, true)
    })
    step(() => open("unreadable"), () => {
      check("history that cannot be read is said", [history.failed, content.historyMessage !== ""], [true, true])
    }, () => history !== null && history.failed && !history.reading())
  }
}
