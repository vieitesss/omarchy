import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui

// Drives the plugin's real Service.qml and BarWidget.qml against the fake recado
// that tests/recado.test.sh puts on PATH. Prints one ok / not ok line per check.
ShellRoot {
  id: root

  readonly property string fakeDir: Quickshell.env("FAKE_DIR")
  readonly property string scenario: Quickshell.env("RECADO_SCENARIO") || "main"
  readonly property string icon: "󰚩"

  property var service: null
  property var widget: null
  property var steps: []
  property var pending: null
  property double deadline: 0
  property int savedPid: 0
  property int goodStartIndex: -1
  property int startBase: 0

  FileView { id: modeFile; path: root.fakeDir + "/mode"; blockAllReads: true; printErrors: false }
  FileView { id: snapshotFile; path: root.fakeDir + "/snapshot"; blockAllReads: true; printErrors: false }
  FileView { id: startsFile; path: root.fakeDir + "/starts"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: pidsFile; path: root.fakeDir + "/pids"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: inputFile; path: root.fakeDir + "/input"; blockWrites: true; blockAllReads: true; printErrors: false }

  function check(description, actual, expected) {
    var same = JSON.stringify(actual) === JSON.stringify(expected)
    console.log((same ? "ok - " : "not ok - ") + description
      + (same ? "" : " (got " + JSON.stringify(actual) + ", expected " + JSON.stringify(expected) + ")"))
  }

  // FileView skips writing text it believes is there already, so look first.
  function write(file, text) {
    file.reload()
    file.waitForJob()
    file.text()
    file.setText(text)
    file.waitForJob()
  }
  function read(file) {
    file.reload()
    file.waitForJob()
    return String(file.text() || "")
  }
  function lines(text) {
    return String(text || "").split("\n").map(line => line.trim()).filter(line => line !== "")
  }
  function starts() { return lines(read(startsFile)) }
  function startInfo() {
    return starts().map(line => {
      var parts = line.split(/\s+/)
      return { ms: Math.round(parseFloat(parts[0]) * 1000), pid: Number(parts[1]), args: parts.slice(2).join(" ") }
    })
  }
  function pidAt(index) {
    var all = startInfo()
    return all[index] ? all[index].pid : 0
  }
  function lastPid() {
    var all = startInfo()
    return all.length ? all[all.length - 1].pid : 0
  }
  function inputLines() { return lines(read(inputFile)) }

  function agent(id, state, waiting) {
    return {
      id: id, address: "recado://local/" + id, name: "agent-" + id,
      depth: 0, state: state, waiting: waiting, dir: "~/w/" + id,
      harness: "claude", model: "m", since: "2026-12-28T16:46:00Z"
    }
  }
  function sample(waiting, asking, agents) {
    return JSON.stringify({
      v: 1, waiting: waiting, asking: asking,
      machines: [{ name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: agents }]
    })
  }

  function startService(options) {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/Service.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - service loads: " + component.errorString())
      Qt.exit(1)
      return
    }
    service = component.createObject(root, options || {})
    if (!service) {
      console.log("not ok - service creates")
      Qt.exit(1)
    }
  }
  Item { id: stage }
  function makeWidget() {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - widget loads: " + component.errorString())
      Qt.exit(1)
      return null
    }
    widget = component.createObject(stage, { service: service, bar: null })
    return widget
  }
  function stopCurrent() {
    if (widget) { widget.destroy(); widget = null }
    if (service) { service.destroy(); service = null }
  }

  function buttonOf(item) {
    if (item.tooltipText !== undefined && item.pressScale !== undefined) return item
    var kids = Array.from(item.children || [])
    for (var i = 0; i < kids.length; i++) {
      var found = buttonOf(kids[i])
      if (found) return found
    }
    return null
  }
  function drawnItems(item) {
    if (item.visible === false) return []
    if (item.text !== undefined && (item.paintedSize !== undefined || item.font !== undefined))
      return item.text === "" ? [] : [item]
    return Array.from(item.children || []).reduce((all, child) => all.concat(drawnItems(child)), [])
  }
  function drawn(shown) { return drawnItems(shown).map(item => item.text) }

  Process {
    id: probe
    property bool done: false
    property bool alive: false
    onExited: function(code) { alive = code === 0; done = true }
    function check(pid) {
      done = false
      alive = false
      command = ["/bin/sh", "-c",
        'if kill -0 "$1" 2>/dev/null; then read -r _ _ s _ < "/proc/$1/stat" 2>/dev/null || exit 1; [ "$s" != Z ] && [ "$s" != X ]; else exit 1; fi',
        "probe", String(pid)]
      running = true
    }
  }

  function step(act, until, checks, timeout) {
    steps.push({ act: act, until: until || (() => true), checks: checks || (() => {}), timeout: timeout || 6000 })
  }

  Timer {
    id: pump
    interval: 10
    repeat: true
    running: true
    onTriggered: {
      if (root.pending) {
        var ready = false
        try { ready = root.pending.until() } catch (e) { console.log("not ok - wait threw: " + e); Qt.exit(1); return }
        if (!ready) {
          if (Date.now() < root.deadline) return
          console.log("not ok - timed out waiting for the next state")
          Qt.exit(1)
          return
        }
        try { root.pending.checks() } catch (e) { console.log("not ok - check threw: " + e) }
        root.pending = null
      }
      if (root.steps.length === 0) {
        console.log("driver finished")
        Qt.exit(0)
        return
      }
      root.pending = root.steps.shift()
      root.deadline = Date.now() + root.pending.timeout
      try { root.pending.act() } catch (e) { console.log("not ok - step threw: " + e); Qt.exit(1) }
    }
  }

  function failCase(mode, reason, tooltip) {
    step(() => {
      writeFile(modeFile, mode)
      startService({ silentLimit: 400, retryMin: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "error" && root.service.error === reason, () => {
      check("the icon shows ? when recado is " + reason, drawn(root.widget), [root.icon, "?"])
      check("the tooltip gives the " + reason + " reason", buttonOf(root.widget).tooltipText, tooltip)
      check("no old number is shown after " + reason,
        [root.service.snapshot, root.service.waiting, root.service.asking, root.service.live], [null, 0, 0, 0])
      check("the " + reason + " error does not use the urgent colour", buttonOf(root.widget).active, false)
    }, 4000)
    step(() => root.stopCurrent(), () => true)
  }

  function writeFile(file, text) { write(file, text) }

  Component.onCompleted: {
    if (root.scenario === "missing") {
      step(() => {
        startService()
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "error", () => {
        check("the retry starts at 2 s, doubles to 60 s, and silence is 90 s",
          [root.service.retryMin, root.service.retryMax, root.service.silentLimit], [2000, 60000, 90000])
        check("a missing recado shows a question mark", drawn(root.widget), [root.icon, "?"])
        check("a missing recado is named in the tooltip", buttonOf(root.widget).tooltipText, "recado is not installed")
        check("a missing recado has no snapshot", [root.service.snapshot, root.service.error], [null, "missing"])
        check("a missing recado is not urgent", buttonOf(root.widget).active, false)
      }, 4000)
      return
    }

    if (root.scenario === "localbin") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, sample(1, 0, [agent("a1", "idle", true)]))
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok", () => {
        check("recado is found in ~/.local/bin when it is not on PATH", [root.service.waiting, root.service.error], [1, ""])
        check("the fallback stream is run with the watch arguments", startInfo()[0].args, "agents --watch --json")
        check("the fallback stream feeds the widget", [drawn(root.widget), buttonOf(root.widget).tooltipText],
          [[root.icon, "1"], "1 waiting · 0 asking · 1 live"])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    // Before the first snapshot: the icon alone, and a connecting tooltip. The
    // destroyed service also proves a reloaded plugin leaves no stream behind.
    step(() => {
      writeFile(modeFile, "silent")
      writeFile(snapshotFile, sample(3, 1, [
        agent("a1", "busy", true), agent("a2", "asking", true), agent("a3", "idle", true),
        agent("a4", "gone", false), agent("a5", "unknown", false)
      ]))
      startService({ silentLimit: 5000, retryMin: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.starts().length === 1, () => {
      check("before the first snapshot the icon shows alone", drawn(root.widget), [root.icon])
      check("before the first snapshot the tooltip says connecting",
        buttonOf(root.widget).tooltipText, "Connecting to recado…")
      check("before the first snapshot it is not urgent", buttonOf(root.widget).active, false)
      root.savedPid = root.pidAt(0)
    }, 4000)
    step(() => root.stopCurrent(), () => true)
    step(() => probe.check(root.savedPid), () => probe.done, () =>
      check("reloading the plugin stops its stream", probe.alive, false))

    // A working snapshot: counts, glyph, number, tooltip and urgent colour.
    step(() => {
      writeFile(modeFile, "normal")
      root.startBase = root.starts().length
      startService({ silentLimit: 5000, retryMin: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
      check("a snapshot sets waiting, asking and live",
        [root.service.waiting, root.service.asking, root.service.live], [3, 1, 3])
      check("the bar shows the glyph and the waiting count", drawn(root.widget), [root.icon, "3"])
      check("the tooltip gives waiting, asking and live",
        buttonOf(root.widget).tooltipText, "3 waiting · 1 asking · 3 live")
      check("asking uses the urgent colour", buttonOf(root.widget).active, true)
      check("the snapshot is kept for the panel",
        [root.service.snapshot.v, root.service.snapshot.machines[0].agents.length], [1, 5])
    })

    step(() => writeFile(snapshotFile, sample(0, 0, [agent("a1", "busy", false), agent("a2", "gone", false)])),
      () => root.service.condition === "ok" && root.service.waiting === 0, () => {
        check("zero waiting shows no number", drawn(root.widget), [root.icon])
        check("zero waiting counts only live agents in the tooltip",
          buttonOf(root.widget).tooltipText, "0 waiting · 0 asking · 1 live")
        check("zero asking is not urgent", buttonOf(root.widget).active, false)
        check("the same stream delivers the next snapshot", root.starts().length, root.startBase + 1)
      })

    step(() => writeFile(snapshotFile, sample(2, 0, [
        agent("a1", "busy", true), agent("a2", "idle", true), agent("a3", "unknown", false)
      ])), () => root.service.condition === "ok" && root.service.waiting === 2, () => {
        check("waiting without asking shows the number in the normal colour",
          [drawn(root.widget), buttonOf(root.widget).active], [[root.icon, "2"], false])
        check("unknown agents are not live", root.service.live, 2)
      })

    step(() => root.service.setRemote(10), () => root.inputLines().includes("remote 10"), () =>
      check("setRemote(10) writes remote 10 to the stream", root.inputLines(), ["remote 10"]))
    step(() => root.service.setRemote(60), () => root.inputLines().includes("remote 60"), () =>
      check("setRemote(60) writes remote 60 to the stream", root.inputLines(), ["remote 10", "remote 60"]))
    step(() => root.stopCurrent(), () => true)

    // Each way the stream can fail shows ? and its reason, never an old number.
    failCase("old", "old", "recado is too old for the stream")
    failCase("garbage", "invalid", "recado printed a line that could not be read")
    failCase("ends", "ended", "recado stopped")

    step(() => {
      writeFile(modeFile, "snapshot-garbage")
      writeFile(snapshotFile, sample(1, 0, [agent("a1", "idle", true)]))
      startService({ retryMin: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "ok", () => {
      check("a snapshot before a bad line is shown", drawn(root.widget), [root.icon, "1"])
      root.savedPid = root.lastPid()
    })
    step(() => {}, () => root.service !== null && root.service.condition === "error", () => {
      check("a bad line clears the old number", drawn(root.widget), [root.icon, "?"])
      check("a bad line names its reason",
        [root.service.error, buttonOf(root.widget).tooltipText],
        ["invalid", "recado printed a line that could not be read"])
      check("a bad line keeps no old snapshot", root.service.snapshot, null)
    })
    step(() => probe.check(root.savedPid), () => probe.done, () =>
      check("a stream with a bad line is stopped", probe.alive, false))
    step(() => root.stopCurrent(), () => true)

    step(() => {
      writeFile(modeFile, "snapshot-exit")
      writeFile(snapshotFile, sample(2, 1, [agent("a1", "idle", true), agent("a2", "asking", true)]))
      startService({ retryMin: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "ok", () => {
      check("a snapshot before the stream ends is shown", drawn(root.widget), [root.icon, "2"])
      check("asking before the stream ends is urgent", buttonOf(root.widget).active, true)
    })
    step(() => {}, () => root.service !== null && root.service.condition === "error", () => {
      check("a stream that ends clears the old number", drawn(root.widget), [root.icon, "?"])
      check("a stream that ends names its reason",
        [root.service.error, buttonOf(root.widget).tooltipText], ["ended", "recado stopped"])
      check("an ended stream keeps no old snapshot", root.service.snapshot, null)
    })
    step(() => root.stopCurrent(), () => true)

    // A silent stream is stopped before the retry.
    step(() => {
      writeFile(modeFile, "silent")
      root.startBase = root.starts().length
      startService({ silentLimit: 300, retryMin: 800, retryMax: 60000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "error" && root.starts().length === root.startBase + 1, () => {
      check("a silent stream shows a question mark", drawn(root.widget), [root.icon, "?"])
      check("a silent stream names its reason",
        [root.service.error, buttonOf(root.widget).tooltipText], ["silent", "recado stopped answering"])
      check("a silent stream keeps no old snapshot", root.service.snapshot, null)
      root.savedPid = root.pidAt(0)
    }, 3000)
    step(() => probe.check(root.savedPid), () => probe.done, () => {
      check("the silent stream is stopped before the retry", probe.alive, false)
      check("the silent retry has not started yet", root.starts().length, root.startBase + 1)
    })
    step(() => {}, () => root.starts().length >= root.startBase + 2, () =>
      check("a silent stream is retried after the delay", root.starts().length >= root.startBase + 2, true), 3000)
    step(() => root.stopCurrent(), () => true)

    // Backoff: 2x from the minimum up to the maximum, reset by a good snapshot.
    step(() => {
      writeFile(modeFile, "old")
      root.startBase = root.starts().length
      startService({ silentLimit: 5000, retryMin: 250, retryMax: 1200 })
    }, () => root.service !== null && root.starts().length >= root.startBase + 5, () => {
      var info = root.startInfo().slice(root.startBase)
      var gaps = []
      for (var i = 1; i < 5; i++) gaps.push(info[i].ms - info[i - 1].ms)
      check("failures retry after doubling delays up to the cap", [
        gaps[0] >= 120 && gaps[0] < 700,
        gaps[1] > gaps[0] * 1.25 && gaps[1] < gaps[0] * 2.2,
        gaps[2] > gaps[1] * 1.35 && gaps[2] < gaps[1] * 2.3,
        gaps[3] > gaps[2] * 0.9 && gaps[3] < gaps[2] * 1.8
      ], [true, true, true, true])
    }, 7000)
    step(() => {
      writeFile(modeFile, "snapshot-exit")
      writeFile(snapshotFile, sample(1, 1, [agent("a1", "idle", true)]))
    }, () => root.service !== null && root.service.condition === "ok", () => {
      check("a good snapshot works after failures", root.service.waiting, 1)
      root.goodStartIndex = root.starts().length - 1
    }, 4000)
    step(() => {}, () => root.service !== null && root.service.condition === "error", () =>
      check("the stream then ends as usual", root.service.error, "ended"), 4000)
    step(() => {}, () => root.starts().length >= root.goodStartIndex + 2, () => {
      var info = root.startInfo()
      var gap = info[root.goodStartIndex + 1].ms - info[root.goodStartIndex].ms
      check("a good snapshot resets the retry delay to the minimum", gap >= 260 && gap < 800, true)
    }, 4000)
    step(() => root.stopCurrent(), () => true)

    // Bounded snapshots: at most 200 agents and 200 characters per text.
    step(() => {
      writeFile(modeFile, "normal")
      var long = "x".repeat(300)
      var many = []
      for (var i = 0; i < 250; i++) many.push({
        id: String(i), address: "recado://local/" + i, name: long, depth: 0,
        state: "idle", waiting: false, dir: long, harness: "claude", model: long, since: long
      })
      writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: long, status: "ok", as_of: long, error: long, agents: many }]
      }))
      startService({ retryMin: 60000, silentLimit: 5000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "ok", () => {
      var snap = root.service.snapshot
      var machine = snap.machines[0]
      check("at most 200 agents are kept", machine.agents.length, 200)
      check("machine texts are cut to 200 characters",
        [machine.name.length, machine.as_of.length, machine.error.length], [200, 200, 200])
      check("agent texts are cut to 200 characters",
        [machine.agents[0].name.length, machine.agents[0].dir.length, machine.agents[0].model.length], [200, 200, 200])
      check("live counts only the agents kept", root.service.live, 200)
    })

    step(() => {
      writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 1, asking: 0,
        machines: [{
          name: "<img src=\"https://example.invalid/x\">", status: "ok",
          agents: [{ id: "a1", address: "recado://local/a1", name: "<b>bold</b>", depth: 0,
            state: "idle", waiting: true, dir: "~/x" }]
        }]
      }))
    }, () => root.service.condition === "ok" && root.service.waiting === 1, () => {
      check("stream text does not reach the tooltip",
        buttonOf(root.widget).tooltipText, "1 waiting · 0 asking · 1 live")
      check("the widget shows only the glyph and the number", drawn(root.widget), [root.icon, "1"])
      check("the snapshot keeps stream text unrendered for the panel",
        root.service.snapshot.machines[0].name, "<img src=\"https://example.invalid/x\">")
    })
    step(() => {
      writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "bare", address: "recado://local/bare", depth: 0, state: "busy" }
        ] }]
      }))
    }, () => root.service.condition === "ok" && root.service.snapshot.machines[0].agents[0].id === "bare", () => {
      var bare = root.service.snapshot.machines[0].agents[0]
      check("an agent with only id, address, depth and state is accepted",
        [root.service.condition, root.service.error], ["ok", ""])
      check("it is counted and kept", [root.service.live, root.service.waiting, root.service.asking], [1, 0, 0])
      check("its known fields are kept and the missing ones stay out",
        [bare.id, bare.address, bare.depth, bare.state, bare.dir === undefined, bare.name === undefined],
        ["bare", "recado://local/bare", 0, "busy", true, true])
    })
    step(() => root.stopCurrent(), () => true)

    // A line over 1 MB is ignored and the stream keeps running.
    step(() => {
      writeFile(modeFile, "oversize")
      writeFile(snapshotFile, sample(4, 0, [agent("a1", "idle", true)]))
      root.startBase = root.starts().length
      startService({ retryMin: 60000, silentLimit: 5000 })
      widget = makeWidget()
    }, () => root.service !== null && root.service.condition === "ok" && root.service.waiting === 4, () => {
      check("a line over 1 MB is ignored and the next snapshot works",
        [root.service.waiting, root.service.error], [4, ""])
      check("ignoring a long line does not restart the stream", root.starts().length, root.startBase + 1)
      root.savedPid = root.lastPid()
      probe.check(root.savedPid)
    }, 5000)
    step(() => {}, () => probe.done, () =>
      check("the stream is still running after a long line", probe.alive, true))
    step(() => root.stopCurrent(), () => true)

    // The last service stays up when the driver exits; the test script checks
    // that the shell ending killed its stream.
    step(() => {
      writeFile(modeFile, "normal")
      writeFile(snapshotFile, sample(1, 0, [agent("a1", "idle", true)]))
      startService({ retryMin: 60000, silentLimit: 5000 })
    }, () => root.service !== null && root.service.condition === "ok", () =>
      check("the shell-end stream is running", root.service.waiting, 1))
  }
}
