import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui

// Drives the plugin's real Service.qml and BarWidget.qml against the fake recado
// that tests/recado.test.sh puts on PATH. Prints one ok / not ok line per check.
ShellRoot {
  id: root

  readonly property string fakeDir: Quickshell.env("FAKE_DIR")
  readonly property string hyprResponsesPath: Quickshell.env("FAKE_HYPR_FILE") || ""
  readonly property string scenario: Quickshell.env("RECADO_SCENARIO") || "main"
  readonly property string icon: "󰚩"

  property var service: null
  property var widget: null
  property var steps: []
  property var pending: null
  property double deadline: 0
  property int savedPid: 0
  property int savedChildPid: 0
  property int savedChildCount: 0
  property int goodStartIndex: -1
  property int startBase: 0
  property var extraWidget: null
  property var savedItem: null
  property double savedY: 0
  property string savedText: ""
  property double savedNow: 0
  property double waitUntil: 0
  property int savedCount: 0
  property int savedNotify: 0
  property var fakeWindows: []
  property var raised: []

  FileView { id: modeFile; path: root.fakeDir + "/mode"; blockAllReads: true; printErrors: false }
  FileView { id: snapshotFile; path: root.fakeDir + "/snapshot"; blockAllReads: true; printErrors: false }
  FileView { id: startsFile; path: root.fakeDir + "/starts"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: pidsFile; path: root.fakeDir + "/pids"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: inputFile; path: root.fakeDir + "/input"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: focusLogFile; path: root.fakeDir + "/focuses"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: focusModeFile; path: root.fakeDir + "/focus-mode"; blockAllReads: true; printErrors: false }
  FileView { id: focusPidsFile; path: root.fakeDir + "/focus-pids"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: focusChildrenFile; path: root.fakeDir + "/focus-children"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: pwnedFile; path: root.fakeDir + "/pwned"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: hyprResponsesFile; path: root.hyprResponsesPath; blockAllReads: true; printErrors: false }
  FileView { id: copyArgsFile; path: root.fakeDir + "/copy-args"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: copiedFile; path: root.fakeDir + "/copied"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: copyModeFile; path: root.fakeDir + "/copy-mode"; blockAllReads: true; printErrors: false }
  FileView { id: copyCallsFile; path: root.fakeDir + "/copy-calls"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: copyPidsFile; path: root.fakeDir + "/copy-pids"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: copyChildrenFile; path: root.fakeDir + "/copy-children"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: notifyArgsFile; path: root.fakeDir + "/notify-args"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: notifyCallsFile; path: root.fakeDir + "/notify-calls"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: notifyPidsFile; path: root.fakeDir + "/notify-pids"; blockWrites: true; blockAllReads: true; printErrors: false }
  FileView { id: notifyModeFile; path: root.fakeDir + "/notify-mode"; blockAllReads: true; printErrors: false }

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
  function focusLines() { return lines(read(focusLogFile)) }
  function focusCount() { return focusLines().length }
  function focusPids() { return lines(read(focusPidsFile)) }
  function focusChildren() { return lines(read(focusChildrenFile)) }
  function setFocusMode(mode) { writeFile(focusModeFile, mode) }
  function setCopyMode(mode) { writeFile(copyModeFile, mode) }
  function copyCalls() { return lines(read(copyCallsFile)).length }
  function copied() { return read(copiedFile) }
  function copyArgs() { return lines(read(copyArgsFile)) }
  function copyPids() { return lines(read(copyPidsFile)) }
  function copyChildren() { return lines(read(copyChildrenFile)) }
  function notifyCalls() { return lines(read(notifyCallsFile)).length }
  function notifyPids() { return lines(read(notifyPidsFile)) }
  function notifyArgs() { return lines(read(notifyArgsFile)) }
  function notifyHas(name) { return notifyArgs().indexOf(name) >= 0 }
  function notifyOption(name) {
    var all = notifyArgs()
    var at = all.indexOf(name)
    return at >= 0 && at + 1 < all.length ? all[at + 1] : ""
  }
  function setNotifyMode(mode) { writeFile(notifyModeFile, mode) }
  function fakeWindowList() { return root.fakeWindows }
  function fakeRaiseWindow(win) {
    root.raised = root.raised.concat([{ wmClass: win.wmClass, address: win.address }])
  }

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
  function hyprPayload(clients, delay) {
    return JSON.stringify({
      clients: clients, monitors: [], workspaces: [], activewindow: {},
      _delay: delay || {}
    })
  }
  function hyprClasses() {
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var ipc = list[i].lastIpcObject || {}
      out.push(String(ipc["class"] || ""))
    }
    return out
  }

  function startService(options) {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/Service.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - service loads: " + component.errorString())
      Qt.exit(1)
      return
    }
    var opts = Object.assign({
      copyCommand: Quickshell.env("FAKE_COPY") || "wl-copy",
      notificationCommand: Quickshell.env("FAKE_NOTIFY") || "/usr/share/omarchy/bin/omarchy-notification-send"
    }, options || {})
    service = component.createObject(root, opts)
    if (!service) {
      console.log("not ok - service creates")
      Qt.exit(1)
    }
  }
  component TestBar: QtObject {
    property var calls: []
    property bool vertical: false
    property int barSize: Commons.Style.bar.sizeHorizontal
    property string fontFamily: Commons.Style.font.family
    property color barForeground: Commons.Color.foreground
    property color urgent: Commons.Color.urgent
    property bool foregroundAnimationEnabled: false
    property var shell: null
    property var activePopout: null
    function switchPanelFrom(owner, direction) {
      calls = calls.concat([[owner, direction]])
      return true
    }
  }
  TestBar { id: testBar }

  FloatingWindow {
    visible: true
    implicitWidth: 800
    implicitHeight: 800
    color: "transparent"
    Item { id: stage; anchors.fill: parent }
  }
  function makeWidgetOn(targetService, targetBar) {
    var component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
    if (component.status !== Component.Ready) {
      console.log("not ok - widget loads: " + component.errorString())
      Qt.exit(1)
      return null
    }
    return component.createObject(stage, { service: targetService, bar: targetBar || null })
  }
  function makeWidget() {
    widget = makeWidgetOn(service)
    return widget
  }
  function stopCurrent() {
    if (widget) { widget.destroy(); widget = null }
    if (extraWidget) { extraWidget.destroy(); extraWidget = null }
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

  function contentOf(shown) {
    var panel = Array.from(shown.children || []).find(child => child.objectName === "panel")
    return panel ? panel.loadedContent : null
  }
  function collectNamed(item, name, out) {
    if (!item || item.visible === false) return
    if (item.objectName === name) out.push(item)
    var kids = Array.from(item.children || [])
    for (var i = 0; i < kids.length; i++) collectNamed(kids[i], name, out)
  }
  function namedIn(item, name) {
    var out = []
    collectNamed(item, name, out)
    return out
  }
  function firstNamed(item, name) {
    var all = namedIn(item, name)
    return all.length ? all[0] : null
  }
  function textOf(item, name) {
    var found = firstNamed(item, name)
    return found && found.text !== undefined ? found.text : null
  }
  function rowOf(widget, address) {
    var content = contentOf(widget)
    if (!content) return null
    var rows = namedIn(content, "entry")
    for (var i = 0; i < rows.length; i++)
      if (rows[i].entryKind === "agent" && rows[i].entryAddress === address) return rows[i]
    return null
  }
  function rowText(widget, address, name) {
    var row = rowOf(widget, address)
    return row ? textOf(row, name) : null
  }
  function hasCursorIn(row) {
    var found = false
    function walk(item) {
      if (!item || found) return
      if (item.hasCursor === true) found = true
      var kids = Array.from(item.children || [])
      for (var i = 0; i < kids.length; i++) walk(kids[i])
    }
    walk(row)
    return found
  }
  function allTextItems(item, out) {
    if (!item) return out
    if (item.textFormat !== undefined && item.font !== undefined) out.push(item)
    var kids = Array.from(item.children || [])
    for (var i = 0; i < kids.length; i++) allTextItems(kids[i], out)
    return out
  }
  function xIn(item, ancestor) {
    return item.mapToItem(ancestor, 0, 0).x
  }
  function machineRow(widget, name) {
    var content = contentOf(widget)
    if (!content) return null
    var rows = namedIn(content, "entry")
    for (var i = 0; i < rows.length; i++)
      if (rows[i].entryKind === "machine" && rows[i].entryMachine === name) return rows[i]
    return null
  }
  function namedTexts(widget, name) {
    var content = contentOf(widget)
    return content ? namedIn(content, name).map(item => item.text) : []
  }
  function orderedEntries(widget) {
    var content = contentOf(widget)
    if (!content) return []
    var rows = namedIn(content, "entry")
    rows.sort((a, b) => a.y - b.y)
    return rows
  }
  function orderedAgentRows(widget) {
    return orderedEntries(widget).filter(row => row.entryKind === "agent")
  }
  function orderedTexts(widget, rowName, labelName) {
    return orderedAgentRows(widget).map(row => textOf(row, labelName))
  }
  function ago(seconds) { return new Date(Date.now() - seconds * 1000).toISOString() }

  function panelAgent(id, overrides) {
    return Object.assign({
      id: id, address: "recado://local/" + id, name: "agent-" + id,
      depth: 0, state: "idle", waiting: false, dir: "~/w/" + id,
      harness: "claude", model: "claude-opus-5-6", since: ago(125)
    }, overrides || {})
  }

  function panelFixtureA(options) {
    options = options || {}
    var a1 = panelAgent("a1", {
      depth: 0, state: "busy", waiting: false,
      dir: options.changed ? "~/personal/omarchy-recado-changed" : "~/personal/omarchy-recado",
      harness: "claude", model: options.changed ? "claude-sonnet-4-5" : "claude-opus-5-6", since: ago(3 * 3600)
    })
    var a2 = panelAgent("a2", {
      depth: 1, state: "idle", waiting: true,
      dir: "~/personal/omarchy-recado/omarchy/plugins/vieitesss.recado/very/long/directory/path",
      harness: "pi", model: "anthropic/claude-sonnet-4-5", since: ago(12 * 60)
    })
    var a3 = panelAgent("a3", {
      depth: 2, state: "asking", waiting: true, dir: "~/personal/recado",
      harness: "codex", model: "gpt-5", since: ago(45)
    })
    var a4 = { id: "a4", address: "recado://local/a4", name: "agent-a4", depth: 1, state: "idle", waiting: false }
    var a5 = panelAgent("a5", {
      depth: 0, state: "compacting", waiting: false, dir: "~/w/sub",
      harness: "opencode", model: "claude-haiku-4-5", since: ago(2 * 86400),
      subagent: true, machine: "box"
    })
    var r1 = panelAgent("r1", {
      address: "recado://rpi/r1", depth: 0, state: "busy", waiting: false,
      dir: "/srv/recado", harness: "claude", model: "claude-opus-5-6", since: ago(3 * 3600)
    })
    var localAgents = [a1, a2, a3, a4, a5]
    if (options.reordered) localAgents = [a3, a2, a1, a5, a4]
    return JSON.stringify({
      v: 1, waiting: 2, asking: 1,
      machines: [
        { name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: localAgents },
        { name: "rpi", status: "ok", agents: [r1] }
      ]
    })
  }

  readonly property string unreachableAsOf: "2026-12-28T16:58:00Z"
  function panelFixtureB() {
    var a1 = panelAgent("a1", { depth: 0, state: "busy", waiting: false, dir: "~/personal/recado", since: ago(120) })
    var a2 = panelAgent("a2", { depth: 0, state: "idle", waiting: false, dir: "~/personal/omarchy", harness: "pi", model: "claude-sonnet-4-5", since: ago(300) })
    var g1 = panelAgent("g1", { address: "recado://rpi/g1", depth: 0, state: "busy", waiting: false, dir: "/srv/work", harness: "pi", model: "claude-haiku-4-5", since: ago(600) })
    var g2 = { id: "g2", address: "recado://rpi/g2", name: "agent-g2", depth: 0, state: "gone", dir: "/srv/old", harness: "claude", model: "claude-opus-5-6" }
    var g3 = { id: "g3", address: "recado://rpi/g3", name: "agent-g3", depth: 0, state: "unknown", dir: "/srv/never" }
    var u1 = { id: "u1", address: "recado://box/u1", name: "agent-u1", depth: 0, state: "unknown", dir: "/home/x/new" }
    return JSON.stringify({
      v: 1, waiting: 0, asking: 0,
      machines: [
        { name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: [a1, a2] },
        { name: "rpi", status: "unreachable", error: "no answer in 10s", as_of: root.unreachableAsOf, agents: [g1, g2, g3] },
        { name: "box", status: "connecting", agents: [u1] },
        { name: "nas", status: "unreachable", error: "ssh failed", agents: [] },
        { name: "spare", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: [] }
      ]
    })
  }

  function copyFixture() {
    return JSON.stringify({
      v: 1, waiting: 1, asking: 0,
      machines: [
        { name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: [
          panelAgent("a1", { address: "recado://local/a1", state: "busy", waiting: true,
            upstream: "recado+upstream://inst/manager" }),
          panelAgent("a2", { address: "recado://local/a2", state: "idle" }),
          panelAgent("a3", { address: "recado://local/a3", state: "gone",
            upstream: "recado+upstream://inst/gone" }),
          panelAgent("a4", { address: "recado://local/a4", state: "unknown" })
        ] },
        { name: "rpi", status: "ok", agents: [
          panelAgent("r1", { address: "recado://rpi/r1", state: "busy",
            upstream: "recado+upstream://rpi/ignored" }),
          panelAgent("r2", { address: "recado://rpi/r2", state: "gone" })
        ] }
      ]
    })
  }

  function upstreamFixture() {
    return JSON.stringify({
      v: 1, waiting: 0, asking: 0,
      machines: [
        { name: "local", status: "ok", agents: [
          panelAgent("m", { address: "recado://local/m", upstream: "recado+upstream://inst/m" }),
          panelAgent("s1", { address: "recado://rpi/s1", machine: "rpi" }),
          panelAgent("s4", { address: "recado://rpi/s4" })
        ] },
        { name: "rpi", status: "ok", agents: [
          panelAgent("r", { address: "recado://rpi/r" }),
          panelAgent("s2", { address: "recado://local/s2", machine: "local",
            upstream: "recado+upstream://inst/s2" }),
          panelAgent("s3", { address: "recado://local/s3", machine: "local" })
        ] }
      ]
    })
  }

  function panelFixtureC(changed) {
    var agents = []
    var waiting = 0, asking = 0
    for (var i = 0; i < 18; i++) {
      var state = i % 5 === 2 ? "asking" : (i % 3 === 0 ? "busy" : "idle")
      var waits = state === "asking" || (state === "idle" && i % 4 === 0)
      if (waits) waiting++
      if (state === "asking") asking++
      agents.push(panelAgent("m" + i, {
        depth: i % 3 === 1 ? 1 : 0, state: state, waiting: waits,
        dir: changed && i === 5 ? "~/work/changed-five" : "~/work/" + i,
        harness: i % 2 ? "pi" : "claude", model: i % 2 ? "claude-sonnet-4-5" : "claude-opus-5-6",
        since: ago(60 * (i + 1))
      }))
    }
    return JSON.stringify({
      v: 1, waiting: waiting, asking: asking,
      machines: [{ name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", agents: agents }]
    })
  }

  Process {
    id: probe
    property bool done: false
    property bool alive: false
    onExited: function(code) { alive = code === 0; done = true }
    function check(pid, waitMs) {
      done = false
      alive = false
      var tries = Math.max(0, Math.floor(Number(waitMs || 0) / 50))
      command = ["/bin/sh", "-c",
        'i=0; while :; do ' +
        'if kill -0 "$1" 2>/dev/null; then ' +
        's=""; read -r _ _ s _ < "/proc/$1/stat" 2>/dev/null || s=gone; ' +
        'if [ "$s" != Z ] && [ "$s" != X ] && [ "$s" != gone ] && [ -n "$s" ]; then ' +
        'if [ "$i" -ge "$2" ]; then exit 0; fi; i=$((i + 1)); sleep 0.05; continue; fi; fi; ' +
        'exit 1; done',
        "probe", String(pid), String(tries)]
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
    if (root.scenario === "panel") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        startService({ retryMin: 60000, windowList: root.fakeWindowList, windowRaiser: root.fakeRaiseWindow })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null)
      step(() => buttonOf(root.widget).pressed(Qt.RightButton), () => true, () =>
        check("a right click leaves the panel closed", root.widget.opened, false))
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton),
        () => root.widget.opened && contentOf(root.widget) !== null && namedIn(contentOf(root.widget), "entry").length === 8, () => {
        var c = contentOf(root.widget)
        check("a left click opens the panel", root.widget.opened, true)
        check("there is no selection until a key or the mouse makes one", c.cursor, "")
        check("the first line says how many agents wait on you", textOf(c, "summary"), "2 waiting on you")
        check("texts use the shell theme and font",
          [Qt.colorEqual(firstNamed(c, "summary").color, Commons.Color.popups.text),
            firstNamed(c, "summary").font.family === Commons.Style.font.family], [true, true])
        var texts = allTextItems(c, [])
        check("every text in the panel is plain text",
          [texts.length > 0, texts.every(item => item.textFormat === Text.PlainText)], [true, true])
        check("one group per Machine in the stream's order, local named for this machine",
          orderedEntries(root.widget).filter(row => row.entryKind === "machine").map(row => textOf(row, "machineHeading")),
          ["This machine", "rpi"])
        check("rows keep the stream's order",
          orderedAgentRows(root.widget).map(row => row.entryAddress),
          ["recado://local/a1", "recado://local/a2", "recado://local/a3", "recado://local/a4", "recado://local/a5", "recado://rpi/r1"])
        check("state is translated, waiting reads as waiting, asking as asking, and unknown as it is",
          orderedTexts(root.widget, "agent", "stateLabel"), ["busy", "waiting", "asking", "idle", "compacting", "busy"])
        var states = orderedAgentRows(root.widget).map(row => firstNamed(row, "stateLabel"))
        check("a waiting agent stands out in the warning colour and bold",
          [Qt.colorEqual(states[1].color, Commons.Color.warning), states[1].font.bold], [true, true])
        check("an asking agent uses the urgent colour and reads as asking",
          [Qt.colorEqual(states[2].color, Commons.Color.urgent), states[2].font.bold, states[2].text], [true, true, "asking"])
        check("ordinary states keep the normal colour",
          [Qt.colorEqual(states[0].color, Commons.Color.popups.text), states[0].font.bold,
            Qt.colorEqual(states[3].color, Commons.Color.popups.text), states[3].font.bold], [true, false, true, false])
        check("a missing value shows as -",
          [rowText(root.widget, "recado://local/a4", "dirLabel"),
            rowText(root.widget, "recado://local/a4", "harnessLabel"),
            rowText(root.widget, "recado://local/a4", "modelLabel"),
            rowText(root.widget, "recado://local/a4", "ageLabel")], ["-", "-", "-", "-"])
        check("a model loses its provider path and claude- prefix",
          orderedTexts(root.widget, "agent", "modelLabel"), ["opus-5-6", "sonnet-4-5", "gpt-5", "-", "haiku-4-5", "opus-5-6"])
        check("harness is shown beside the model, quieter than the row",
          [orderedTexts(root.widget, "agent", "harnessLabel"),
            firstNamed(rowOf(root.widget, "recado://local/a1"), "harnessLabel").opacity < 1,
            firstNamed(rowOf(root.widget, "recado://local/a1"), "modelLabel").opacity < 1],
          [["claude", "pi", "codex", "-", "opencode", "claude"], true, true])
        check("time in state reads as s, m, h, d",
          orderedTexts(root.widget, "agent", "ageLabel"), ["3h", "12m", "45s", "-", "2d", "3h"])
        check("machine shows as @name and subagent as a word after the row",
          rowText(root.widget, "recado://local/a5", "tagLabel"), "@box Subagent")
        var longDir = firstNamed(rowOf(root.widget, "recado://local/a2"), "dirLabel")
        check("a long directory loses its start, not its end",
          [longDir.elide === Text.ElideLeft, longDir.wrapMode === Text.NoWrap, longDir.truncated], [true, true, true])
        var labels = []
        orderedAgentRows(root.widget).forEach(row => {
          labels = labels.concat(["stateLabel", "dirLabel", "harnessLabel", "modelLabel", "ageLabel", "tagLabel"]
            .map(name => firstNamed(row, name)).filter(item => item && item.visible))
        })
        check("no row wraps", labels.map(item => item.wrapMode === Text.NoWrap).indexOf(false), -1)
      })
      step(() => {}, () => root.inputLines().includes("remote 10"), () =>
        check("opening the panel asks the stream to read remotes every 10 s", root.inputLines().includes("remote 10"), true))

      // Selection: arrows/j-k move it, Home/End jump, the mouse selects, Enter does nothing yet.
      step(() => contentOf(root.widget).moveRequested(0, 1), () => true, () =>
        check("down from no selection selects the first agent", contentOf(root.widget).cursor, "recado://local/a1"))
      step(() => contentOf(root.widget).moveRequested(0, 1), () => true, () =>
        check("down selects the next agent", contentOf(root.widget).cursor, "recado://local/a2"))
      step(() => contentOf(root.widget).moveRequested(0, 1), () => true, () =>
        check("down again selects the third agent", contentOf(root.widget).cursor, "recado://local/a3"))
      step(() => contentOf(root.widget).moveRequested(0, -1), () => true, () =>
        check("up selects the previous agent", contentOf(root.widget).cursor, "recado://local/a2"))
      step(() => contentOf(root.widget).moveRequested(0, -5), () => true, () =>
        check("up stops at the first agent", contentOf(root.widget).cursor, "recado://local/a1"))
      step(() => {
        var event = { key: Qt.Key_End, accepted: false }
        contentOf(root.widget).handleKey(event)
        root.savedCount = event.accepted ? 1 : 0
      }, () => true, () => {
        check("End selects the last agent", contentOf(root.widget).cursor, "recado://rpi/r1")
        check("End is handled", root.savedCount, 1)
      })
      step(() => {
        var event = { key: Qt.Key_Home, accepted: false }
        contentOf(root.widget).handleKey(event)
        root.savedCount = event.accepted ? 1 : 0
      }, () => true, () => {
        check("Home selects the first agent", [contentOf(root.widget).cursor, root.savedCount], ["recado://local/a1", 1])
      })
      step(() => {
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a3"), "agentMouse")
        mouse.clicked({ button: Qt.LeftButton })
      }, () => !root.service.jumping, () =>
        check("a click on a row selects it", contentOf(root.widget).cursor, "recado://local/a3"))

      // Time in state counts up while the panel is open.
      step(() => { root.savedText = rowText(root.widget, "recado://local/a3", "ageLabel") },
        () => rowText(root.widget, "recado://local/a3", "ageLabel") !== root.savedText, () => {
        check("time in state counts up while the panel is open",
          parseInt(rowText(root.widget, "recado://local/a3", "ageLabel")) > parseInt(root.savedText), true)
      }, 3000)

      // A new snapshot keeps the selection by address and the existing rows.
      step(() => {
        root.savedItem = rowOf(root.widget, "recado://local/a1")
        root.savedY = contentOf(root.widget).listView.contentY
        writeFile(snapshotFile, panelFixtureA({ changed: true }))
      }, () => rowText(root.widget, "recado://local/a1", "dirLabel") === "~/personal/omarchy-recado-changed", () => {
        check("a snapshot changes only what differs, keeping the row",
          rowOf(root.widget, "recado://local/a1") === root.savedItem, true)
        check("a new snapshot keeps the selection on the same address",
          contentOf(root.widget).cursor, "recado://local/a3")
        check("a snapshot update does not jump the scroll", contentOf(root.widget).listView.contentY, root.savedY)
      })
      step(() => writeFile(snapshotFile, panelFixtureA({ changed: true, reordered: true })), () => {
        var rows = orderedAgentRows(root.widget)
        return rows.length > 0 && rows[0].entryAddress === "recado://local/a3"
      }, () => {
        check("a reordered snapshot keeps the selection by address", contentOf(root.widget).cursor, "recado://local/a3")
        check("a snapshot keeps the stream's new order",
          orderedAgentRows(root.widget).map(row => row.entryAddress).slice(0, 2),
          ["recado://local/a3", "recado://local/a2"])
      })
      step(() => {
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a1"), "agentMouse")
        mouse.entered()
      }, () => true, () =>
        check("rows moved under a still mouse do not select", contentOf(root.widget).cursor, "recado://local/a3"))

      // Left click closes, no timer runs while closed, and Esc also closes.
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton), () => !root.widget.opened, () => {
        check("a second left click closes the panel", root.widget.opened, false)
        check("closing clears the selection", contentOf(root.widget).cursor, "")
        check("the age timer stops while closed", contentOf(root.widget).ageTimer.running, false)
      })
      step(() => {}, () => root.inputLines().includes("remote 60"), () =>
        check("closing the panel asks the stream to read remotes every 60 s", root.inputLines().includes("remote 60"), true))
      step(() => {
        root.savedNow = contentOf(root.widget).nowMs
        root.waitUntil = Date.now() + 1100
      }, () => Date.now() >= root.waitUntil, () =>
        check("no timer runs while the panel is closed", contentOf(root.widget).nowMs, root.savedNow), 3000)
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton), () => root.widget.opened, () =>
        check("the panel opens again without a selection", contentOf(root.widget).cursor, ""))
      step(() => {
        root.savedCount = root.inputLines().filter(line => line === "remote 60").length
        contentOf(root.widget).closeRequested()
      }, () => !root.widget.opened, () =>
        check("Esc closes the panel", root.widget.opened, false))
      step(() => {}, () => root.inputLines().filter(line => line === "remote 60").length === root.savedCount + 1, () =>
        check("closing with Esc asks for 60 s remote reads",
          root.inputLines().filter(line => line === "remote 60").length, root.savedCount + 1))

      // Two widgets sharing one service keep 60 s remote reads until both close.
      step(() => {
        root.extraWidget = makeWidgetOn(root.service)
        root.savedCount = root.inputLines().filter(line => line === "remote 60").length
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, () => root.widget.opened, () =>
        check("the first widget's panel opens", root.widget.opened, true))
      step(() => buttonOf(root.extraWidget).pressed(Qt.LeftButton), () => root.extraWidget.opened, () =>
        check("the second widget's panel opens", root.extraWidget.opened, true))
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton), () => !root.widget.opened, () =>
        check("closing one panel leaves the other open", root.extraWidget.opened, true))
      step(() => { root.waitUntil = Date.now() + 180 }, () => Date.now() >= root.waitUntil, () =>
        check("60 s remote reads wait until every panel is closed",
          root.inputLines().filter(line => line === "remote 60").length, root.savedCount), 3000)
      step(() => buttonOf(root.extraWidget).pressed(Qt.LeftButton), () => !root.extraWidget.opened, () =>
        check("closing the last panel closes its panel", root.extraWidget.opened, false))
      step(() => {}, () => root.inputLines().filter(line => line === "remote 60").length === root.savedCount + 1, () =>
        check("60 s remote reads start once all panels are closed",
          root.inputLines().filter(line => line === "remote 60").length, root.savedCount + 1))
      step(() => {
        root.extraWidget = makeWidgetOn(root.service, testBar)
        root.extraWidget.open()
      }, () => root.extraWidget !== null && root.extraWidget.opened
        && contentOf(root.extraWidget) !== null, () => {
        check("the shell can open the panel with a key", root.extraWidget.opened, true)
        contentOf(root.extraWidget).tabRequested(1)
        contentOf(root.extraWidget).tabRequested(-1)
        check("Tab asks the bar to move between panels",
          [testBar.calls.length, testBar.calls[0][0] === root.extraWidget,
            testBar.calls[0][1], testBar.calls[1][1]], [2, true, 1, -1])
        root.extraWidget.closeForPopoutSwitch()
        check("switching away closes the panel and marks the switch",
          [root.extraWidget.opened, root.extraWidget.popoutSwitchClosing], [false, true])
      })
      step(() => {}, () => !root.extraWidget.popoutSwitchClosing, () =>
        check("the switch mark clears after closing", root.extraWidget.popoutSwitchClosing, false))
      step(() => root.stopCurrent(), () => true)

      // Nobody waiting, unreachable and connecting Machines, gone and unknown agents.
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureB())
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () =>
        buttonOf(root.widget).pressed(Qt.LeftButton))
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && namedIn(contentOf(root.widget), "entry").length === 13, () => {
        var c = contentOf(root.widget)
        var asOfTime = new Date(root.unreachableAsOf).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
        check("nobody waiting is said on the first line", textOf(c, "summary"), "nothing waiting on you")
        check("unreachable Machines are headed with since when and why, and connecting says connecting",
          orderedEntries(root.widget).filter(row => row.entryKind === "machine").map(row => textOf(row, "machineHeading")),
          ["This machine",
            "rpi · unreachable since " + asOfTime + ": no answer in 10s",
            "box · connecting",
            "nas · unreachable: ssh failed",
            "spare"])
        check("a group with no agents says so",
          orderedEntries(root.widget).filter(row => row.entryKind === "empty").map(row => textOf(row, "emptyGroup")),
          ["no agents", "no agents"])
        check("gone and unknown agents are translated",
          orderedTexts(root.widget, "agent", "stateLabel"), ["busy", "idle", "busy", "gone", "unknown", "unknown"])
        check("gone and unknown agents are dimmed",
          [rowOf(root.widget, "recado://rpi/g2").opacity, rowOf(root.widget, "recado://rpi/g3").opacity,
            rowOf(root.widget, "recado://box/u1").opacity].map(value => value < 1), [true, true, true])
        check("an unreachable Machine's group is dimmed",
          [machineRow(root.widget, "rpi").opacity, rowOf(root.widget, "recado://rpi/g1").opacity,
            machineRow(root.widget, "box").opacity].map(value => value < 1),
          [true, true, false])
        check("gone and unknown agents show no time in state",
          [rowText(root.widget, "recado://rpi/g2", "ageLabel"), rowText(root.widget, "recado://rpi/g3", "ageLabel"),
            rowText(root.widget, "recado://box/u1", "ageLabel")], ["-", "-", "-"])
      })
      step(() => root.stopCurrent(), () => true)

      // A failing stream gives its reason instead of a tree.
      step(() => {
        writeFile(modeFile, "snapshot-exit")
        writeFile(snapshotFile, panelFixtureA())
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () =>
        buttonOf(root.widget).pressed(Qt.LeftButton))
      step(() => {}, () => root.service !== null && root.service.condition === "error" && contentOf(root.widget) !== null, () => {
        var c = contentOf(root.widget)
        check("a failing stream gives its reason instead of a tree",
          [textOf(c, "message"), namedIn(c, "entry").length], ["recado stopped", 0])
        check("the summary is hidden when the stream fails", c.summaryLabel.visible, false)
      }, 5000)
      step(() => root.stopCurrent(), () => true)

      // More rows than fit: the list scrolls and keeps the selection in view.
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureC(false))
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () =>
        buttonOf(root.widget).pressed(Qt.LeftButton))
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && contentOf(root.widget).listView.contentHeight > contentOf(root.widget).listView.height, () => {
        var c = contentOf(root.widget)
        check("more rows than fit make the list scroll",
          [c.entries.count, c.listView.contentHeight > c.listView.height], [19, true])
        check("a newly opened list starts at the top", c.listView.contentY, 0)
      })
      step(() => contentOf(root.widget).handleKey({ key: Qt.Key_End, accepted: false }),
        () => contentOf(root.widget).cursor === "recado://local/m17" && rowOf(root.widget, "recado://local/m17") !== null, () => {
        var c = contentOf(root.widget)
        var last = rowOf(root.widget, "recado://local/m17")
        check("End selects the last agent and scrolls it into view",
          [c.cursor, c.listView.contentY > 0,
            last.y >= c.listView.contentY - 1 && last.y + last.height <= c.listView.contentY + c.listView.height + 1],
          ["recado://local/m17", true, true])
      })
      step(() => contentOf(root.widget).moveRequested(0, -1),
        () => contentOf(root.widget).cursor === "recado://local/m16" && rowOf(root.widget, "recado://local/m16") !== null, () => {
        var c = contentOf(root.widget)
        var row = rowOf(root.widget, "recado://local/m16")
        check("moving the selection keeps the new row in view",
          row.y >= c.listView.contentY - 1 && row.y + row.height <= c.listView.contentY + c.listView.height + 1, true)
      })
      step(() => contentOf(root.widget).handleKey({ key: Qt.Key_Home, accepted: false }),
        () => contentOf(root.widget).cursor === "recado://local/m0" && contentOf(root.widget).listView.contentY <= 1, () =>
        check("Home selects the first agent and returns to the top",
          [contentOf(root.widget).cursor, contentOf(root.widget).listView.contentY <= 1], ["recado://local/m0", true]))
      step(() => {
        var c = contentOf(root.widget)
        c.cursor = ""
        c.listView.contentY = 100
        root.savedY = c.listView.contentY
        root.savedItem = rowOf(root.widget, "recado://local/m5")
        writeFile(snapshotFile, panelFixtureC(true))
      }, () => rowText(root.widget, "recado://local/m5", "dirLabel") === "~/work/changed-five", () => {
        check("a snapshot while scrolled changes only what differs",
          rowOf(root.widget, "recado://local/m5") === root.savedItem, true)
        check("a snapshot while scrolled does not jump the scroll",
          contentOf(root.widget).listView.contentY, root.savedY)
      })
      step(() => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/m0")
        c.listView.contentY = 200
        root.savedY = c.listView.contentY
        root.savedText = c.cursor
        writeFile(snapshotFile, panelFixtureC(false))
      }, () => rowText(root.widget, "recado://local/m5", "dirLabel") === "~/work/5", () => {
        var c = contentOf(root.widget)
        check("a snapshot with a selected row while scrolled does not jump the scroll",
          [c.cursor, c.listView.contentY], [root.savedText, root.savedY])
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [
          { name: "dup", status: "ok", agents: [] },
          { name: "dup", status: "unreachable", error: "err", agents: [] }
        ]
      })), () => root.service.snapshot !== null && root.service.snapshot.machines.length === 2, () => {
        check("two Machines with one name both show", contentOf(root.widget).entries.count, 4)
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "dup", status: "ok", agents: [] }]
      })), () => root.service.snapshot.machines.length === 1, () => {
        var c = contentOf(root.widget)
        var keys = []
        for (var i = 0; i < c.entries.count; i++) keys.push(c.entries.get(i).key)
        check("removing one duplicate Machine leaves exactly the snapshot's rows",
          [c.entries.count, keys], [2, ["m:dup", "e:dup"]])
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "1", address: "recado://local/same", depth: 0, state: "idle" },
          { id: "2", address: "recado://local/same", depth: 0, state: "busy" }
        ] }]
      })), () => root.service.snapshot !== null && root.service.snapshot.machines[0].agents.length === 2, () => {
        check("two agents with one address both show", contentOf(root.widget).entries.count, 3)
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "1", address: "recado://local/same", depth: 0, state: "idle" }
        ] }]
      })), () => root.service.snapshot.machines[0].agents.length === 1, () => {
        check("removing one duplicate agent leaves exactly the snapshot's rows",
          contentOf(root.widget).entries.count, 2)
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "a1", address: "", depth: 0, state: "idle", dir: "~/a" },
          { id: "a2", address: "recado://local/a2", depth: 0, state: "busy", dir: "~/b" }
        ] }]
      })), () => root.service.snapshot !== null && root.service.snapshot.machines[0].agents[0].address === ""
        && contentOf(root.widget) !== null && orderedAgentRows(root.widget).length === 2
        && orderedAgentRows(root.widget)[1].entryAddress === "recado://local/a2", () => {
        var c = contentOf(root.widget)
        var rows = orderedAgentRows(root.widget)
        check("an empty address is not highlighted before a selection",
          rows.map(row => hasCursorIn(row)).indexOf(true), -1)
        c.moveRequested(0, 1)
        var now = orderedAgentRows(root.widget)
        var first = now[0]
        check("Down from no selection selects the first agent",
          [c.cursor !== "", c.cursor === first.entryAddress, hasCursorIn(first), hasCursorIn(now[1])],
          [true, true, true, false])
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "d20", address: "recado://local/d20", depth: 20, state: "asking", dir: "~/deep" }
        ] }]
      })), () => root.service.snapshot !== null && root.service.snapshot.machines[0].agents[0].depth === 20
        && contentOf(root.widget) !== null && orderedAgentRows(root.widget).length === 1
        && rowText(root.widget, "recado://local/d20", "stateLabel") === "asking", () => {
        var row = orderedAgentRows(root.widget)[0]
        var state = firstNamed(row, "stateLabel")
        check("a row at depth 20 shows its state in full",
          [state.width > 0, state.text, state.truncated], [true, "asking", false])
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [
          { name: "box%2", status: "unreachable", error: "timeout", as_of: root.unreachableAsOf, agents: [] },
          { name: "box%3", status: "unreachable", error: "err %1 %2 %3", as_of: root.unreachableAsOf, agents: [] },
          { name: "box%1", status: "connecting", agents: [] }
        ]
      })), () => root.service.snapshot !== null && root.service.snapshot.machines.length === 3
        && contentOf(root.widget) !== null
        && orderedEntries(root.widget).filter(row => row.entryKind === "machine").length === 3, () => {
        var asOfTime = new Date(root.unreachableAsOf).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
        check("placeholders inside a Machine name or an error are shown as they are",
          orderedEntries(root.widget).filter(row => row.entryKind === "machine").map(row => textOf(row, "machineHeading")),
          ["box%2 · unreachable since " + asOfTime + ": timeout",
            "box%3 · unreachable since " + asOfTime + ": err %1 %2 %3",
            "box%1 · connecting"])
      })
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "nostate", address: "recado://local/nostate", depth: 0, dir: "~/x" }
        ] }]
      })), () => root.service.error === "invalid"
        || (root.service.condition === "ok" && root.service.snapshot !== null
          && root.service.snapshot.machines.length > 0
          && root.service.snapshot.machines[0].agents.length > 0
          && root.service.snapshot.machines[0].agents[0].id === "nostate"
          && rowOf(root.widget, "recado://local/nostate") !== null), () => {
        check("an agent with no state is accepted and counts as live",
          [root.service.condition, root.service.error, root.service.live], ["ok", "", 1])
        var row = rowOf(root.widget, "recado://local/nostate")
        check("an agent with no state shows -", row ? textOf(row, "stateLabel") : null, "-")
      })
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "hypr") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("ok")
        startService({
          retryMin: 60000,
          jumpTimeLimit: 5000,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null
        && Hyprland.toplevels && Hyprland.toplevels.values.length === 2, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, 6000)
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "brex", focusHistoryID: 2 },
          { address: "0xcafe", "class": "brex", focusHistoryID: 0 }
        ], { clients: 0.3 }))
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && !root.service.jumping
        && !root.widget.opened, () => {
        check("a jump reads the freshly focused brex window from Hyprland", root.raised,
          [{ wmClass: "brex", address: "0xcafe" }])
        check("a fresh window choice leaves no jump failure", root.service.jumpFailureKind, "")
      }, 4000)
      step(() => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 }
        ]))
        Hyprland.refreshToplevels()
      }, () => {
        var classes = root.hyprClasses()
        return classes.length === 2 && classes.every(c => c === "firefox")
      }, () => buttonOf(root.widget).pressed(Qt.LeftButton), 4000)
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 },
          { address: "0xdead", "class": "brex", focusHistoryID: 0 }
        ], { clients: 0.3 }))
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a2")
        root.savedCount = root.focusCount()
        root.raised = []
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && !root.service.jumping
        && !root.widget.opened, () => {
        check("a jump waits for a brex window the fresh answer brings", root.raised,
          [{ wmClass: "brex", address: "0xdead" }])
      }, 4000)
      step(() => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 },
          { address: "0xdead", "class": "brex", focusHistoryID: 1 }
        ]))
        Hyprland.refreshToplevels()
      }, () => {
        var classes = root.hyprClasses()
        return classes.length === 3 && classes.filter(c => c === "brex").length === 1
      }, () => buttonOf(root.widget).pressed(Qt.LeftButton), 4000)
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        // The fresh request is slow: a list with one brex window needs no answer.
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 },
          { address: "0xdead", "class": "brex", focusHistoryID: 1 }
        ], { clients: 2 }))
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        root.savedNow = Date.now()
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1
        && !root.service.jumping && !root.widget.opened, () => {
        check("a jump raises the one brex window at once without waiting for a fresh list",
          [root.raised, Date.now() - root.savedNow < 400, root.service.jumpFailureKind],
          [[{ wmClass: "brex", address: "0xdead" }], true, ""])
      }, 4000)
      step(() => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 },
          { address: "0xdead", "class": "firefox", focusHistoryID: 0 }
        ]))
        Hyprland.refreshToplevels()
      }, () => {
        var classes = root.hyprClasses()
        return classes.length === 3 && classes.every(c => c === "firefox")
      }, () => buttonOf(root.widget).pressed(Qt.LeftButton), 4000)
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        writeFile(hyprResponsesFile, hyprPayload([
          { address: "0xbeef", "class": "firefox", focusHistoryID: 0 },
          { address: "0xcafe", "class": "firefox", focusHistoryID: 0 },
          { address: "0xdead", "class": "firefox", focusHistoryID: 0 }
        ], { clients: 5 }))
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a3")
        root.savedCount = root.focusCount()
        root.raised = []
        root.savedNow = Date.now()
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1
        && root.service.jumpFailureKind === "no-window" && !root.service.jumping, () => {
        check("a jump waits a bounded time before it says no window was found",
          [root.widget.opened, textOf(contentOf(root.widget), "jumpFailure"),
            Date.now() - root.savedNow < 2500],
          [true, "no Rex window found", true])
      }, 2500)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "brex") {
      root.fakeWindows = [
        { "class": "firefox", address: "0x1", focusOrder: 0 },
        { "class": "brex", address: "0xbeef", focusOrder: 2 },
        { "class": "brex", address: "0xcafe", focusOrder: 1 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("ok")
        startService({
          retryMin: 60000,
          windowList: [
            { wmClass: "firefox", address: "0x1", focusOrder: 0 },
            { wmClass: "brex", address: "0xbeef", focusOrder: 2 },
            { wmClass: "brex", address: "0xcafe", focusOrder: 1 }
          ],
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && !root.service.jumping
        && !root.widget.opened, () => {
        check("a jump raises the most recently focused brex window", root.raised,
          [{ wmClass: "brex", address: "0xcafe" }])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "jumpmulti") {
      root.fakeWindows = [
        { "class": "firefox", address: "0x1", focusOrder: 0 },
        { "class": "brex", address: "0xbeef", focusOrder: 1 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("slow")
        startService({
          retryMin: 60000,
          jumpTimeLimit: 5000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
        extraWidget = makeWidgetOn(root.service)
      }, () => root.service !== null && root.service.condition === "ok"
        && root.widget !== null && root.extraWidget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        buttonOf(root.extraWidget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.extraWidget.opened && contentOf(root.extraWidget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        contentOf(root.extraWidget).closeRequested()
      }, 4000)
      step(() => {}, () => !root.extraWidget.opened, () =>
        check("closing another panel leaves the jump running",
          [root.service.jumping, root.widget.opened], [true, true]))
      step(() => contentOf(root.widget).closeRequested(), () => !root.widget.opened && !root.service.jumping, () => {})
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("closing the starting panel cancels its jump", probe.alive, false))
      step(() => {
        setFocusMode("late")
        buttonOf(root.widget).pressed(Qt.LeftButton)
        buttonOf(root.extraWidget).pressed(Qt.LeftButton)
      }, () => root.widget.opened && root.extraWidget.opened
        && contentOf(root.widget) !== null && contentOf(root.extraWidget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a2")
        root.savedCount = root.focusCount()
        root.raised = []
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && !root.service.jumping, () => {
        check("a jump closes only the panel it was started from",
          [root.widget.opened, root.extraWidget.opened, root.raised],
          [false, true, [{ wmClass: "brex", address: "0xbeef" }]])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "copy") {
      root.fakeWindows = [
        { "class": "brex", address: "0xbeef", focusOrder: 0 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setFocusMode("ok")
        setCopyMode("ok")
        setNotifyMode("ok")
        startService({
          retryMin: 60000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && namedIn(contentOf(root.widget), "entry").length === 8, () => {
        var c = contentOf(root.widget)
        root.savedCount = root.copyCalls()
        c.textKey("y", 0)
        c.textKey("Y", Qt.ShiftModifier)
      })
      step(() => { root.waitUntil = Date.now() + 150 }, () => Date.now() >= root.waitUntil, () => {
        var c = contentOf(root.widget)
        check("with nothing selected the copy keys copy nothing and say nothing",
          [root.copyCalls(), c.jumpFailureLabel.visible, c.jumpFailureText, c.cursor],
          [root.savedCount, false, "", ""])
      })
      step(() => {
        contentOf(root.widget).setCursor("recado://local/a1")
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        var c = contentOf(root.widget)
        check("y copies the selected address exactly, with no newline", root.copied(), "recado://local/a1")
        check("y passes the address as one argument of the copy command",
          [root.copyArgs().indexOf("recado://local/a1") >= 0, root.copyArgs().slice(-1)[0]],
          [true, "recado://local/a1"])
        check("y passes -- before the address to the copy command",
          root.copyArgs().slice(0, 3), ["2", "--", "recado://local/a1"])
        check("the copy command ran once", root.copyCalls(), root.savedCount + 1)
        check("copying keeps the panel open and the row selected",
          [root.widget.opened, c.cursor], [true, "recado://local/a1"])
        check("copying says Copied ADDRESS on one plain-text line",
          [c.jumpFailureText, c.jumpFailureLabel.visible,
            c.jumpFailureLabel.textFormat === Text.PlainText,
            c.jumpFailureLabel.text.indexOf("\n") < 0,
            c.jumpFailureLabel.wrapMode === Text.NoWrap],
          ["Copied recado://local/a1", true, true, true, true])
        check("a copied line is not the urgent error colour",
          Qt.colorEqual(c.jumpFailureLabel.color, Commons.Color.popups.text), true)
        check("copying runs no jump", [root.focusCount(), root.raised], [0, []])
        check("y sends one notification after the copy succeeds", root.notifyCalls(), root.savedNotify + 1)
        check("the notification names the copied address", root.notifyArgs().slice(-2),
          ["Address copied", "recado://local/a1"])
        check("the notification uses the robot glyph, lasts two seconds and stays out of history",
          [root.notifyOption("-g"), root.notifyOption("-t"), root.notifyHas("--transient")],
          ["󰚩", "2000", true])
        check("the first notification does not replace an earlier one", root.notifyHas("-r"), false)
      }, 4000)
      step(() => contentOf(root.widget).moveRequested(0, 1),
        () => contentOf(root.widget).cursor === "recado://local/a2", () => {
        var c = contentOf(root.widget)
        check("the next key clears the copied line",
          [c.jumpFailureLabel.visible, c.jumpFailureText], [false, ""])
      })
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a2"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("y copies a local agent with no upstream", root.copied(), "recado://local/a2")
        check("a second copy replaces the first notification",
          [root.notifyHas("-p"), root.notifyOption("-r"), root.notifyArgs().slice(-2)],
          [true, "41", ["Address copied", "recado://local/a2"]])
        contentOf(root.widget).setCursor("recado://local/a3")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a3"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("y copies a gone agent", root.copied(), "recado://local/a3")
        contentOf(root.widget).setCursor("recado://local/a4")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a4"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("y copies an unknown agent", root.copied(), "recado://local/a4")
        contentOf(root.widget).setCursor("recado://rpi/r1")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://rpi/r1"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("y copies an agent on another Machine as its address from here",
          root.copied(), "recado://rpi/r1")
        contentOf(root.widget).setCursor("recado://local/a1")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("Y", Qt.ShiftModifier)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado+upstream://inst/manager"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("Shift + Y copies the upstream address of a local agent",
          [root.copied(), root.copyCalls()], ["recado+upstream://inst/manager", root.savedCount + 1])
        check("Shift + Y sends the upstream notification",
          root.notifyArgs().slice(-2), ["Upstream address copied", "recado+upstream://inst/manager"])
        contentOf(root.widget).setCursor("recado://local/a3")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", Qt.ShiftModifier)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado+upstream://inst/gone"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("Shift + Y copies a gone local agent's upstream", root.copied(), "recado+upstream://inst/gone")
        contentOf(root.widget).setCursor("recado://local/a2")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("Y", Qt.ShiftModifier)
      }, () => contentOf(root.widget).jumpFailureText === "recado gave no upstream address for this agent", () => {
        var c = contentOf(root.widget)
        check("Shift + Y on a local agent without upstream copies nothing and says why",
          [root.copyCalls(), c.jumpFailureLabel.visible, c.jumpFailureText, root.notifyCalls()],
          [root.savedCount, true, "recado gave no upstream address for this agent", root.savedNotify])
        contentOf(root.widget).setCursor("recado://rpi/r1")
      }, 4000)
      step(() => {
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("Y", Qt.ShiftModifier)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado+upstream://rpi/ignored"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        var c = contentOf(root.widget)
        check("Shift + Y copies the upstream of an agent on another Machine",
          [root.copied(), root.copyCalls(), c.jumpFailureLabel.visible],
          ["recado+upstream://rpi/ignored", root.savedCount + 1, true])
        contentOf(root.widget).setCursor("recado://local/a1")
      }, 4000)
      step(() => {
        setCopyMode("fail")
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "could not copy the address", () => {
        var c = contentOf(root.widget)
        check("a failed copy stays open and says why",
          [root.widget.opened, c.jumpFailureLabel.visible, c.jumpFailureText],
          [true, true, "could not copy the address"])
        check("a failed copy does not say Copied",
          c.jumpFailureText.indexOf("Copied"), -1)
        check("a failed copy sends no notification", root.notifyCalls(), root.savedNotify)
        setCopyMode("ok")
      }, 4000)
      step(() => {
        root.service.copyCommand = root.fakeDir + "/no-such-copy"
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "could not copy the address", () => {
        check("a missing copy command says why and stays open",
          [root.widget.opened, contentOf(root.widget).jumpFailureText, root.notifyCalls()],
          [true, "could not copy the address", root.savedNotify])
        root.service.copyCommand = Quickshell.env("FAKE_COPY") || "wl-copy"
      }, 4000)
      step(() => {
        setNotifyMode("fail")
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        root.waitUntil = Date.now() + 150
      }, 4000)
      step(() => {}, () => Date.now() >= root.waitUntil, () => {
        var c = contentOf(root.widget)
        check("a notification that fails leaves the copied line and panel alone",
          [root.widget.opened, c.jumpFailureLabel.visible, c.jumpFailureText,
            root.service.noticeKindFor(root.widget), root.service.noticeDetailFor(root.widget)],
          [true, true, "Copied recado://local/a1", "copied", "recado://local/a1"])
        setNotifyMode("ok")
      })
      step(() => {
        root.service.notificationCommand = root.fakeDir + "/no-such-notify"
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1", () => {
        root.waitUntil = Date.now() + 150
      }, 4000)
      step(() => {}, () => Date.now() >= root.waitUntil, () => {
        var c = contentOf(root.widget)
        check("a missing notification command leaves the copied line and panel alone",
          [root.widget.opened, c.jumpFailureLabel.visible, c.jumpFailureText],
          [true, true, "Copied recado://local/a1"])
        root.service.notificationCommand = Quickshell.env("FAKE_NOTIFY") || "/usr/share/omarchy/bin/omarchy-notification-send"
      })
      step(() => {
        var injected = "recado://local/x;echo${IFS}pwned>" + root.fakeDir + "/pwned"
        root.savedText = injected
        writeFile(snapshotFile, JSON.stringify({
          v: 1, waiting: 0, asking: 0,
          machines: [{ name: "local", status: "ok", agents: [
            { id: "inject", address: injected, depth: 0, state: "idle", dir: "~/inject" }
          ] }]
        }))
      }, () => contentOf(root.widget).entries.count === 2
        && orderedAgentRows(root.widget).length === 1, () => {
        var rows = orderedAgentRows(root.widget)
        root.savedText = rows[0].entryAddress
        contentOf(root.widget).setCursor(root.savedText)
      })
      step(() => {
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      }, () => contentOf(root.widget).jumpFailureText === "Copied " + root.savedText
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("a copied address keeps spaces and shell characters exact",
          [root.copied(), root.copyArgs().slice(-1)[0], read(pwnedFile),
            root.notifyArgs().slice(-2)],
          [root.savedText, root.savedText, "", ["Address copied", root.savedText]])
        writeFile(snapshotFile, copyFixture())
      }, 4000)
      step(() => {
        root.savedText = "-recado://local/dash"
        writeFile(snapshotFile, JSON.stringify({
          v: 1, waiting: 0, asking: 0,
          machines: [{ name: "local", status: "ok", agents: [
            { id: "dash", address: root.savedText, depth: 0, state: "idle", dir: "~/dash" }
          ] }]
        }))
      }, () => orderedAgentRows(root.widget).length === 1, () => {
        var rows = orderedAgentRows(root.widget)
        contentOf(root.widget).setCursor(rows[0].entryAddress)
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied " + root.savedText
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("a dash-leading address is copied and notified as text",
          [root.copyArgs().slice(0, 3), root.copyArgs().slice(-1)[0], root.notifyArgs().slice(-2)],
          [["2", "--", root.savedText], root.savedText, ["Address copied", root.savedText]])
        writeFile(snapshotFile, copyFixture())
      }, 4000)
      step(() => {}, () => contentOf(root.widget).entries.count === 8, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedNotify = root.notifyCalls()
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a2"), "agentMouse")
        mouse.clicked({ button: Qt.RightButton })
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a2"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        var c = contentOf(root.widget)
        check("a right click selects the row and copies its address without jumping",
          [c.cursor, root.copied(), root.focusCount(), root.raised, root.widget.opened],
          ["recado://local/a2", "recado://local/a2", 0, [], true])
        check("a right click sends the address notification",
          root.notifyArgs().slice(-2), ["Address copied", "recado://local/a2"])
        c.closeRequested()
      }, 4000)
      step(() => {}, () => !root.widget.opened, () => {
        check("closing clears the copied line and the notice",
          [root.service.noticeKindFor(root.widget), root.service.noticeDetailFor(root.widget)], ["", ""])
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        check("reopening shows no old copy line",
          [c.jumpFailureLabel.visible, c.jumpFailureText], [false, ""])
        root.savedCount = root.focusCount()
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a1"), "agentMouse")
        mouse.clicked({ button: Qt.LeftButton })
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && !root.widget.opened, () => {
        check("a left click on a row still jumps and closes the panel",
          [root.focusLines()[root.savedCount], root.raised, root.widget.opened],
          ["run|focus|--|recado://local/a1", [{ wmClass: "brex", address: "0xbeef" }], false])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "copyrace") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("race")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        c.setCursor("recado://local/a1")
        c.textKey("y", 0)
      })
      step(() => {}, () => root.copyCalls() === root.savedCount + 1, () => {
        contentOf(root.widget).setCursor("recado://local/a2")
        contentOf(root.widget).textKey("y", 0)
        root.waitUntil = Date.now() + 600
      }, 4000)
      step(() => {}, () => Date.now() >= root.waitUntil && root.copyCalls() === root.savedCount + 2
        && root.notifyCalls() === root.savedNotify + 1, () => {
        var c = contentOf(root.widget)
        check("two copies in quick succession keep the second one",
          [root.copyCalls(), root.service.copyPending, c.jumpFailureText, c.jumpFailureLabel.visible],
          [root.savedCount + 2, false, "Copied recado://local/a2", true])
        check("the second copy is what lands in the clipboard", root.copied(), "recado://local/a2")
        check("the first copy's result never replaces the second",
          [root.service.noticeKindFor(root.widget), root.service.noticeDetailFor(root.widget)],
          ["copied", "recado://local/a2"])
        check("a replaced copy sends no notification of its own",
          [root.notifyCalls() - root.savedNotify, root.notifyArgs().slice(-2)],
          [1, ["Address copied", "recado://local/a2"]])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "copytimeout") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("hang")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        check("a copy may run for 5 s before it is stopped", root.service.copyTimeLimit, 5000)
        root.service.copyTimeLimit = 300
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "could not copy the address", () => {
        var c = contentOf(root.widget)
        root.savedPid = Number(root.copyPids()[root.copyPids().length - 1])
        check("a hung copy is stopped and says it failed",
          [c.jumpFailureLabel.visible, c.jumpFailureText, root.service.copyPending],
          [true, "could not copy the address", false])
        check("a hung copy sends no notification", root.notifyCalls(), root.savedNotify)
      }, 2000)
      step(() => probe.check(root.savedPid, 1000), () => probe.done, () =>
        check("a copy that hangs is stopped", probe.alive, false))
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "notifytimeout") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("ok")
        setNotifyMode("hang")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        check("a notification may run for 5 s before it is stopped", root.service.notifyTimeLimit, 5000)
        root.service.notifyTimeLimit = 300
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedNotify = root.notifyCalls()
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1"
        && root.notifyCalls() === root.savedNotify + 1 && root.notifyPids().length > 0, () => {
        root.savedPid = Number(root.notifyPids()[0])
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a2")
        setNotifyMode("ok")
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a2"
        && root.notifyCalls() === root.savedNotify + 2, () => {
        var c = contentOf(root.widget)
        check("the latest copy gets its notification after a hung one is stopped",
          [root.notifyCalls(), root.notifyArgs().slice(-2)],
          [root.savedNotify + 2, ["Address copied", "recado://local/a2"]])
        check("a hung notification leaves copying and the panel alone",
          [c.jumpFailureLabel.visible, c.jumpFailureText, root.widget.opened,
            root.service.copyPending, root.copied()],
          [true, "Copied recado://local/a2", true, false, "recado://local/a2"])
      }, 4000)
      step(() => probe.check(root.savedPid, 1000), () => probe.done, () =>
        check("a notification that hangs is stopped", probe.alive, false))
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "notifydestroy") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("ok")
        setNotifyMode("hang")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1"
        && root.notifyPids().length === 1, () => {
        root.savedPid = Number(root.notifyPids()[0])
        root.stopCurrent()
      }, 4000)
      step(() => probe.check(root.savedPid, 1000), () => probe.done, () =>
        check("destroying the plugin stops a running notification", probe.alive, false))
      return
    }

    if (root.scenario === "copyclose") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("hang")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        c.textKey("y", 0)
      })
      step(() => {}, () => root.copyPids().length > 0 && root.service.copyPending, () => {
        root.savedPid = Number(root.copyPids()[0])
        root.savedNotify = root.notifyCalls()
        contentOf(root.widget).closeRequested()
      }, 4000)
      step(() => {}, () => !root.widget.opened && !root.service.copyPending, () => {
        check("closing the panel clears a pending copy",
          [root.service.copyPending, root.service.noticeKindFor(root.widget)], [false, ""])
        check("closing the panel cancels the notification", root.notifyCalls(), root.savedNotify)
      })
      step(() => probe.check(root.savedPid, 1000), () => probe.done, () =>
        check("closing the panel stops a hung copy", probe.alive, false))
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "copydetach") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("detach")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1"
        && root.copyChildren().length === 1, () => {
        root.savedChildPid = Number(root.copyChildren()[0])
        check("a finished copy leaves its clipboard child behind",
          [root.copied(), root.copyPids().length], ["recado://local/a1", 1])
      }, 4000)
      step(() => probe.check(root.savedChildPid, 300), () => probe.done, () =>
        check("a finished copy's child keeps running", probe.alive, true))
      step(() => { root.stopCurrent(); root.waitUntil = Date.now() + 200 }, () => Date.now() >= root.waitUntil, () => {})
      step(() => probe.check(root.savedChildPid, 300), () => probe.done, () =>
        check("destroying the plugin never stops a finished copy's child", probe.alive, true))
      return
    }

    if (root.scenario === "copyupstream") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, upstreamFixture())
        setCopyMode("ok")
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && orderedAgentRows(root.widget).length === 6, () => {
        var c = contentOf(root.widget)
        root.savedCount = root.copyCalls()
        root.savedNotify = root.notifyCalls()
        c.setCursor("recado://local/m")
        c.textKey("Y", Qt.ShiftModifier)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado+upstream://inst/m"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("Shift + Y copies an upstream whenever the agent has one",
          [root.copied(), root.copyCalls()], ["recado+upstream://inst/m", root.savedCount + 1])
        check("Shift + Y notifies the upstream address as its body",
          root.notifyArgs().slice(-2), ["Upstream address copied", "recado+upstream://inst/m"])
        var c = contentOf(root.widget)
        c.setCursor("recado://rpi/s1")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "upstream addresses are only for this machine's agents", () => {
        var c = contentOf(root.widget)
        check("an agent shown here whose address is on another Machine says why",
          [root.copyCalls(), c.jumpFailureLabel.visible, c.jumpFailureText],
          [root.savedCount + 1, true, "upstream addresses are only for this machine's agents"])
        c.setCursor("recado://rpi/s4")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "upstream addresses are only for this machine's agents", () => {
        var c = contentOf(root.widget)
        check("an agent with a remote address and no tag says why",
          [root.copyCalls(), c.jumpFailureText],
          [root.savedCount + 1, "upstream addresses are only for this machine's agents"])
        c.setCursor("recado://rpi/r")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "upstream addresses are only for this machine's agents", () => {
        var c = contentOf(root.widget)
        check("an agent with no upstream on another Machine says why",
          [root.copyCalls(), c.jumpFailureText],
          [root.savedCount + 1, "upstream addresses are only for this machine's agents"])
        c.setCursor("recado://local/s2")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado+upstream://inst/s2"
        && root.notifyCalls() === root.savedNotify + 2, () => {
        check("Shift + Y copies an upstream even when shown under another Machine",
          [root.copied(), root.copyCalls()], ["recado+upstream://inst/s2", root.savedCount + 2])
        check("that upstream copy sends the upstream notification",
          root.notifyArgs().slice(-2), ["Upstream address copied", "recado+upstream://inst/s2"])
        var c = contentOf(root.widget)
        c.setCursor("recado://local/s3")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "recado gave no upstream address for this agent", () => {
        var c = contentOf(root.widget)
        check("an agent of this machine with no upstream gets the no-upstream text",
          [root.copyCalls(), c.jumpFailureLabel.visible, c.jumpFailureText, root.notifyCalls()],
          [root.savedCount + 2, true, "recado gave no upstream address for this agent", root.savedNotify + 2])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "copyisolate") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, copyFixture())
        setCopyMode("ok")
        startService({ retryMin: 60000 })
        widget = makeWidget()
        extraWidget = makeWidgetOn(root.service)
      }, () => root.service !== null && root.service.condition === "ok"
        && root.widget !== null && root.extraWidget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
        buttonOf(root.extraWidget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && root.extraWidget.opened
        && contentOf(root.widget) !== null && contentOf(root.extraWidget) !== null, () => {
        var c1 = contentOf(root.widget)
        c1.setCursor("recado://local/a1")
        c1.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copied recado://local/a1", () => {
        check("a copy line shows only in the panel that copied",
          [contentOf(root.widget).jumpFailureText, contentOf(root.extraWidget).jumpFailureText,
            contentOf(root.extraWidget).jumpFailureLabel.visible],
          ["Copied recado://local/a1", "", false])
        var c2 = contentOf(root.extraWidget)
        c2.setCursor("recado://local/a2")
        c2.textKey("y", 0)
      }, 4000)
      step(() => {}, () => contentOf(root.extraWidget).jumpFailureText === "Copied recado://local/a2", () => {
        check("copy lines of two panels stay apart",
          [contentOf(root.widget).jumpFailureText, contentOf(root.extraWidget).jumpFailureText],
          ["Copied recado://local/a1", "Copied recado://local/a2"])
        contentOf(root.extraWidget).closeRequested()
      }, 4000)
      step(() => {}, () => !root.extraWidget.opened, () => {
        check("closing another panel leaves a copied line alone",
          contentOf(root.widget).jumpFailureText, "Copied recado://local/a1")
        contentOf(root.widget).closeRequested()
      })
      step(() => {}, () => !root.widget.opened, () =>
        check("closing the copied panel clears its line",
          [root.service.noticeKindFor(root.widget), root.service.noticeKindFor(root.extraWidget)], ["", ""]))
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "panelfailure") {
      root.fakeWindows = [
        { "class": "brex", address: "0xbeef", focusOrder: 0 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("gone")
        startService({
          retryMin: 60000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
        extraWidget = makeWidgetOn(root.service)
      }, () => root.service !== null && root.service.condition === "ok"
        && root.widget !== null && root.extraWidget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        buttonOf(root.extraWidget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.extraWidget.opened && contentOf(root.extraWidget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1
        && root.service.jumpFailureKind === "recado" && !root.service.jumping, () => {
        var c1 = contentOf(root.widget)
        var c2 = contentOf(root.extraWidget)
        check("a failed jump shows its reason only in the panel it was started from",
          [c1.jumpFailureText, c2.jumpFailureText, textOf(c1, "jumpFailure"), c2.jumpFailureLabel.visible],
          ["agent recado://local/a1 is gone", "", "agent recado://local/a1 is gone", false])
      }, 4000)
      step(() => contentOf(root.extraWidget).moveRequested(0, 1),
        () => contentOf(root.extraWidget).cursor === "recado://local/a1", () => {
        check("a key in another panel leaves the failed jump line alone",
          contentOf(root.widget).jumpFailureText, "agent recado://local/a1 is gone")
      })
      step(() => contentOf(root.extraWidget).closeRequested(), () => !root.extraWidget.opened, () => {
        var c1 = contentOf(root.widget)
        check("closing another panel leaves the failed jump line alone",
          [c1.jumpFailureText, textOf(c1, "jumpFailure")],
          ["agent recado://local/a1 is gone", "agent recado://local/a1 is gone"])
      })
      step(() => contentOf(root.widget).closeRequested(), () => !root.widget.opened, () => {
        check("closing the failing panel clears its line",
          [root.service.jumpFailureKind, root.service.jumpFailureDetail], ["", ""])
      })
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "jumpstop") {
      root.fakeWindows = [
        { "class": "brex", address: "0xbeef", focusOrder: 0 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("tree")
        startService({
          retryMin: 60000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.savedChildCount = root.focusChildren().length
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping
        && root.focusChildren().length > root.savedChildCount, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        root.savedChildPid = Number(root.focusChildren()[root.focusChildren().length - 1])
        contentOf(root.widget).closeRequested()
      }, 4000)
      step(() => {}, () => !root.widget.opened && !root.service.jumping, () => {})
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("closing the panel stops recado focus", probe.alive, false))
      step(() => probe.check(root.savedChildPid, 3000), () => probe.done, () =>
        check("closing the panel stops what recado focus started", probe.alive, false))
      step(() => {
        setFocusMode("tree")
        root.service.jumpTimeLimit = 500
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.savedChildCount = root.focusChildren().length
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping
        && root.focusChildren().length > root.savedChildCount, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        root.savedChildPid = Number(root.focusChildren()[root.focusChildren().length - 1])
      }, 4000)
      step(() => {}, () => root.service.jumpFailureKind === "timeout" && !root.service.jumping, () =>
        check("a timed out jump is reported", root.service.jumpFailureKind, "timeout"), 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("a timed out jump stops recado focus", probe.alive, false))
      step(() => probe.check(root.savedChildPid, 3000), () => probe.done, () =>
        check("a timed out jump stops what recado focus started", probe.alive, false))
      step(() => {
        setFocusMode("tree")
        root.service.jumpTimeLimit = 5000
        root.savedCount = root.focusCount()
        root.savedChildCount = root.focusChildren().length
        root.raised = []
        contentOf(root.widget).setCursor("recado://local/a1")
        contentOf(root.widget).activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping
        && root.focusChildren().length > root.savedChildCount, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        root.savedChildPid = Number(root.focusChildren()[root.focusChildren().length - 1])
        root.stopCurrent()
      }, 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("destroying the plugin stops recado focus", probe.alive, false))
      step(() => probe.check(root.savedChildPid, 3000), () => probe.done, () =>
        check("destroying the plugin stops what recado focus started", probe.alive, false))
      step(() => { root.waitUntil = Date.now() + 200 }, () => Date.now() >= root.waitUntil, () =>
        check("a destroyed plugin raises no late window", root.raised, []), 2000)
      return
    }

    if (root.scenario === "jumpcancel") {
      root.fakeWindows = [
        { "class": "firefox", address: "0x1", focusOrder: 0 },
        { "class": "brex", address: "0xbeef", focusOrder: 1 }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("slow")
        startService({
          retryMin: 60000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        setFocusMode("ok")
      })
      step(() => {
        var c = contentOf(root.widget)
        c.closeRequested()
        buttonOf(root.widget).pressed(Qt.LeftButton)
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).setCursor("recado://local/a2")
        contentOf(root.widget).activateCursor()
      }, () => root.focusCount() === root.savedCount + 1 && !root.service.jumping
        && !root.widget.opened, () => {
        check("a jump asked for right after a cancelled one runs once the old process ends",
          root.focusLines()[root.savedCount], "run|focus|--|recado://local/a2")
        check("the queued jump raises the window and closes the panel it came from",
          [root.raised, root.widget.opened, root.service.jumpFailureKind],
          [[{ wmClass: "brex", address: "0xbeef" }], false, ""])
      }, 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("the cancelled jump process is gone once the queued one ran", probe.alive, false))
      step(() => {
        root.service.jumpTimeLimit = 5000
        setFocusMode("slow")
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        c.activateCursor()
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        setFocusMode("ok")
      })
      step(() => {
        var c = contentOf(root.widget)
        c.closeRequested()
        buttonOf(root.widget).pressed(Qt.LeftButton)
        contentOf(root.widget).setCursor("recado://local/a2")
        contentOf(root.widget).activateCursor()
        contentOf(root.widget).closeRequested()
      })
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () => {
        check("a queued jump is cancelled when the panel closes before the old process ends",
          root.focusCount(), root.savedCount + 1)
        check("the cancelled queued jump raises no window and leaves the panel closed",
          [root.raised, root.service.jumping, root.widget.opened], [[], false, false])
      })
      step(() => { root.waitUntil = Date.now() + 300 }, () => Date.now() >= root.waitUntil, () =>
        check("a cancelled queued jump never starts", root.focusCount(), root.savedCount + 1), 2000)
      // A queued jump first looks after 20 ms whether the old process has ended,
      // so a limit of 5 ms is up while it still waits.
      step(() => {
        setFocusMode("slow")
        root.savedCount = root.focusCount()
        root.service.jump("recado://local/a1")
      }, () => root.focusCount() === root.savedCount + 1, () => {
        setFocusMode("ok")
        root.service.cancelJump()
        root.service.jumpTimeLimit = 5
        root.service.jump("recado://local/a2")
        // Only the wait has the short limit: were it not bounded, the jump would work.
        root.service.jumpTimeLimit = 5000
      }, 4000)
      step(() => { root.waitUntil = Date.now() + 300 }, () => Date.now() >= root.waitUntil, () =>
        check("a queued jump waits only up to the time limit, and then never starts",
          [root.service.jumping, root.service.jumpFailureKind, root.focusCount()],
          [false, "timeout", root.savedCount + 1]), 2000)
      step(() => {
        root.service.jump("recado://local/a3")
      }, () => root.focusCount() === root.savedCount + 2 && !root.service.jumping, () =>
        check("the next jump works after a queued one timed out",
          [root.focusLines()[root.savedCount + 1], root.service.jumpFailureKind], ["run|focus|--|recado://local/a3", ""]), 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "jump") {
      root.fakeWindows = [
        { "class": "firefox", address: "0x1", focusOrder: 0 },
        { "class": "brex", address: "0xbeef", focusOrder: 2, workspace: "5" }
      ]
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        setFocusMode("ok")
        startService({
          retryMin: 60000,
          windowList: root.fakeWindowList,
          windowRaiser: root.fakeRaiseWindow
        })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null, () => {
        check("a jump may run for 15 s before it is stopped", root.service.jumpTimeLimit, 15000)
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null, () => {
        check("the panel starts with no selection", contentOf(root.widget).cursor, "")
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => true, () => {
        check("Enter with nothing selected does nothing",
          [contentOf(root.widget).cursor, root.focusCount()], ["", root.savedCount])
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a2"), "agentMouse")
        mouse.entered()
      })
      step(() => {}, () => true, () => {
        check("entering a row without moving the mouse does not select it",
          contentOf(root.widget).cursor, "")
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a2"), "agentMouse")
        mouse.positionChanged(null)
      })
      step(() => {}, () => true, () => {
        check("a hover selects a row when the mouse moves", contentOf(root.widget).cursor, "recado://local/a2")
        root.savedCount = root.focusCount()
        root.raised = []
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a3"), "agentMouse")
        mouse.clicked({ button: Qt.LeftButton })
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && !root.widget.opened, () => {
        check("a click on a row runs recado focus with the address as one argument",
          root.focusLines()[root.savedCount], "run|focus|--|recado://local/a3")
        check("a working jump raises the brex window wherever it is",
          root.raised, [{ wmClass: "brex", address: "0xbeef" }])
        check("a working jump closes the panel", root.widget.opened, false)
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, 4000)
      step(() => {}, () => root.widget.opened && contentOf(root.widget).cursor === "", () => {
        check("reopening clears the selection", contentOf(root.widget).cursor, "")
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        check("Down selects the first agent", contentOf(root.widget).cursor, "recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && !root.widget.opened, () => {
        check("Enter on the selected row runs recado focus",
          root.focusLines()[root.savedCount], "run|focus|--|recado://local/a1")
        check("Enter raises the window and closes the panel",
          [root.raised, root.widget.opened], [[{ wmClass: "brex", address: "0xbeef" }], false])
      }, 4000)
      step(() => {
        root.fakeWindows = [{ "class": "brex-other", address: "0x2" }]
        buttonOf(root.widget).pressed(Qt.LeftButton)
      }, () => root.widget.opened && contentOf(root.widget).cursor === "", () => {
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "no-window", () => {
        var c = contentOf(root.widget)
        check("with no brex window the panel stays open and says so",
          [root.widget.opened, textOf(c, "jumpFailure"), root.raised],
          [true, "no Rex window found", []])
        check("the failure line is plain text and one line",
          [c.jumpFailureLabel.textFormat === Text.PlainText,
            c.jumpFailureLabel.text.indexOf("\n") < 0,
            c.jumpFailureLabel.wrapMode === Text.NoWrap], [true, true, true])
      }, 4000)
      step(() => {
        root.fakeWindows = [{ "class": "brex", address: "0xbeef", focusOrder: 1 }]
        setFocusMode("gone")
        root.savedCount = root.focusCount()
        root.raised = []
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a2"), "agentMouse")
        mouse.clicked({ button: Qt.LeftButton })
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        var c = contentOf(root.widget)
        check("a click selects the row and runs focus even when it fails",
          [c.cursor, root.focusLines()[root.savedCount]],
          ["recado://local/a2", "run|focus|--|recado://local/a2"])
        check("a failed jump stays open with recado's reason and no prefix",
          [root.widget.opened, textOf(c, "jumpFailure"), root.raised],
          [true, "agent recado://local/a2 is gone", []])
        check("the failed jump message is one plain-text line",
          [c.jumpFailureLabel.textFormat === Text.PlainText,
            c.jumpFailureLabel.text.indexOf("\n") < 0,
            c.jumpFailureLabel.wrapMode === Text.NoWrap], [true, true, true])
      }, 4000)
      step(() => contentOf(root.widget).moveRequested(0, 1),
        () => root.service.jumpFailureKind === "", () => {
        var c = contentOf(root.widget)
        check("the next key clears the failure",
          [c.cursor, c.jumpFailureLabel.visible, c.jumpFailureLabel.text],
          ["recado://local/a3", false, ""])
      })
      step(() => {
        setFocusMode("multiline")
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        var c = contentOf(root.widget)
        check("recado's reason is one plain line without the prefix",
          [c.jumpFailureLabel.text, c.jumpFailureLabel.text.indexOf("\n")],
          ["first line second line", -1])
      }, 4000)
      step(() => contentOf(root.widget).closeRequested(),
        () => !root.widget.opened && root.service.jumpFailureKind === "", () => {
        check("closing clears the failed jump message",
          [root.widget.opened, root.service.jumpFailureKind, root.service.jumpFailureDetail], [false, "", ""])
      })
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton), () => root.widget.opened, () => {
        var c = contentOf(root.widget)
        check("reopening shows no old failure",
          [c.jumpFailureLabel.visible, c.jumpFailureLabel.text], [false, ""])
        contentOf(root.widget).handleKey({ key: Qt.Key_End, accepted: false })
      })
      step(() => {
        setFocusMode("remote")
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("a row on another Machine is passed to recado focus for its reason",
          [root.focusLines()[root.savedCount], textOf(contentOf(root.widget), "jumpFailure")],
          ["run|focus|--|recado://rpi/r1",
            "agent recado://rpi/r1 is on Machine rpi; recado cannot show agents of other Machines yet"])
      }, 4000)
      step(() => writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 0, asking: 0,
        machines: [{ name: "local", status: "ok", agents: [
          { id: "gone1", address: "recado://local/gone1", depth: 0, state: "gone", dir: "~/gone" },
          { id: "unk1", address: "recado://local/unk1", depth: 0, state: "unknown", dir: "~/unk" },
          { id: "rem1", address: "recado://rpi/rem1", depth: 0, state: "busy", dir: "/srv/rem" }
        ] }]
      })), () => contentOf(root.widget).entries.count === 4, () => {
        setFocusMode("gone")
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("a gone row is passed to recado focus for its reason",
          [contentOf(root.widget).cursor, root.focusLines()[root.savedCount],
            textOf(contentOf(root.widget), "jumpFailure")],
          ["recado://local/gone1", "run|focus|--|recado://local/gone1",
            "agent recado://local/gone1 is gone"])
      }, 4000)
      step(() => contentOf(root.widget).moveRequested(0, 1),
        () => contentOf(root.widget).cursor === "recado://local/unk1", () => {
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("an unknown row is passed to recado focus for its reason",
          [contentOf(root.widget).cursor, root.focusLines()[root.savedCount]],
          ["recado://local/unk1", "run|focus|--|recado://local/unk1"])
      }, 4000)
      step(() => {
        var injected = "recado://local/x;echo${IFS}pwned>" + root.fakeDir + "/pwned"
        root.savedText = injected
        writeFile(snapshotFile, JSON.stringify({
          v: 1, waiting: 0, asking: 0,
          machines: [{ name: "local", status: "ok", agents: [
            { id: "spaced", address: "recado://local/space case", depth: 0, state: "idle", dir: "~/space" },
            { id: "inject", address: injected, depth: 0, state: "idle", dir: "~/inject" }
          ] }]
        }))
      }, () => contentOf(root.widget).entries.count === 3, () => {
        setFocusMode("gone")
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("an address with a space arrives as one argument",
          root.focusLines()[root.savedCount], "run|focus|--|recado://local/space case")
      }, 4000)
      step(() => contentOf(root.widget).moveRequested(0, 1),
        () => contentOf(root.widget).cursor === root.savedText, () => {
        root.savedCount = root.focusCount()
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("an address never goes through a shell string",
          [root.focusLines()[root.savedCount], read(pwnedFile)],
          ["run|focus|--|" + root.savedText, ""])
      }, 4000)
      step(() => {
        root.savedCount = root.focusCount()
        root.service.jump("--help")
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("an address that begins with a dash is not read as an option",
          root.focusLines()[root.savedCount], "run|focus|--|--help")
        setFocusMode("long")
      }, 4000)
      step(() => {
        root.savedCount = root.focusCount()
        root.service.jump("recado://local/a1")
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumpFailureKind === "recado", () => {
        check("a long reason for a failed jump is cut", root.service.jumpFailureDetail, "0".repeat(200))
        root.service.cancelJump()
      }, 4000)
      step(() => writeFile(snapshotFile, panelFixtureA()),
        () => contentOf(root.widget).entries.count === 8, () => {
        root.service.jumpTimeLimit = 2500
        root.fakeWindows = [{ "class": "brex", address: "0xbeef", focusOrder: 1 }]
        setFocusMode("slow")
        contentOf(root.widget).handleKey({ key: Qt.Key_Home, accepted: false })
        check("Home selects the first row before a slow jump",
          contentOf(root.widget).cursor, "recado://local/a1")
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        var c = contentOf(root.widget)
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        c.activateRequested(0)
        var mouse = firstNamed(rowOf(root.widget, "recado://local/a3"), "agentMouse")
        mouse.clicked({ button: Qt.LeftButton })
        check("another Enter or click while a jump runs starts no second focus",
          [root.focusCount(), c.cursor], [root.savedCount + 1, "recado://local/a1"])
        c.moveRequested(0, 1)
        check("the panel stays usable while a jump runs",
          [root.widget.opened, c.cursor], [true, "recado://local/a2"])
      }, 4000)
      step(() => contentOf(root.widget).closeRequested(),
        () => !root.widget.opened && !root.service.jumping, () =>
        check("closing the panel cancels the running jump",
          [root.service.jumping, root.service.jumpFailureKind], [false, ""]))
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("closing the panel during a jump leaves no process behind", probe.alive, false))
      step(() => { root.waitUntil = Date.now() + 200 }, () => Date.now() >= root.waitUntil, () =>
        check("a cancelled jump raises no window", root.raised, []), 2000)
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton),
        () => root.widget.opened && contentOf(root.widget).cursor === "", () => {
        setFocusMode("late")
        root.service.jumpTimeLimit = 2500
        contentOf(root.widget).handleKey({ key: Qt.Key_Home, accepted: false })
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        contentOf(root.widget).closeRequested()
      }, 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("closing the panel stops a late jump process", probe.alive, false))
      step(() => { root.waitUntil = Date.now() + 900 }, () => Date.now() >= root.waitUntil, () =>
        check("a late result neither reopens the panel nor raises a window",
          [root.widget.opened, root.raised, root.service.jumping, root.service.jumpFailureKind],
          [false, [], false, ""]), 3000)
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton),
        () => root.widget.opened && contentOf(root.widget).cursor === "", () => {
        setFocusMode("slow")
        root.service.jumpTimeLimit = 800
        contentOf(root.widget).handleKey({ key: Qt.Key_Home, accepted: false })
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      })
      step(() => {}, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
      }, 4000)
      step(() => {}, () => root.service.jumpFailureKind === "timeout" && !root.service.jumping, () => {
        var c = contentOf(root.widget)
        check("a jump past its time limit is stopped and counts as failed",
          [root.widget.opened, textOf(c, "jumpFailure"), root.raised, root.focusCount()],
          [true, "recado took too long", [], root.savedCount + 1])
      }, 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("a timed out jump leaves no process behind", probe.alive, false))
      step(() => {
        setFocusMode("slow")
        root.service.jumpTimeLimit = 2500
        root.savedCount = root.focusCount()
        root.raised = []
        contentOf(root.widget).activateRequested(0)
      }, () => root.focusCount() === root.savedCount + 1 && root.service.jumping, () => {
        root.savedPid = Number(root.focusPids()[root.focusPids().length - 1])
        root.stopCurrent()
      }, 4000)
      step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
        check("destroying the plugin during a jump leaves no process behind", probe.alive, false))
      step(() => { root.waitUntil = Date.now() + 300 }, () => Date.now() >= root.waitUntil, () =>
        check("a destroyed plugin raises no late window", root.raised, []), 2000)
      return
    }

    if (root.scenario === "jumpmissing") {
      step(() => {
        startService({ retryMin: 60000 })
      }, () => root.service !== null && root.service.condition === "error" && root.service.error === "missing", () => {
        root.service.snapshot = {
          v: 1, waiting: 1, asking: 0,
          machines: [{ name: "local", status: "ok", agents: [
            { id: "a1", address: "recado://local/a1", depth: 0, state: "idle", waiting: true, dir: "~/x" }
          ] }]
        }
      }, 4000)
      step(() => {
        widget = makeWidget()
      }, () => root.widget !== null && root.service.condition === "ok", () => {
        buttonOf(root.widget).pressed(Qt.LeftButton)
      })
      step(() => {}, () => root.widget.opened && contentOf(root.widget) !== null
        && contentOf(root.widget).entries.count === 2, () => {
        contentOf(root.widget).moveRequested(0, 1)
      })
      step(() => {
        contentOf(root.widget).activateRequested(0)
      }, () => root.service.jumpFailureKind === "missing", () => {
        var c = contentOf(root.widget)
        check("a missing recado gives the same reason as the icon",
          [textOf(c, "jumpFailure"), root.widget.opened], ["recado is not installed", true])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "spanish") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null)
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton),
        () => root.widget.opened && contentOf(root.widget) !== null
          && namedIn(contentOf(root.widget), "entry").length === 8, () => {
        var c = contentOf(root.widget)
        check("the summary and Machine headings speak Spanish",
          [textOf(c, "summary"),
            orderedEntries(root.widget).filter(row => row.entryKind === "machine").map(row => textOf(row, "machineHeading"))],
          ["2 esperando por ti", ["Este equipo", "rpi"]])
        check("agent states and the subagent tag speak Spanish",
          [orderedTexts(root.widget, "agent", "stateLabel"),
            rowText(root.widget, "recado://local/a5", "tagLabel")],
          [["ocupado", "esperando", "preguntando", "inactivo", "compacting", "ocupado"],
            "@box Subagente"])
        c.setCursor("recado://local/a1")
        root.savedNotify = root.notifyCalls()
        c.textKey("y", 0)
      })
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copiado recado://local/a1"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        var c = contentOf(root.widget)
        check("the copied line speaks Spanish", c.jumpFailureText, "Copiado recado://local/a1")
        check("the copied notification speaks Spanish", root.notifyArgs().slice(-2),
          ["Dirección copiada", "recado://local/a1"])
        c.setCursor("recado://local/a2")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "recado no dio ninguna dirección upstream para este agente", () => {
        var c = contentOf(root.widget)
        check("a local agent without upstream says why in Spanish",
          c.jumpFailureText, "recado no dio ninguna dirección upstream para este agente")
        c.setCursor("recado://rpi/r1")
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "las direcciones upstream son solo para los agentes de este equipo", () => {
        check("the upstream Machine reason speaks Spanish",
          contentOf(root.widget).jumpFailureText,
          "las direcciones upstream son solo para los agentes de este equipo")
        writeFile(snapshotFile, copyFixture())
      }, 4000)
      step(() => {}, () => rowOf(root.widget, "recado://rpi/r2") !== null, () => {
        var c = contentOf(root.widget)
        c.setCursor("recado://local/a1")
        root.savedNotify = root.notifyCalls()
        c.textKey("Y", Qt.ShiftModifier)
      }, 4000)
      step(() => {}, () => contentOf(root.widget).jumpFailureText === "Copiado recado+upstream://inst/manager"
        && root.notifyCalls() === root.savedNotify + 1, () => {
        check("the upstream notification speaks Spanish", root.notifyArgs().slice(-2),
          ["Dirección upstream copiada", "recado+upstream://inst/manager"])
      }, 4000)
      step(() => root.stopCurrent(), () => true)
      return
    }

    if (root.scenario === "mirror") {
      step(() => {
        writeFile(modeFile, "normal")
        writeFile(snapshotFile, panelFixtureA())
        startService({ retryMin: 60000 })
        widget = makeWidget()
      }, () => root.service !== null && root.service.condition === "ok" && root.widget !== null)
      step(() => buttonOf(root.widget).pressed(Qt.LeftButton),
        () => root.widget.opened && contentOf(root.widget) !== null
          && namedIn(contentOf(root.widget), "entry").length === 8, () => {
        var c = contentOf(root.widget)
        check("RTL locales mirror the panel and its children",
          [c.mirrored, c.LayoutMirroring.enabled, c.LayoutMirroring.childrenInherit], [true, true, true])
        var a1 = rowOf(root.widget, "recado://local/a1")
        var a2 = rowOf(root.widget, "recado://local/a2")
        var state1 = firstNamed(a1, "stateLabel")
        var state2 = firstNamed(a2, "stateLabel")
        check("RTL mirrors the columns and the indentation",
          [xIn(state1, c) > xIn(firstNamed(a1, "dirLabel"), c),
            xIn(firstNamed(a1, "dirLabel"), c) > xIn(firstNamed(a1, "ageLabel"), c),
            xIn(state2, c) + state2.width < xIn(state1, c) + state1.width], [true, true, true])
        check("RTL aligns text to the other side and elides the other end",
          [firstNamed(c, "summary").horizontalAlignment, firstNamed(a1, "ageLabel").horizontalAlignment,
            firstNamed(a1, "dirLabel").elide], [Text.AlignRight, Text.AlignLeft, Text.ElideRight])
      })
      step(() => root.stopCurrent(), () => true)
      return
    }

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
    step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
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
    step(() => probe.check(root.savedPid, 3000), () => probe.done, () =>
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
    step(() => probe.check(root.savedPid, 3000), () => probe.done, () => {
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
    step(() => {
      writeFile(snapshotFile, JSON.stringify({
        v: 1, waiting: 1, asking: 0, extraTop: "ignore me",
        machines: [{
          name: "local", status: "ok", as_of: "2026-12-28T17:00:00Z", extraMachine: "ignore me",
          agents: [{
            id: "a1", address: "recado://local/a1", depth: 0, state: "idle",
            waiting: true, dir: "~/x", extraAgent: "ignore me"
          }]
        }]
      }))
    }, () => root.service.condition === "ok" && root.service.waiting === 1, () => {
      var snap = root.service.snapshot
      check("unknown fields at every level are ignored", [
        Object.keys(snap).sort(),
        Object.keys(snap.machines[0]).sort(),
        Object.keys(snap.machines[0].agents[0]).sort()
      ], [
        ["asking", "machines", "v", "waiting"],
        ["agents", "as_of", "name", "status"],
        ["address", "depth", "dir", "id", "state", "waiting"]
      ])
    })
    step(() => {
      writeFile(snapshotFile, JSON.stringify({ v: 2, waiting: 0, asking: 0, machines: [] }))
    }, () => root.service.condition === "error", () => {
      check("a snapshot with another version is refused as invalid",
        [root.service.error, root.service.snapshot, root.service.condition],
        ["invalid", null, "error"])
    }, 4000)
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
