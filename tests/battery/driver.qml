import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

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
  FileView { id: callsFile; path: root.fakeDir + "/calls"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: hangFile; path: root.fakeDir + "/hang"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: slowFile; path: root.fakeDir + "/slow"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: landedFile; path: root.fakeDir + "/landed"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: failFile; path: root.fakeDir + "/fail"; blockWrites: true; blockAllReads: true; printErrors: false }

  function check(description, actual, expected) {
    var same = JSON.stringify(actual) === JSON.stringify(expected)
    console.log((same ? "ok - " : "not ok - ") + description
      + (same ? "" : " (got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected) + ")"))
  }

  // FileView skips writing text it believes is there already, and the fakes
  // change these files too, so look first.
  function write(file, text) {
    file.reload()
    file.text()
    file.setText(text)
  }

  // The on/off calls since the last step began.
  function calls() {
    callsFile.reload()
    return callsFile.text().trim().split("\n").filter(line => line !== "")
  }

  function limit() {
    limitFile.reload()
    return limitFile.text().trim()
  }

  // The slow on/off call that has taken effect since the last step began.
  function landed() {
    landedFile.reload()
    return landedFile.text().trim()
  }

  function failCalls(on) { write(failFile, on ? "yes" : "") }

  // What the fakes answer: busctl in the order the service asks, and Omarchy's
  // charge limit as on, off or once.
  function battery(values) {
    var v = Object.assign({ level: 80, state: 1, watts: 7.049, health: 95.7, cycles: 274, energy: 53.599999999999994, energyFull: 66.99, limit: "off", onBattery: false }, values)
    write(limitFile, v.limit)
    write(readingFile, [["d", v.level], ["u", v.state], ["d", v.watts], ["d", v.health], ["i", v.cycles], ["d", v.energy], ["d", v.energyFull], ["b", v.onBattery]]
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

  // The bar widget showing a made-up service.
  Item { id: stage }
  function widget(values) {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
    if (component.status !== Component.Ready) console.log("not ok - widget loads: " + component.errorString())
    return component.createObject(stage, { service: Object.assign({
      ready: true, status: "idle", level: 80, watts: 0, health: 95, cycles: 1, hold: true, paused: false,
      readFailed: false, switchFailed: false, saveFailed: false,
      recordingSince: 0, recordFailed: false, refresh: () => {}
    }, values) })
  }
  function barText(status) { return widget({ status: status }).children[0].text }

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
    chmod.command = ["chmod", mode, Quickshell.env("HOME") + "/.local/state/vieitesss.battery" + (folder || "")]
    chmod.running = true
  }

  // Lets the slow call land after a restarted service had time to act too early.
  Timer { id: landSoon; interval: 200; onTriggered: root.write(slowFile, "") }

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
      root.write(callsFile, "")
      root.write(landedFile, "")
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
    step(() => { battery({ level: 93, state: 5, limit: "on" }); service.refresh() }, () => check("held status", service.status, "held"))
    step(() => { battery({ state: 2, onBattery: true, limit: "on" }); service.refresh() }, () => check("on battery status", service.status, "battery"))
    step(() => { battery({ level: 100, state: 4 }); service.refresh() }, () => check("full status", service.status, "full"))
    step(() => { battery({ level: 85, state: 5 }); service.refresh() }, () => check("not charging status", service.status, "idle"))
    step(() => { write(readingFile, "garbage\n"); service.refresh() }, () => {
      check("a bad reading is reported", service.readFailed, true)
      check("a bad reading keeps the last level", service.level, 85)
    })
    step(() => { battery({ level: 86 }); service.refresh() }, () => check("a good reading clears the report", service.readFailed, false))
    step(() => { write(limitFile, "unsupported"); service.refresh() }, () => check("an unusable charge limit is reported", service.readFailed, true))

    // [level, Long Life before, call with the charger in]; on battery there is never a call.
    var rule = [
      [89, "on", ["off"]], [89, "off", []],
      [90, "on", ["off"]], [90, "off", []],
      [91, "on", []], [91, "off", []],
      [94, "on", []], [94, "off", []],
      [95, "on", []], [95, "off", ["on"]],
      [96, "on", []], [96, "off", ["on"]]
    ]
    rule.forEach(row => {
      var name = row[0] + "% with Long Life " + row[1]
      step(() => { battery({ level: row[0], limit: row[1] }); service.refresh() }, () => check("charger in, " + name, calls(), row[2]))
      step(() => { battery({ level: row[0], limit: row[1], onBattery: true }); service.refresh() }, () => check("on battery, " + name, calls(), []))
    })

    step(() => { failCalls(true); battery({ level: 95 }); service.refresh() }, () => {
      check("a failed call is made once, not in a loop", calls(), ["on"])
      check("a failed call is reported", service.switchFailed, true)
    })
    step(() => service.refresh(), () => check("the next reading retries", calls(), ["on"]))
    step(() => { failCalls(false); service.refresh() }, () => {
      check("the retry succeeds", limit(), "on")
      check("the report clears", service.switchFailed, false)
    })
    step(() => { failCalls(true); battery({ level: 95 }); service.refresh() }, () => check("it fails again", service.switchFailed, true))
    step(() => { failCalls(false); battery({ level: 93 }); service.refresh() }, () => check("the report clears when no call is needed", service.switchFailed, false))

    // Omarchy's charge to 100% once.
    step(() => { battery({ level: 96, limit: "once" }); service.refresh() }, () => {
      check("a full charge pauses the hold", service.paused, true)
      check("no call at 96% during a full charge", calls(), [])
    })
    step(() => { battery({ level: 85, limit: "once" }); service.refresh() }, () => check("no call at 85% during a full charge", calls(), []))
    step(() => { battery({ level: 96, limit: "once", onBattery: true }); service.refresh() }, () => {
      check("a leftover full charge does not pause on battery", service.paused, false)
      check("a leftover full charge makes no call on battery", calls(), [])
    })
    step(() => { battery({ level: 97, limit: "once" }); restart() }, () => {
      check("a full charge still pauses after a restart", service.paused, true)
      check("no call after a restart during a full charge", calls(), [])
    })
    step(() => { battery({ level: 100, limit: "once" }); service.refresh() }, () => {
      check("the hold resumes at 100% even if Omarchy did not end the full charge", calls(), ["on"])
      check("the pause is over", service.paused, false)
    })
    // The laptop reports State 4, fully charged, for a battery held below 100% too.
    step(() => { battery({ level: 98, state: 4, limit: "on", watts: 0 }); service.refresh() }, () => {
      check("a held battery that reports State 4 shows as held", service.status, "held")
      check("a held battery that reports State 4 needs no call", calls(), [])
    })
    step(() => { battery({ level: 96, state: 4, limit: "once" }); service.refresh() }, () => {
      check("a full charge started while held is not taken for finished", [calls(), limit()], [[], "once"])
      check("the hold is paused for it", service.paused, true)
    })
    step(() => service.refresh(), () => check("nor is it at the next reading", calls(), []))
    step(() => { battery({ level: 99, state: 4, limit: "once" }); restart({ fullWait: 300 }) }, () => check("State 4 at 99% is waited out first", calls(), []))
    step(() => {}, () => check("the hold resumes when State 4 lasts below 100%", limit(), "on"), () => calls().length > 0 && idle())
    step(() => { battery({ level: 96, state: 4, limit: "once" }); service.refresh() }, () => check("the next full charge gets its own wait", calls(), []))
    var waitedOut = 0
    step(() => { battery({ level: 96, limit: "once" }); restart({ fullWait: 100 }) }, () => { waitedOut = Date.now() + 300 })
    step(() => {}, () => {}, () => Date.now() > waitedOut)
    step(() => service.refresh(), () => check("a full charge still charging past the wait is left alone", [calls(), limit()], [[], "once"]))
    step(() => { battery({ level: 80 }); restart() }, () => {})
    step(() => { battery({ level: 96, limit: "off" }); service.refresh() }, () => check("the hold resumes once Omarchy ends the full charge", calls(), ["on"]))

    // The switch.
    step(() => { battery({ level: 93, limit: "on" }); service.setHold(false) }, () => {
      check("switching the hold off turns Long Life off", calls(), ["off"])
      check("the switch is off", service.hold, false)
    })
    step(() => { battery({ level: 96 }); service.refresh() }, () => check("no hold at 96% with the switch off", calls(), []))
    step(() => { battery({ level: 85, limit: "on" }); service.refresh() }, () => check("with the switch off, Omarchy's own limit is left alone", calls(), []))
    step(() => restart(), () => {
      check("the switch stays off after a restart", service.hold, false)
      check("a restart with the switch off makes no call", calls(), [])
    })
    step(() => { battery({ level: 96 }); service.setHold(true) }, () => check("switching the hold on applies it at once", calls(), ["on"]))
    step(() => { battery({ level: 93, limit: "on" }); restart() }, () => check("the switch stays on after a restart", service.hold, true))
    step(() => { battery({ level: 96, limit: "once" }); service.setHold(false) }, () => check("switching off during a full charge also ends Omarchy's limit", calls(), ["off"]))
    step(() => { battery({ level: 93, limit: "off" }); service.setHold(true) }, () => check("switching on between the levels makes no call", calls(), []))
    step(() => { service.setHold(false) }, () => check("switching off with Long Life already off makes no call", calls(), []))
    step(() => { service.setHold(true) }, () => {})
    step(() => { failCalls(true); battery({ level: 93, limit: "on" }); service.setHold(false) }, () => {
      check("a failed switch-off is reported", service.switchFailed, true)
      check("a failed switch-off keeps the switch off", service.hold, false)
    })
    step(() => { failCalls(false); restart() }, () => check("a failed switch-off is retried after a restart", calls(), ["off"]))
    step(() => { battery({ level: 96, limit: "off" }); service.setHold(true); service.setHold(false) }, () => {
      check("a quick on and off ends with Long Life off", limit(), "off")
      check("a quick on and off ends with the switch off", service.hold, false)
    })

    // Switching the hold off while a slow "on" is running.
    var slowOn = () => { write(slowFile, "on"); battery({ level: 96 }); service.setHold(true) }
    var onRunning = () => calls().length > 0
    step(slowOn, () => {}, onRunning)
    step(() => { service.setHold(false); restart(); landSoon.start() }, () => {}, () => landed() === "on" && idle())
    step(() => service.refresh(), () => {
      check("a slow call that lands after a restart is undone", limit(), "off")
      check("the switch is still off", service.hold, false)
    })

    // A call or reading that hangs. Its time limit is shortened to keep this quick.
    var quick = { timeLimit: 0.5 }
    step(() => { write(hangFile, "on"); battery({ level: 96 }); restart(quick); service.setHold(true) }, () => {
      check("a hung call is stopped and reported", service.switchFailed, true)
    }, () => idle() && calls().length > 0)
    step(() => { write(hangFile, ""); service.refresh() }, () => {
      check("a hung call is retried at the next reading", limit(), "on")
      check("the report of a hung call clears", service.switchFailed, false)
    })
    step(() => { write(hangFile, "read"); battery({ level: 97, limit: "off" }); service.refresh() }, () => {
      check("a hung reading is stopped and reported", service.readFailed, true)
      check("a hung reading makes no call", calls(), [])
    })
    step(() => { write(hangFile, ""); service.refresh() }, () => {
      check("the reading after a hung one is taken", service.level, 97)
      check("the hold goes on after a hung reading", calls(), ["on"])
    })
    // Its restart kills only the process the shell owns, not the command below it.
    step(() => { write(hangFile, "on"); battery({ level: 96 }); service.refresh() }, () => {}, onRunning)
    step(() => { service.setHold(false); restart(quick); write(hangFile, "") }, () => {}, () => service.readFailed || idle())
    step(() => service.refresh(), () => {
      check("a call left hanging by a restart ends at its time limit", service.readFailed, false)
      check("the hold is released after it", [service.hold, limit()], [false, "off"])
    })

    step(() => restart({}, Quickshell.env("UNSTARTABLE_DIR")), () => check("a read script that cannot start is reported", service.readFailed, true),
      () => service.readFailed)
    step(() => { battery({ level: 80 }); restart() }, () => {})

    // Impossible levels.
    step(() => { service.setHold(true); battery({ level: 92, limit: "on" }) ; service.refresh() }, () => {})
    ;[null, true, [], "96", -1, 101].forEach(level => {
      step(() => { battery({ level: level, limit: level === 101 ? "off" : "on" }); service.refresh() }, () => {
        check("a level of " + JSON.stringify(level) + " is a failed reading", [service.readFailed, service.level], [true, 92])
        check("a level of " + JSON.stringify(level) + " makes no call", calls(), [])
      })
    })

    // Omarchy's charge to 100% once, around a switch-off that fails.
    var holding = values => step(() => { failCalls(false); battery(values); service.setHold(true) }, () => {})
    holding({ level: 93, limit: "on" })
    step(() => { failCalls(true); service.setHold(false) }, () => check("the switch-off fails", service.switchFailed, true))
    step(() => { failCalls(false); battery({ level: 93, limit: "once" }); service.refresh() }, () => {
      check("a full charge started after a failed switch-off is left alone", [calls(), limit()], [[], "once"])
      check("the failed switch-off is no longer reported", service.switchFailed, false)
    })
    holding({ level: 93, limit: "on" })
    step(() => { write(readingFile, "garbage\n"); service.setHold(false) }, () => check("the reading at the switch-off fails", service.readFailed, true))
    step(() => { battery({ level: 93, limit: "once" }); service.refresh() }, () => check("a full charge started after an unread switch-off is left alone", limit(), "once"))
    holding({ level: 93, limit: "once" })
    step(() => { failCalls(true); service.setHold(false) }, () => check("ending a full charge fails", service.switchFailed, true))
    step(() => { failCalls(false); restart() }, () => check("ending it is retried after a restart", [calls(), limit()], [["off"], "off"]))

    // A state folder that cannot be written.
    holding({ level: 93, limit: "on" })
    step(() => setStateDirMode("500"), () => {}, () => !chmod.running)
    step(() => service.setHold(false), () => {
      check("a setting that cannot be saved is reported", service.saveFailed, true)
      check("the switch-off still works", limit(), "off")
    })
    step(() => setStateDirMode("700"), () => {}, () => !chmod.running)
    step(() => service.setHold(true), () => check("the report clears once a setting is saved", service.saveFailed, false))

    // Changes while a switch is running.
    step(slowOn, () => {}, onRunning)
    step(() => service.refresh(), () => check("a refresh waits for the running switch", service.refreshQueued, true), () => true)
    step(() => write(slowFile, ""), () => check("the refresh is done after it", [limit(), service.refreshQueued], ["on", false]))
    step(() => { battery({ level: 93 }); service.refresh() }, () => {})
    step(slowOn, () => {}, onRunning)
    step(() => { service.setHold(false); write(slowFile, "") }, () => {
      check("switching off during a slow call ends with Long Life off", [calls(), limit()], [["off"], "off"])
      check("the switch is off after it", service.hold, false)
    })

    // The checks above rely on this: with a gap, they would run before the reading.
    step(() => {
      battery({ level: 72 })
      service.refresh()
      check("a reading counts as busy from the moment it is asked for", service.busy(), true)
    }, () => {}, () => service.level === 72 && idle())

    // Readings nobody asked for.
    step(() => { battery({ level: 70 }); UPower.onBatteryChanged() }, () => check("plugging or unplugging takes a reading", service.level, 70))
    step(() => restart({ readingInterval: 100 }), () => {})
    step(() => battery({ level: 71 }), () => check("a reading is taken every interval", service.level, 71), () => service.level === 71)
    step(() => restart(), () => {
      check("a read and a switch both end within the reading interval",
        2 * 1000 * 2.5 * service.timeLimit < service.readingInterval && service.readingInterval === 30000, true)
    })

    // History, with the clock set by hand.
    step(() => { battery({ level: 80 }); service.setHold(true) }, () => {})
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

    // The hold goes on while recording fails or hangs.
    step(() => setStateDirMode("500", "/history"), () => {}, () => !chmod.running)
    step(() => setStateDirMode("400", "/history/2026-02.csv"), () => {}, () => !chmod.running)
    step(() => sample(270, { level: 96 }), () => {
      check("an unwritable folder is reported", service.recordFailed, true)
      check("the hold works while recording fails", [calls(), limit(), service.switchFailed], [["on"], "on", false])
    }, recorded)
    step(() => setStateDirMode("700", "/history"), () => {}, () => !chmod.running)
    step(() => setStateDirMode("600", "/history/2026-02.csv"), () => {}, () => !chmod.running)
    step(() => sample(330, { level: 93, limit: "on" }), () => {
      check("the next sample is recorded", history("2026-02").length, 4)
      check("the report clears", service.recordFailed, false)
    }, recorded)
    step(() => { write(hangFile, "record"); sample(390, { level: 96 }) }, () => {
      check("the hold does not wait for a slow write", [limit(), service.recording()], ["on", true])
    })
    step(() => {}, () => check("a write that hangs is stopped and reported", service.recordFailed, true), recorded)
    step(() => { write(hangFile, ""); sample(450, {}) }, () => check("recording goes on after it", [history("2026-02").length, service.recordFailed], [5, false]), recorded)
    // The write outlasts this step's deadline, so a hold that waited for it would fail.
    step(() => { write(hangFile, "record"); now = january + 510; battery({ level: 93 }); restart({ clock: () => now * 1000, timeLimit: 20 }) },
      () => {}, () => idle() && service.recording())
    step(() => { battery({ level: 96 }); restart({ clock: () => now * 1000 }) }, () => {
      check("the hold does not wait for a write left hanging by a restart", [limit(), service.recording()], ["on", true])
    })
    step(() => write(hangFile, ""), () => check("that minute is recorded once", [history("2026-02").length, service.recordFailed], [6, false]), recorded)
    step(() => restart(), () => {})

    // The hold and the recorder go on while the charts' read hangs, for longer
    // than a step may take.
    step(() => { write(hangFile, "history"); battery({ level: 93 }); restart({ clock: () => now * 1000 }); readCharts({ timeLimit: 20 }) },
      () => {}, () => recorded() && charts.reading())
    step(() => sample(630, { level: 96 }), () => {
      check("the hold does not wait for a chart that hangs", [limit(), service.switchFailed, charts.reading()], ["on", false, true])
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
      check("the bar tells not charging from on battery", barText("idle") !== barText("battery"), true)
      check("the panel says a setting was not saved", widget({ saveFailed: true }).errorText,
        "Could not save the hold setting. It may change back after a restart.")
      check("the panel says since when it records", widget({ recordingSince: new Date(2026, 0, 31, 12).getTime() }).historyText, "Recording history since 31 Jan 2026")
      check("the panel says nothing before the first sample", widget({}).historyText, "")
      check("the panel says recording fails", widget({ recordingSince: 1, recordFailed: true }).historyText,
        "Could not save the battery history. Trying again at the next sample.")
    })
  }
}
