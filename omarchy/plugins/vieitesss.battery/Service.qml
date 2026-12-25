import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "HoldRule.js" as HoldRule

// Reads the battery and holds it between 90% and 95% by switching Long Life
// through Omarchy's charge limit command. One instance serves the widget on
// every monitor, so each change is sent once.
Scope {
  id: root

  property real level: 0
  property int deviceState: 0
  property real watts: 0
  property real health: 0
  property int cycles: 0
  property bool onBattery: false
  property bool longLife: false
  // Omarchy is charging to 100% a single time.
  property bool once: false

  property bool ready: false
  property bool readFailed: false
  property bool switchFailed: false
  property bool saveFailed: false

  // "on", "off", or one of three for switched off while Long Life is not off yet:
  // "releasing" until the first reading, which finds out whether Omarchy was
  // charging to 100% at the switch-off. If it was, "releasing-once" ends that too.
  // If not, "releasing-limit" leaves alone one the user starts later.
  // Saved, so a release that failed is still retried after a restart. Anything
  // else means on, so a first start holds.
  property string mode: ["off", "releasing", "releasing-once", "releasing-limit"].includes(holdFile.text().trim())
    ? holdFile.text().trim() : "on"
  readonly property bool hold: mode === "on"
  readonly property bool releasing: mode.startsWith("releasing")

  // A battery held below 100% reports full too, and still does for a moment after
  // a full charge starts. So below 100% it only counts once it has lasted.
  readonly property bool full: deviceState === stateFull
  property bool fullSettled: false
  property int fullWait: 300000
  readonly property bool paused: hold && HoldRule.pausedForFullCharge(root)

  property bool refreshQueued: false
  // Not a property: running announces its change only once the process has
  // started, so a binding would still say idle right after a reading is asked for.
  function busy() { return reader.running || switcher.running || refreshQueued }

  // UPower's numbers for the battery's State.
  readonly property int stateCharging: 1
  readonly property int stateFull: 4

  readonly property string status: {
    if (onBattery) return "battery"
    if (deviceState === stateCharging) return "charging"
    if (longLife && level < 100) return "held"
    return full ? "full" : "idle"
  }

  property int readingInterval: 30000
  // Seconds a read or a switch may run. With each one's wait for the lock, a read
  // and a switch together still end within one readingInterval.
  property real timeLimit: 5

  // The command, stopped at the time limit and never at the same time as another
  // one, not even one that an earlier shell left running: everything it starts
  // holds the lock too. The limit is inside the lock, so it outlives a restart.
  // KILL reaches a child that ignores a polite stop and would keep the lock.
  function bounded(command) {
    const lock = Quickshell.env("XDG_RUNTIME_DIR") + "/vieitesss.battery.lock"
    return ["flock", "-w", String(timeLimit * 1.5), lock,
      "timeout", "-s", "KILL", String(timeLimit)].concat(command)
  }

  // Never overlaps a read or a switch: a reading taken before a switch would
  // undo it.
  function refresh() {
    refreshQueued = reader.running || switcher.running
    if (!refreshQueued) reader.running = true
  }

  function setHold(on) {
    setMode(on ? "on" : "releasing")
    refresh()
  }

  function setMode(next) {
    mode = next
    holdFile.setText(next + "\n")
  }

  // Settles what a switch-off has to end, from the latest reading.
  function settleRelease() {
    if (mode === "releasing") setMode(once ? "releasing-once" : "releasing-limit")
  }

  function take(text) {
    try {
      const values = text.trim().split("\n").map(line => JSON.parse(line).data)
      if (values.length !== 7) throw new Error("expected 7 values, got " + values.length)
      if (typeof values[0] !== "number" || values[0] < 0 || values[0] > 100) throw new Error("impossible level: " + values[0])
      const limit = values[6]
      if (!["on", "off", "once"].includes(limit)) throw new Error("unusable charge limit: " + limit)
      level = values[0]
      deviceState = values[1]
      watts = values[2]
      health = values[3]
      cycles = values[4]
      onBattery = values[5]
      longLife = limit === "on"
      once = limit === "once"
      ready = true
      readFailed = false
    } catch (e) {
      console.warn("battery reading failed: " + e.message)
      readFailed = true
      // Before a first reading there is nothing to go by yet.
      if (ready) settleRelease()
      return
    }
    settleRelease()
    act()
  }

  // Sends at most one call per reading, so a failed one waits for the next.
  function act() {
    if (releasing) {
      // Ending a full charge too, or Omarchy would turn Long Life on after it.
      if (longLife || (once && mode === "releasing-once")) return switchLongLife(false)
      setMode("off")
    } else if (mode === "on") {
      const wanted = HoldRule.wantedLongLife(root)
      if (wanted !== longLife) return switchLongLife(wanted)
    }
    switchFailed = false
  }

  function switchLongLife(on) {
    switcher.wanted = on
    switcher.command = bounded(["omarchy-battery-limit", on ? "on" : "off"])
    switcher.running = true
  }

  function switched(succeeded) {
    switchFailed = !succeeded
    if (!succeeded) return
    longLife = switcher.wanted
    once = false
    if (releasing && !longLife) setMode("off")
  }

  // Deferred: a process still reports running while it signals its exit.
  function runQueued() {
    if (refreshQueued) Qt.callLater(refresh)
  }

  Component.onCompleted: refresh()

  FileView {
    id: holdFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/vieitesss.battery/hold"
    blockLoading: true
    blockWrites: true
    atomicWrites: true
    printErrors: false
    onSaved: root.saveFailed = false
    onSaveFailed: root.saveFailed = true
  }

  Process {
    id: reader
    command: root.bounded([Qt.resolvedUrl("read.sh").toString().replace(/^file:\/\//, "")])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.take(text) }
    onExited: root.runQueued()
  }

  Process {
    id: switcher
    property bool wanted: false
    onExited: function(exitCode) {
      root.switched(exitCode === 0)
      root.runQueued()
    }
  }

  Timer {
    interval: root.readingInterval
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Timer {
    interval: root.fullWait
    running: root.once && root.full
    repeat: true
    onRunningChanged: root.fullSettled = false
    onTriggered: {
      root.fullSettled = true
      root.refresh()
    }
  }

  // Plugging and unplugging shows at once instead of at the next reading.
  Connections {
    target: UPower
    function onOnBatteryChanged() { root.refresh() }
  }
}
