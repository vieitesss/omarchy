import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons as Commons
import qs.Ui

// Drives the plugin's real Service.qml against the fakes that
// tests/battery.test.sh puts on PATH, and prints one ok / not ok line per check.
ShellRoot {
  id: root

  readonly property string fakeDir: Quickshell.env("FAKE_DIR")
  property var service: null
  property var steps: []
  property double deadline: 0

  FileView { id: readingFile; path: root.fakeDir + "/reading"; blockWrites: true; blockAllReads: true; printErrors: false }

  FileView { id: limitFile; path: root.fakeDir + "/limit"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: hangFile; path: root.fakeDir + "/hang"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: callsFile; path: root.fakeDir + "/limit-calls"; blockAllReads: true; printErrors: false }
  FileView { id: hungFile; path: root.fakeDir + "/hung"; blockWrites: true; blockAllReads: true; printErrors: false }

  // Whether a command has begun to hang since hungFile was emptied.
  function hung() {
    hungFile.reload()
    return hungFile.text() !== ""
  }

  function check(description, actual, expected) {
    var same = JSON.stringify(actual) === JSON.stringify(expected)
    console.log((same ? "ok - " : "not ok - ") + description
      + (same ? "" : " (got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected) + ")"))
  }

  // FileView skips writing text it believes is there already, so look first.
  function write(file, text) {
    file.reload()
    file.text()
    file.setText(text)
  }

  // What the fakes answer: busctl in the order the service asks, and Omarchy's
  // charge limit as on, off or once.
  function battery(values) {
    var v = Object.assign({ level: 80, state: 1, watts: 7.049, health: 95.7, cycles: 274, energy: 53.599999999999994, energyFull: 66.99, secondsLeft: 0, limit: "off", onBattery: false }, values)
    write(limitFile, v.limit)
    write(readingFile, [["d", v.level], ["u", v.state], ["d", v.watts], ["d", v.health], ["i", v.cycles], ["d", v.energy], ["d", v.energyFull], ["x", v.secondsLeft], ["b", v.onBattery]]
      .map(p => JSON.stringify({ type: p[0], data: p[1] })).join("\n") + "\n")
  }

  function start(options, dir) {
    var component = Qt.createComponent("file://" + (dir || Quickshell.env("PLUGIN_DIR")) + "/Service.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - service loads: " + component.errorString())
      Qt.exit(1)
      return
    }
    service = component.createObject(root, options || {})
  }

  function restart(options, dir) {
    service.destroy()
    start(options, dir)
  }

  // The bar widget on a service, the real one or a made-up one.
  Item { id: stage }
  function widgetOn(service, bar) {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
    if (component.status !== Component.Ready) console.log("not ok - widget loads: " + component.errorString())
    return component.createObject(stage, { service: service, bar: bar || null })
  }
  function widget(values, bar) {
    return widgetOn(Object.assign({
      ready: true, status: "idle", level: 80, watts: 0, health: 95, cycles: 1,
      readFailed: false, recordingSince: 0, recordFailed: false, refresh: () => {}
    }, values), bar)
  }
  // The real panel, opened on the real service.
  property var panel: null
  function openPanel() {
    const shown = widgetOn(service)
    shown.open()
    return shown
  }
  function contentOf(widget) { return Array.from(widget.children).find(child => child.objectName === "panel").loadedContent }
  function named(name, item) {
    if (item.objectName === name) return item
    for (const child of Array.from(item.children)) {
      const found = named(name, child)
      if (found) return found
    }
    return null
  }
  // The text of a named item of the panel, or null while it is hidden.
  function shownIn(widget, name) {
    const item = named(name, contentOf(widget))
    return item && item.visible ? item.text : null
  }
  function press() { named("limitButton", contentOf(panel)).clicked() }
  // Omarchy's key handler asks for this again and again while the key is held.
  function pressEnter() { contentOf(panel).activateRequested(0) }
  // Up from wherever the keys are: the button is the first stop.
  function toButton() { for (let i = 0; i < 3; i++) contentOf(panel).moveRequested(0, -1) }
  // Every change of the charge limit asked for so far, by its command.
  function changes() {
    callsFile.reload()
    return callsFile.text().trim().split("\n").filter(call => call !== "status").join(" ")
  }
  function changed() { return !service.changing && idle() }

  // What the bar shows, in order: the glyphs, then the percentage. Glyphs are
  // measured by an OpticalGlyph, which holds a Text of its own.
  function drawnItems(item) {
    if (!item.visible) return []
    if (item.text !== undefined && (item.paintedSize !== undefined || item.font !== undefined)) return item.text === "" ? [] : [item]
    return Array.from(item.children).reduce((all, child) => all.concat(drawnItems(child)), [])
  }
  function drawn(item) { return drawnItems(item).map(shown => shown.text) }
  function bar(status, level) {
    const shown = widget({ status: status, level: level })
    const texts = drawn(shown.children[0])
    shown.destroy()
    return texts.join(" ")
  }

  // What the widget needs of a bar: one on the left or right edge, one at the top.
  component FakeBar: QtObject {
    property bool vertical: false
    property int barSize: vertical ? 28 : Commons.Style.bar.sizeHorizontal
    property string fontFamily: "monospace"
    property color barForeground: "white"
    property color urgent: "red"
    property var shell: null
    property bool foregroundAnimationEnabled: true
    function hideTooltip(item) {}
  }
  FakeBar { id: sideBar; vertical: true }
  FakeBar { id: topBar }
  // A label of the bar's own, as its other widgets have.
  Component { id: plainLabel; WidgetButton { text: "80%"; height: implicitHeight } }

  // Where the last text of an item is written, from the top of the item.
  function baseline(item) {
    const text = drawnItems(item).pop()
    return text.mapToItem(item, 0, text.baselineOffset).y
  }

  function idle() { return service.ready && !service.busy() }

  // The service's clock while history is tested, in Unix seconds.
  property int now: 0
  // 2026-01-31 23:58:00 UTC, two minutes before February.
  readonly property int january: 1769903880
  readonly property string header: "time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life"

  FileView { id: monthFile; blockAllReads: true; printErrors: false }
  function history(month) {
    monthFile.path = Quickshell.env("HOME") + "/.local/state/vieitesss.battery/history/" + month + ".csv"
    monthFile.reload()
    return monthFile.text().trim().split("\n")
  }
  function recorded() { return idle() && !service.recording() }

  // The charts' reader, on the history of the service.
  property var charts: null
  function readCharts(options) {
    if (charts) charts.destroy()
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/History.qml")
    if (component.status !== Component.Ready) console.log("not ok - the charts' reader loads: " + component.errorString())
    var to = now * 1000
    charts = component.createObject(root, Object.assign({ folder: service.stateDir + "/history", slots: 100, clock: () => to, active: true }, options))
  }

  // Each step acts, then its checks run once until() holds: by default, once
  // the service is idle again.
  function step(act, checks, until) { steps.push({ act: act, checks: checks, until: until || idle }) }

  Process { id: chmod }
  function setStateDirMode(mode, folder) {
    chmod.command = ["chmod", mode, Quickshell.env("HOME") + "/.local/state/vieitesss.battery" + folder]
    chmod.running = true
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
      check("level is read", service.level, 81)
      check("watts are read", service.watts, 7.049)
      check("health is read", service.health, 95.7)
      check("cycles are read", service.cycles, 274)
      check("charging status", service.status, "charging")
    })
    step(() => { battery({ level: 93, state: 5, limit: "on" }); service.refresh() }, () => check("held status", service.status, "held"))
    step(() => { battery({ state: 2, onBattery: true, limit: "on" }); service.refresh() }, () => check("on battery status", service.status, "battery"))
    step(() => { battery({ level: 100, state: 4 }); service.refresh() }, () => check("full status", service.status, "full"))
    step(() => { battery({ level: 85, state: 5 }); service.refresh() }, () => check("not charging status", service.status, "idle"))
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => {
      check("a bad reading is reported", service.readFailed, true)
      check("a bad reading keeps the last level", service.level, 85)
    })
    step(() => { battery({ level: 86 }); service.refresh() }, () => check("a good reading clears the report", service.readFailed, false))
    step(() => { write(limitFile, "garbage"); service.refresh() }, () => check("an unusable charge limit is reported", service.readFailed, true))
    // Omarchy says so too when the laptop's charging mode cannot be read.
    step(() => { battery({ level: 80, state: 5, limit: "unsupported" }); service.refresh() }, () => check("the battery is read without a charge limit",
      [service.readFailed, service.level, service.status, service.canChangeLimit], [false, 80, "idle", false]))
    // The laptop reports State 4, fully charged, for a battery held below 100% too.
    step(() => { battery({ level: 98, state: 4, limit: "on", watts: 0 }); service.refresh() }, () =>
      check("a held battery that reports State 4 shows as held", service.status, "held"))
    step(() => { battery({ level: 98, state: 4, limit: "once" }); service.refresh() }, () =>
      check("a battery charging once that reports State 4 below 100% shows as charging", service.status, "charging"))
    step(() => { battery({ level: 100, state: 4, limit: "once" }); service.refresh() }, () =>
      check("and at 100% as full", service.status, "full"))

    // Low, high and full with each limit of Omarchy's. tests/battery.test.sh
    // checks that the plugin only ever asked for the limit.
    ;[
      [80, "on", "held"], [96, "on", "held"], [100, "on", "idle"],
      [80, "off", "idle"], [96, "off", "idle"], [100, "off", "idle"],
      [80, "once", "charging"], [96, "once", "charging"], [100, "once", "idle"]
    ].forEach(row => {
      var name = row[0] + "% with the limit " + row[1]
      step(() => { battery({ level: row[0], state: 5, limit: row[1] }); service.refresh() }, () => check("charger in, " + name, service.status, row[2]))
      step(() => { battery({ level: row[0], state: 2, limit: row[1], onBattery: true }); service.refresh() }, () => check("on battery, " + name, service.status, "battery"))
    })

    // Any other state is taken at its word during a once.
    step(() => { battery({ level: 80, state: 0, limit: "once" }); service.refresh() }, () => check("an unknown state during a once is not charging", service.status, "idle"))

    // Every key of the real panel on the real service, for the same check.
    var opened = null
    step(() => {
      battery({ level: 96 })
      opened = widgetOn(service)
      opened.open()
      var content = Array.from(opened.children).find(child => child.objectName === "panel").loadedContent
      for (let i = 0; i < 4; i++) {
        content.moveRequested(0, 1)
        content.activateRequested(0)
        content.moveRequested(1, 0)
        content.activateRequested(0)
      }
    }, () => {
      check("opening the panel takes a reading", service.level, 96)
      opened.destroy()
    })

    // The time left, in the real panel on the real service.
    const timeLeft = (name, values, expected) => step(() => { battery(values); service.refresh() }, () => check(name, shownIn(panel, "timeLeft"), expected))
    step(() => { panel = openPanel() }, () => {})
    timeLeft("on battery, the panel shows the time left", { state: 2, onBattery: true, secondsLeft: 12345 }, "Time left: 3 h 26 min")
    timeLeft("minutes round up to a whole hour", { state: 2, onBattery: true, secondsLeft: 7199 }, "Time left: 2 h 0 min")
    timeLeft("less than an hour is shown in minutes", { state: 2, onBattery: true, secondsLeft: 2520 }, "Time left: 42 min")
    timeLeft("the last seconds are not shown as zero", { state: 2, onBattery: true, secondsLeft: 20 }, "Time left: 1 min")
    timeLeft("without an estimate, as just after unplugging, no time is shown", { state: 2, onBattery: true, secondsLeft: 0 }, null)
    timeLeft("with the charger in, no time is shown", { state: 1, secondsLeft: 12345 }, null)
    timeLeft("a time left before a failed reading", { state: 2, onBattery: true, secondsLeft: 2520 }, "Time left: 42 min")
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => check("after a failed reading, no time is shown", shownIn(panel, "timeLeft"), null))
    timeLeft("and it is back with the next good one", { state: 2, onBattery: true, secondsLeft: 2520 }, "Time left: 42 min")
    step(() => {}, () => { panel.destroy() })

    // The button that charges to 100% once. tests/battery.test.sh checks that
    // the presses here are all that ever changed the charge limit.
    const once = "Charge to 100% once", stop = "Stop at the limit", working = "Changing…"
    const leftOff = "Could not change the charge limit. It is off, so the battery will charge to 100%."
    step(() => { panel = openPanel() }, () => {})
    ;[
      ["on", false, once], ["once", false, stop], ["off", false, null],
      ["on", true, null], ["once", true, null], ["off", true, null]
    ].forEach(([limit, onBattery, expected]) => step(() => { battery({ state: onBattery ? 2 : 5, limit: limit, onBattery: onBattery }); service.refresh() }, () =>
      check("the button with the limit " + limit + (onBattery ? ", on battery" : ", charger in"), shownIn(panel, "limitButton"), expected)))
    step(() => { service.changeLimit() }, () => check("nothing is changed while the button is not offered", changes(), ""), changed)

    step(() => { battery({ state: 5, limit: "on" }); service.refresh() }, () => {})
    step(() => {
      press()
      check("a press shows at once that it is working", shownIn(panel, "limitButton"), working)
    }, () => {
      check("a press charges to 100% once", changes(), "once")
      check("a reading follows it, and the button then stops the charge", [service.limit, shownIn(panel, "limitButton")], ["once", stop])
    }, changed)
    step(() => {
      toButton()
      check("the keys reach the button above the ranges", contentOf(panel).cursor, "limit")
      pressEnter()
      check("a press by keyboard shows at once that it is working", shownIn(panel, "limitButton"), working)
    }, () => {
      check("a second press, by keyboard, puts the limit back", changes(), "once on")
      check("the button then offers it again", shownIn(panel, "limitButton"), once)
    }, changed)
    step(() => pressEnter(), () => {
      check("a key still held after the change does not press again", changes(), "once on")
      toButton()
      check("the arrow keys bring the cursor back to the button", contentOf(panel).cursor, "limit")
    }, changed)

    // Pressed again while the first press is still working. Omarchy's command
    // turns the limit off before it notes the once, so a reading can see it off.
    step(() => { write(hungFile, ""); write(hangFile, "limit"); press(); press(); toButton(); pressEnter() }, () => {}, hung)
    step(() => { battery({ limit: "off" }); service.refresh() }, () => {
      check("a reading in the middle does not end the press", [service.limit, shownIn(panel, "limitButton")], ["off", working])
      press()
      toButton()
      pressEnter()
    })
    step(() => write(hangFile, ""), () => {
      check("presses during another one are ignored", changes(), "once on once")
      check("the press ends with the once active", shownIn(panel, "limitButton"), stop)
    }, changed)

    step(() => { battery({ limit: "on" }); service.refresh() }, () => check("nothing is wrong yet", shownIn(panel, "limitError"), null))
    step(() => { write(hangFile, "limit-fails"); press() }, () => {
      check("a failed press is said in the panel", shownIn(panel, "limitError"), "Could not change the charge limit.")
      check("the button is offered again after it", shownIn(panel, "limitButton"), once)
    }, changed)
    step(() => { write(hangFile, ""); press() }, () => {
      check("the next press clears the error", shownIn(panel, "limitError"), null)
      check("a failed press is not repeated by itself", changes(), "once on once once once")
    }, changed)

    // Started or ended elsewhere, as by omarchy-battery-limit in a terminal.
    step(() => { battery({ limit: "on" }); service.refresh() }, () => check("a once ended elsewhere is noticed", shownIn(panel, "limitButton"), once))
    step(() => { battery({ limit: "once" }); service.refresh() }, () => check("a once started elsewhere is noticed", shownIn(panel, "limitButton"), stop))
    step(press, () => check("a once started elsewhere can be stopped", changes(), "once on once once once on"), changed)

    // After a failed reading, nobody knows whether it would do something.
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => check("after a failed reading, there is no button", shownIn(panel, "limitButton"), null))
    step(() => { battery({ limit: "on" }); service.refresh() }, () => check("and it is back with the next good one", shownIn(panel, "limitButton"), once))

    // Everything else there is to do in the panel, while a press would change the limit.
    step(() => {
      toButton()
      contentOf(panel).closeRequested()
      check("the panel closes", panel.opened, false)
      panel.open()
      pressEnter()
    }, () => {
      check("a panel opened again has no cursor, so Enter does nothing", [contentOf(panel).cursor, changes()], ["", "once on once once once on"])
    }, changed)
    step(() => {
      toButton()
      contentOf(panel).tabRequested(1)
      contentOf(panel).tabRequested(-1)
      named("limitButton", contentOf(panel)).hovered(true)
      named("limitButton", contentOf(panel)).hovered(false)
      write(hangFile, "history")
      contentOf(panel).history.timeLimit = 0.1
      contentOf(panel).history.read()
    }, () => {
      write(hangFile, "")
      check("moving on with Tab, pointing at the button and a failed history change nothing", [service.canChangeLimit, changes()], [true, "once on once once once on"])
    }, () => contentOf(panel).history.failed && changed())

    // Unplugged with the keys on the button.
    step(() => { toButton(); battery({ limit: "on", onBattery: true }); service.refresh() }, () => {
      check("the keys leave the button when it goes", contentOf(panel).cursor, "range")
      contentOf(panel).moveRequested(0, -1)
      check("the keys do not reach a hidden button", contentOf(panel).cursor, "range")
      panel.destroy()
    })

    // A press that hangs. Its time limit is shortened to keep this quick.
    step(() => { battery({ limit: "on" }); restart({ changeTimeLimit: 0.3 }) }, () => { panel = openPanel() })
    step(() => { write(hangFile, "limit"); press() }, () => {
      check("a press that hangs is stopped and said", [changes(), shownIn(panel, "limitError")], ["once on once once once on once", "Could not change the charge limit."])
      check("the button is offered again after a hang", shownIn(panel, "limitButton"), once)
    }, changed)
    step(() => write(hangFile, ""), () => {
      panel.close()
      panel.open()
      check("an error that was seen is gone when the panel opens again", shownIn(panel, "limitError"), null)
    })

    // Stopped halfway, a press leaves the limit off. The reading after it fails too.
    const before = "once on once once once on once "
    // Opening the panel took a reading; one still running would see the limit off.
    step(() => {}, () => {})
    step(() => { write(hungFile, ""); write(hangFile, "limit"); press() }, () => {}, hung)
    step(() => { write(limitFile, "off"); write(readingFile, "garbage\n") }, () => {
      check("the reading after the stopped press failed", service.readFailed, true)
      check("the button is there to put back a limit that may be off", shownIn(panel, "limitButton"), stop)
      check("the error does not say that the limit is off when nobody knows", [service.limit, shownIn(panel, "limitError")], ["on", "Could not change the charge limit."])
    }, changed)
    step(() => { battery({ limit: "off" }); service.refresh() }, () => {
      check("a limit left off by our press can be put back", shownIn(panel, "limitButton"), stop)
      check("the error says what a limit left off means", shownIn(panel, "limitError"), leftOff)
    })
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => check("the button stays through a failed reading", [service.readFailed, shownIn(panel, "limitButton")], [true, stop]))
    step(() => { battery({ limit: "off" }); service.refresh() }, () => {})
    step(() => { write(hangFile, ""); panel.close(); panel.open() }, () => {
      check("also after closing the panel", [shownIn(panel, "limitError"), shownIn(panel, "limitButton")], [null, stop])
    })
    step(() => { battery({ limit: "off", state: 2, onBattery: true }); service.refresh() }, () => check("but not on battery", shownIn(panel, "limitButton"), null))
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => check("plugged in again with a failed reading, the button is back",
      [service.readFailed, service.onBattery, shownIn(panel, "limitButton")], [true, true, stop]))
    step(() => { battery({ limit: "off" }); service.refresh() }, () => check("and again with the charger in", shownIn(panel, "limitButton"), stop))
    step(() => { write(hangFile, "limit-fails"); press() }, () => {
      check("putting it back can fail, and is offered again", [changes(), shownIn(panel, "limitError"), shownIn(panel, "limitButton")], [before + "once on", leftOff, stop])
    }, changed)
    step(() => { write(hangFile, ""); press() }, () => {
      check("a press puts the limit back", [changes(), service.limit, shownIn(panel, "limitButton")], [before + "once on on", "on", once])
    }, changed)
    step(() => { battery({ limit: "off" }); service.refresh() }, () => check("a limit then turned off elsewhere shows no button", shownIn(panel, "limitButton"), null))

    // Left off again, and put back elsewhere.
    step(() => { battery({ limit: "on" }); service.refresh() }, () => {})
    step(() => { write(hungFile, ""); write(hangFile, "limit"); press() }, () => {}, hung)
    step(() => write(limitFile, "off"), () => check("a limit left off is offered at once", shownIn(panel, "limitButton"), stop), changed)
    step(() => { write(hangFile, ""); battery({ limit: "once" }); service.refresh() }, () => check("a once started elsewhere ends that", shownIn(panel, "limitButton"), stop))
    step(() => { battery({ limit: "off" }); service.refresh() }, () => check("and off after it is the user's own", shownIn(panel, "limitButton"), null))

    // A reading that saw the limit on, before the press left it off, and ends after it.
    step(() => { battery({ limit: "on" }); service.refresh() }, () => {})
    step(() => { write(hungFile, ""); write(hangFile, "limit"); press() }, () => {}, hung)
    step(() => { write(hungFile, ""); write(hangFile, "limit status"); service.refresh() }, () => {}, hung)
    step(() => { write(limitFile, "off"); write(hangFile, "limit-fails status") }, () => {}, () => service.change === "reading")
    step(() => write(hangFile, ""), () => {
      check("a reading from before the press failed does not hide that the limit is off", [service.limit, shownIn(panel, "limitButton")], ["off", stop])
    }, changed)
    step(() => {}, () => { panel.destroy() })

    // A reading that hangs. Its time limit is shortened to keep this quick.
    step(() => { write(hangFile, "read"); battery({ level: 97 }); restart({ timeLimit: 0.5 }) }, () => {
      check("a hung reading is stopped and reported", service.readFailed, true)
    }, () => service.readFailed && !service.busy())
    step(() => { write(hangFile, ""); service.refresh() }, () => check("the reading after a hung one is taken", [service.level, service.readFailed], [97, false]))
    // The hung one may run for longer than a step may take.
    step(() => { write(hungFile, ""); write(hangFile, "read"); restart({ timeLimit: 20 }) }, () => {}, hung)
    step(() => { write(hangFile, ""); battery({ level: 95 }); restart() }, () => {
      check("a reading left hanging by a restart does not delay the next one", [service.level, service.readFailed], [95, false])
    })

    step(() => restart({}, Quickshell.env("UNSTARTABLE_DIR")), () => check("a read script that cannot start is reported", service.readFailed, true),
      () => service.readFailed)
    step(() => { battery({ level: 80 }); restart() }, () => {})

    // Impossible levels.
    step(() => { battery({ level: 92, limit: "on" }); service.refresh() }, () => {})
    ;[null, true, [], "96", -1, 101].forEach(level => {
      step(() => { battery({ level: level, limit: level === 101 ? "off" : "on" }); service.refresh() }, () => {
        check("a level of " + JSON.stringify(level) + " is a failed reading", [service.readFailed, service.level], [true, 92])
      })
    })

    // A reading asked for during another one, as when the charger is unplugged.
    step(() => {
      battery({ level: 73 })
      service.refresh()
      service.refresh()
      check("a refresh waits for the running reading", service.refreshQueued, true)
      battery({ level: 74 })
    }, () => check("the refresh is done after it", [service.level, service.refreshQueued], [74, false]))

    // The checks above rely on this: with a gap, they would run before the reading.
    step(() => {
      battery({ level: 72, limit: "once" })
      service.refresh()
      check("a reading counts as busy from the moment it is asked for", service.busy(), true)
    }, () => {}, () => service.level === 72 && idle())

    // Readings nobody asked for, while the limit could be changed: that takes a press.
    step(() => { battery({ level: 70, limit: "once" }); UPower.onBatteryChanged() }, () => check("plugging or unplugging takes a reading", service.level, 70))
    step(() => restart({ readingInterval: 100 }), () => {})
    step(() => battery({ level: 71, limit: "on" }), () => check("a reading is taken every interval", service.level, 71), () => service.level === 71)
    step(() => battery({ level: 75, limit: "on" }), () => {}, () => service.level === 75)
    step(() => restart(), () => {
      check("a reading ends within the reading interval",
        1000 * service.timeLimit < service.readingInterval && service.readingInterval === 30000, true)
      check("a press is stopped after 10 seconds", service.changeTimeLimit, 10)
    })

    // History, with the clock set by hand.
    var sample = (seconds, values) => { now = january + seconds; battery(values); service.refresh() }
    step(() => { now = january; battery({ level: 80 }); restart({ clock: () => now * 1000, timeLimit: 0.5 }) }, () => {
      check("the first reading is recorded", history("2026-01"), [header, "1769903880,80,53.6,7.05,1,1,66.99,274,0"])
      check("the service says since when it records", service.recordingSince, january * 1000)
      check("recording works", service.recordFailed, false)
    }, recorded)
    step(() => sample(30, { level: 81 }), () => check("a second reading in the same minute is not recorded", history("2026-01").length, 2), recorded)
    step(() => sample(60, { level: 82.25, state: 2, watts: 1100, onBattery: true, limit: "on" }), () => {
      check("the next minute is recorded, without impossible watts", history("2026-01").slice(2), ["1769903940,82.25,53.6,,2,0,66.99,274,1"])
    }, recorded)
    step(() => { now = january + 120; write(readingFile, "garbage\n"); service.refresh() }, () => {
      check("a failed reading is not recorded", [service.readFailed, history("2026-01").length], [true, 3])
    }, recorded)
    step(() => setStateDirMode("000", "/history/2026-01.csv"), () => {}, () => !chmod.running)
    step(() => sample(150, { watts: 200 }), () => {
      check("a new month gets its own file", history("2026-02"), [header, "1769904030,80,53.6,200,1,1,66.99,274,0"])
      check("a finished month that cannot be compressed is not reported as a lost sample", service.recordFailed, false)
    }, recorded)
    step(() => setStateDirMode("600", "/history/2026-01.csv"), () => {}, () => !chmod.running)
    step(() => sample(210, {}), () => {
      check("the finished month is compressed at the next sample", history("2026-01"), [""])
      check("the service still says since when it records", service.recordingSince, january * 1000)
    }, recorded)

    // The readings go on while recording fails or hangs.
    step(() => setStateDirMode("500", "/history"), () => {}, () => !chmod.running)
    step(() => setStateDirMode("400", "/history/2026-02.csv"), () => {}, () => !chmod.running)
    step(() => sample(270, { level: 96 }), () => {
      check("an unwritable folder is reported", service.recordFailed, true)
      check("the readings go on while recording fails", [service.level, service.readFailed], [96, false])
    }, recorded)
    step(() => setStateDirMode("700", "/history"), () => {}, () => !chmod.running)
    step(() => setStateDirMode("600", "/history/2026-02.csv"), () => {}, () => !chmod.running)
    step(() => sample(330, { level: 93, limit: "on" }), () => {
      check("the next sample is recorded", history("2026-02").length, 4)
      check("the report clears", service.recordFailed, false)
    }, recorded)
    step(() => { write(hangFile, "record"); sample(390, { level: 96 }) }, () => {}, () => idle() && service.recording())
    step(() => { battery({ level: 95 }); service.refresh() }, () => {
      check("the readings do not wait for a slow write", [service.level, service.readFailed, service.recording()], [95, false, true])
    })
    step(() => {}, () => check("a write that hangs is stopped and reported", service.recordFailed, true), recorded)
    step(() => { write(hangFile, ""); sample(450, {}) }, () => check("recording goes on after it", [history("2026-02").length, service.recordFailed], [5, false]), recorded)
    // The write outlasts this step's deadline, so a reading that waited for it would fail.
    step(() => { write(hangFile, "record"); now = january + 510; battery({ level: 93 }); restart({ clock: () => now * 1000, timeLimit: 20 }) },
      () => {}, () => idle() && service.recording())
    step(() => { battery({ level: 96 }); restart({ clock: () => now * 1000 }) }, () => {
      check("the readings do not wait for a write left hanging by a restart", [service.level, service.recording()], [96, true])
    })
    step(() => write(hangFile, ""), () => check("that minute is recorded once", [history("2026-02").length, service.recordFailed], [6, false]), recorded)
    step(() => restart(), () => {})

    // The readings and the recorder go on while the charts' read hangs, for
    // longer than a step may take.
    step(() => { write(hangFile, "history"); battery({ level: 93 }); restart({ clock: () => now * 1000 }); readCharts({ timeLimit: 20 }) },
      () => {}, () => recorded() && charts.reading())
    step(() => sample(630, { level: 96 }), () => {
      check("the readings do not wait for a chart that hangs", [service.level, service.readFailed, charts.reading()], [96, false, true])
      check("the recorder does not wait for it either", [history("2026-02").pop().split(",")[0], service.recordFailed], [String(january + 630), false])
    }, recorded)
    step(() => write(hangFile, ""), () => check("the chart is read once it goes on", [charts.failed, charts.result.to], [false, january + 510]),
      () => !charts.reading())
    step(() => { write(hangFile, "history"); readCharts({ timeLimit: 0.3 }) }, () => check("a chart that hangs is stopped and reported", charts.failed, true),
      () => !charts.reading())
    step(() => { write(hangFile, ""); charts.read() }, () => check("the next read clears the report", [charts.failed, charts.result.rows.length > 0], [false, true]),
      () => !charts.reading())
    step(() => restart(), () => {})

    step(() => {}, () => {
      // In a step of its own: widgets of an earlier check in the same step would be drawn again at each size.
      const uneven = []
      for (const font of ["JetBrainsMono Nerd Font", "Terminess Nerd Font Mono"]) {
        topBar.fontFamily = font
        for (let size = 8; size <= 24; size++) {
          Commons.Style.applyShellValues({ "font.base-size": size })
          const label = plainLabel.createObject(stage, { bar: topBar })
          const shown = widget({}, topBar)
          shown.height = shown.implicitHeight
          if (baseline(label) !== baseline(shown)) uneven.push(font + " " + size + ": " + baseline(label) + ", " + baseline(shown))
          label.destroy()
          shown.destroy()
        }
      }
      Commons.Style.applyShellValues({})
      check("the percentage is on the line of the bar's other labels at every font size", uneven, [])
    })
    step(() => {}, () => {
      // Both edges of each of the ten steps. The glyphs are Omarchy's own, from
      // batteryIcon() in its Model.js.
      const levels = [[0, 9], [10, 19], [20, 29], [30, 39], [40, 49], [50, 59], [60, 69], [70, 79], [80, 89], [90, 100]]
      const filled = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
      const steps = expected => [].concat(...levels.map((edges, step) => edges.map(level => expected(step, level) + " " + level + "%")))
      const shown = status => [].concat(...levels).map(level => bar(status, level))
      check("charging shows the level and a bolt", shown("charging"), steps(step => filled[step] + " 󱐋"))
      for (const status of ["battery", "held", "idle", "full"])
        check("the bar shows only the level, in ten steps, when the state is " + status, shown(status), steps(step => filled[step]))
      check("the icon goes by the percentage shown", [bar("battery", 9.4), bar("battery", 9.5), bar("battery", 79.6)], ["󰁺 9%", "󰁻 10%", "󰂂 80%"])

      const unknown = widget({ ready: false })
      check("before the first reading the bar shows only an unknown battery", drawn(unknown.children[0]), ["󰂑"])
      const upright = widget({ status: "charging", level: 80 }, sideBar)
      check("a vertical bar shows the same, without the percent sign", drawn(upright.children[0]), ["󰂂", "󱐋", "80"])
      const content = Array.from(upright.children[0].children).find(child => child.columns !== undefined)
      check("it fits a vertical bar", [content.width > 0, content.width <= sideBar.barSize, content.height < upright.implicitHeight], [true, true, true])

      const lying = widget({ status: "charging", level: 100 }, topBar)
      const row = Array.from(lying.children[0].children).find(child => child.columns !== undefined)
      check("a horizontal bar gives it the width of all it shows", [row.width > Commons.Style.bar.iconSlot, lying.implicitWidth > row.width], [true, true])
      const colors = failed => drawnItems(widget({ status: "charging", readFailed: failed }, topBar).children[0]).map(shown => String(shown.color))
      check("a failed reading turns all of it the urgent colour", colors(true), ["#ff0000", "#ff0000", "#ff0000"])
      check("a good reading has the bar's own colour", colors(false), ["#ffffff", "#ffffff", "#ffffff"])

      check("the tooltip names the state", ["battery", "charging", "held", "full", "idle"].map(status => widget({ status: status }).children[0].tooltipText),
        ["80% · On battery", "80% · Charging", "80% · Held", "80% · Full", "80% · Not charging"])

      check("the panel says the battery could not be read", widget({ readFailed: true }).errorText, "Could not read the battery")
      check("the panel says nothing when the readings work", widget({}).errorText, "")
      check("the panel says since when it records", widget({ recordingSince: new Date(2026, 0, 31, 12).getTime() }).historyText, "Recording history since 31 Jan 2026")
      check("the panel says nothing before the first sample", widget({}).historyText, "")
      check("the panel says recording fails", widget({ recordingSince: 1, recordFailed: true }).historyText,
        "Could not save the battery history. Trying again at the next sample.")
    })
  }
}
