import QtQuick
import Quickshell
import Quickshell.Io

// Drives the plugin's real Service.qml against the fakes that
// tests/battery.test.sh puts on PATH, and prints one ok / not ok line per check.
ShellRoot {
  id: root

  readonly property string fakeDir: Quickshell.env("FAKE_DIR")
  property var service: null
  property var steps: []
  property double deadline: 0

  FileView { id: readingFile; path: root.fakeDir + "/reading"; blockWrites: true; atomicWrites: true; printErrors: false }

  function check(description, actual, expected) {
    var same = JSON.stringify(actual) === JSON.stringify(expected)
    console.log((same ? "ok - " : "not ok - ") + description
      + (same ? "" : " (got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected) + ")"))
  }

  // What the fake busctl answers, in the order the service asks.
  function battery(values) {
    var v = Object.assign({ level: 80, state: 1, watts: 7.049, health: 95.7, cycles: 274, longLife: false, onBattery: false }, values)
    readingFile.setText([["d", v.level], ["u", v.state], ["d", v.watts], ["d", v.health], ["i", v.cycles], ["b", v.longLife], ["b", v.onBattery]]
      .map(p => JSON.stringify({ type: p[0], data: p[1] })).join("\n") + "\n")
  }

  function start() {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/Service.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - service loads: " + component.errorString())
      Qt.exit(1)
      return
    }
    service = component.createObject(root)
  }

  function restart() {
    service.destroy()
    start()
  }

  // Each step acts, then its checks run once the service is idle again.
  function step(act, checks) { steps.push({ act: act, checks: checks }) }

  Timer {
    id: pump
    property var pending: null
    interval: 10
    repeat: true
    running: true
    onTriggered: {
      if (pending) {
        if (root.service.busy || !root.service.ready) {
          if (Date.now() < root.deadline) return
          console.log("not ok - service settled in time")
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
      root.deadline = Date.now() + 5000
      pending.act()
    }
  }

  Component.onCompleted: {
    step(() => { battery({ level: 81 }); start() }, () => {
      check("first start holds by default", service.hold, true)
      check("level is read", service.level, 81)
      check("watts are read", service.watts, 7.049)
      check("health is read", service.health, 95.7)
      check("cycles are read", service.cycles, 274)
      check("charging status", service.status, "charging")
    })
    step(() => { battery({ level: 93, state: 5, longLife: true }); service.refresh() }, () => check("held status", service.status, "held"))
    step(() => { battery({ state: 2, onBattery: true, longLife: true }); service.refresh() }, () => check("on battery status", service.status, "battery"))
    step(() => { battery({ level: 100, state: 4 }); service.refresh() }, () => check("full status", service.status, "full"))
    step(() => { battery({ level: 85, state: 5 }); service.refresh() }, () => check("not charging status", service.status, "idle"))
    step(() => { readingFile.setText("garbage\n"); service.refresh() }, () => {
      check("a bad reading is reported", service.readFailed, true)
      check("a bad reading keeps the last level", service.level, 85)
    })
    step(() => { battery({ level: 86 }); service.refresh() }, () => check("a good reading clears the report", service.readFailed, false))
    step(() => { service.setHold(false); restart() }, () => check("the switch stays off after a restart", service.hold, false))
    step(() => { service.setHold(true); restart() }, () => check("the switch stays on after a restart", service.hold, true))
  }
}
