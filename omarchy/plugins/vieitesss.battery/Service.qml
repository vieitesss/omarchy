import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Reads the battery and records a sample a minute. Changes nothing by itself: the
// charge limit is Omarchy's, and changes here only when the user presses the
// panel's button. One instance serves the widget on every monitor.
Scope {
  id: root

  property real level: 0
  property int deviceState: 0
  property real watts: 0
  property real health: 0
  property int cycles: 0
  property real energy: 0
  property real energyFull: 0
  // UPower's estimate of the time left on battery, or 0 while it has none.
  property int secondsLeft: 0
  property bool onBattery: false
  // Omarchy's charge limit: on, off, or once while it charges to 100% a single time.
  // Or unsupported, when Omarchy finds no limit it can control. One may still apply.
  property string limit: "off"
  readonly property bool limitActive: limit === "on" || limit === "once"
  readonly property bool longLife: limit === "on"

  property bool ready: false
  property bool readFailed: false
  property bool recordFailed: false
  // When the oldest recorded sample was taken, in milliseconds, or 0 while unknown.
  property double recordingSince: 0

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/vieitesss.battery"

  property bool refreshQueued: false
  // Not a property: running announces its change only once the process has
  // started, so a binding would still say idle right after a reading is asked for.
  function busy() { return reader.running || refreshQueued }
  function recording() { return recorder.running }

  // UPower's numbers for the battery's State.
  readonly property int stateCharging: 1
  readonly property int stateFull: 4
  readonly property int stateWaiting: 5

  readonly property string status: {
    if (onBattery) return "battery"
    if (deviceState === stateCharging) return "charging"
    // UPower can say it waits for half a minute after a once has begun to charge,
    // or that a battery below 100% is full.
    if (limit === "once" && (deviceState === stateWaiting || deviceState === stateFull) && level < 100) return "charging"
    // A battery held below 100% can report full too.
    if (longLife && level < 100) return "held"
    return deviceState === stateFull ? "full" : "idle"
  }

  property int readingInterval: 30000
  // Seconds a read or a write may run.
  property real timeLimit: 5

  // The command, stopped at the time limit. KILL reaches a child that ignores a
  // polite stop.
  function bounded(command, seconds) { return ["timeout", "-s", "KILL", String(seconds || timeLimit)].concat(command) }

  function script(name) { return Qt.resolvedUrl(name).toString().replace(/^file:\/\//, "") }

  // One asked for during a reading waits for it, and then takes a new one.
  function refresh() {
    refreshQueued = reader.running
    if (!refreshQueued) reader.running = true
  }

  // Without a reading that worked, nobody knows whether a press would do anything,
  // nor whether the charger is in. A limit left off can be put back even so: that
  // press only ever turns it on, which does no harm on battery.
  readonly property bool canChangeLimit: ready && (readFailed ? leftOff : !onBattery && (leftOff || limitActive))
  // A press failed, and no reading since has said that the limit is on or once.
  // It may be off by our doing, so the button stays to put it back.
  property bool leftOff: false
  // What a press asks Omarchy for: once, or on to hold at the limit again.
  readonly property string nextLimit: limit === "on" && !leftOff ? "once" : "on"
  // The user's press: "command" while Omarchy's command runs, then "reading"
  // until a reading taken after it ends.
  property string change: ""
  readonly property bool changing: change !== ""
  property bool changeFailed: false
  // Longer than a reading's, as once stopped halfway leaves the limit off.
  property real changeTimeLimit: 10

  // Charges to 100% once, or ends that and holds at the limit again. Only for the
  // user's press of the panel's button. Omarchy ends a once by itself at 100% or
  // on unplugging.
  function changeLimit() {
    if (changing || !canChangeLimit) return
    change = "command"
    changeFailed = false
    changer.command = bounded(["omarchy-battery-limit", nextLimit], changeTimeLimit)
    changer.running = true
  }

  function take(text) {
    try {
      const values = text.trim().split("\n").map(line => JSON.parse(line).data)
      if (values.length !== 10) throw new Error("expected 10 values, got " + values.length)
      if (typeof values[0] !== "number" || values[0] < 0 || values[0] > 100) throw new Error("impossible level: " + values[0])
      if (!["on", "off", "once", "unsupported"].includes(values[9])) throw new Error("unusable charge limit: " + values[9])
      level = values[0]
      deviceState = values[1]
      watts = values[2]
      health = values[3]
      cycles = values[4]
      energy = values[5]
      energyFull = values[6]
      secondsLeft = values[7]
      onBattery = values[8]
      limit = values[9]
      // With another reading waiting, this one can be from before the press ended.
      if (limitActive && !refreshQueued) leftOff = false
      ready = true
      readFailed = false
    } catch (e) {
      console.warn("battery reading failed: " + e.message)
      readFailed = true
      return
    }
    record()
  }

  // The clock, in milliseconds. Tests set their own.
  property var clock: Date.now
  property int recordedMinute: -1

  // Hands the latest reading to record.sh, once per minute of the clock, in a
  // process of its own, so a write that is slow or fails never delays a reading.
  // The lock keeps it from running beside one that an earlier shell left running:
  // everything it starts holds the lock too. The time limit is inside the lock,
  // so it outlives a restart.
  function record() {
    const now = clock()
    const minute = Math.floor(now / 60000)
    if (minute === recordedMinute) return
    if (recorder.running) {
      recordFailed = true
      return
    }
    recordedMinute = minute
    // Right after a forced discharge the power can read about 1,100 W.
    const power = watts <= 200 ? watts : null
    const sample = [Math.floor(now / 1000), level, energy, power, deviceState, onBattery ? 0 : 1, energyFull, cycles, longLife ? 1 : 0]
    recorder.command = ["flock", "-w", String(timeLimit * 1.5), Quickshell.env("XDG_RUNTIME_DIR") + "/vieitesss.battery.history.lock"]
      .concat(bounded([script("record.sh"), stateDir + "/history", sample.map(shortest).join(",")]))
    recorder.running = true
  }

  // At most two decimals, and no zeros at the end.
  function shortest(value) { return value === null ? "" : String(Number(value.toFixed(2))) }

  Component.onCompleted: refresh()

  Process {
    id: reader
    command: root.bounded([root.script("read.sh")])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.take(text) }
    // Deferred: a process still reports running while it signals its exit.
    onExited: {
      if (root.refreshQueued) Qt.callLater(root.refresh)
      else if (root.change === "reading") root.change = ""
    }
  }

  Process {
    id: changer
    onExited: function(exitCode) {
      root.changeFailed = exitCode !== 0
      root.leftOff = root.changeFailed
      root.change = "reading"
      root.refresh()
    }
  }

  Process {
    id: recorder
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.recordingSince = Number(text) * 1000 || root.recordingSince }
    onExited: function(exitCode) { root.recordFailed = exitCode !== 0 }
  }

  Timer {
    interval: root.readingInterval
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // Plugging and unplugging shows at once instead of at the next reading.
  Connections {
    target: UPower
    function onOnBatteryChanged() { root.refresh() }
  }
}
