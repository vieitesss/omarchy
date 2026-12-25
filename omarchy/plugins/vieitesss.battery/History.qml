import QtQuick
import Quickshell
import Quickshell.Io
import "Charts.js" as Charts

// Reads the recorded history for the charts, thinned to what they can show, in
// a process of its own while `active`. Shares no process or lock with
// Service.qml, so a read that is slow or hangs delays neither reading nor recording.
Scope {
  id: root

  required property string folder
  property bool active: false
  // "day", "week", "month" or "all".
  property string range: "day"
  // The most slots of time the charts can show side by side.
  property int slots: 0

  // The latest history read, as Charts.parse() gives it, or null.
  property var result: null
  // The range of `result`; another than `range` while that one is being read.
  property string resultRange: ""
  property bool failed: false
  readonly property bool current: result !== null && resultRange === range

  // Seconds a read may run.
  property real timeLimit: 5
  // Milliseconds between readings while active: a new sample only shows once the
  // charts have moved on by a slot. Tests set their own.
  property int interval: result && result.slots > 0
    ? Math.min(3600, Math.max(60, (result.to - result.from) / result.slots)) * 1000 : 60000
  // The clock, in milliseconds. Tests set their own.
  property var clock: Date.now

  readonly property var seconds: ({ day: 86400, week: 7 * 86400, month: 30 * 86400, all: 0 })

  // Reads are numbered, so one that was overtaken is known when it ends.
  property int asked: 0
  function reading() { return reader.busy || (active && slots > 0 && reader.number !== asked) }

  onActiveChanged: read()
  onRangeChanged: read()
  onSlotsChanged: read()

  // Stops a read under way, then starts one if it is still wanted. Deferred, so
  // that changes made together are one read, with all of them.
  function read() {
    asked++
    if (reader.busy) reader.running = false
    else Qt.callLater(start)
  }

  function start() {
    if (reader.busy || !active || slots <= 0) return
    const now = Math.floor(clock() / 1000)
    reader.number = asked
    reader.range = range
    reader.command = ["timeout", "-s", "KILL", String(timeLimit), Qt.resolvedUrl("thin.sh").toString().replace(/^file:\/\//, ""),
      folder, String(range === "all" ? 0 : now - seconds[range]), String(now), String(slots)]
    reader.exited = reader.printed = false
    reader.busy = true
    reader.running = true
  }

  function take(text) {
    if (reader.number !== asked) return
    result = Charts.parse(text)
    resultRange = reader.range
    failed = result === null
  }

  // The exit and the end of the output come in either order.
  function ended() {
    if (!reader.exited || !reader.printed) return
    reader.busy = false
    // Deferred: a process still reports running while it signals its exit.
    if (reader.number !== asked) Qt.callLater(start)
  }

  Process {
    id: reader
    property int number: 0
    property string range: ""
    property bool busy: false
    property bool exited: false
    property bool printed: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.take(text)
        reader.printed = true
        root.ended()
      }
    }
    onExited: {
      reader.exited = true
      root.ended()
    }
  }

  Timer {
    interval: root.interval
    running: root.active
    repeat: true
    onTriggered: if (!root.reading()) root.read()
  }
}
