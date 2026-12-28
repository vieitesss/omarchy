import QtQuick
import Quickshell
import Quickshell.Io

// Runs `recado agents --watch --json` and keeps its last good snapshot. One
// instance serves the widget on every monitor. Everything on stdout is
// untrusted: lines over 1 MB are ignored, snapshots keep at most 200 agents,
// and every text is cut to 200 characters.
Scope {
  id: root

  readonly property int maxLine: 1048576
  readonly property int maxAgents: 200
  readonly property int maxText: 200

  // Milliseconds a stream may say nothing before it is stopped.
  property int silentLimit: 90000
  // Milliseconds before the first retry, doubled after each failure up to
  // retryMax, and put back to retryMin by a snapshot that works.
  property int retryMin: 2000
  property int retryMax: 60000
  property int retryDelay: retryMin
  // Seconds between remote reads asked of the stream, 10 or 60.
  property int remoteSeconds: 60

  // The last good snapshot, bounded and with unknown fields dropped. Null
  // until one arrives and again after a failure, so no old number is shown.
  property var snapshot: null
  // Empty while connecting or working; the reason when the stream failed.
  property string error: ""

  readonly property string condition: snapshot !== null ? "ok" : (error !== "" ? "error" : "connecting")
  readonly property int waiting: snapshot ? snapshot.waiting : 0
  readonly property int asking: snapshot ? snapshot.asking : 0
  readonly property int live: {
    if (!snapshot) return 0
    var count = 0
    for (var i = 0; i < snapshot.machines.length; i++) {
      var agents = snapshot.machines[i].agents
      for (var j = 0; j < agents.length; j++) {
        var state = agents[j].state
        if (state !== "gone" && state !== "unknown") count++
      }
    }
    return count
  }

  property bool active: false
  property bool heardSnapshot: false
  // The widgets whose panel is open. The stream reads remote Machines every
  // 10 s while one is open, and goes back to 60 s only once all are closed.
  property var openPanels: []

  readonly property string launcher:
    'if p=$(command -v recado); then :; ' +
    'elif [ -x "$HOME/.local/bin/recado" ]; then p="$HOME/.local/bin/recado"; ' +
    'else exit 127; fi; ' +
    'exec /usr/bin/setpriv --pdeathsig KILL "$p" agents --watch --json'

  function startAttempt() {
    retryTimer.stop()
    if (stream.running) {
      // A stop just asked for has not been reaped yet.
      retryTimer.interval = 20
      retryTimer.restart()
      return
    }
    active = true
    heardSnapshot = false
    stream.command = ["/bin/sh", "-c", launcher]
    stream.running = true
    silenceTimer.restart()
  }

  // Asks the stream for remote reads every 10 or 60 seconds. The request is
  // kept and sent again when a later stream starts.
  function setRemote(seconds) {
    if (seconds !== 10 && seconds !== 60) return
    remoteSeconds = seconds
    if (stream.running && stream.stdinEnabled) stream.write("remote " + seconds + "\n")
  }

  function panelIndex(owner) {
    for (var i = 0; i < openPanels.length; i++) if (openPanels[i] === owner) return i
    return -1
  }

  function panelOpened(owner) {
    if (panelIndex(owner) !== -1) return
    var next = openPanels.slice()
    next.push(owner)
    openPanels = next
    setRemote(10)
  }

  function panelClosed(owner) {
    var index = panelIndex(owner)
    if (index === -1) return
    var next = openPanels.slice()
    next.splice(index, 1)
    openPanels = next
    if (next.length === 0) setRemote(60)
  }

  function boundedText(value, name) {
    if (typeof value !== "string") throw new Error("bad " + name)
    if (value.length <= maxText) return value
    return Array.from(value).slice(0, maxText).join("")
  }

  function nonNegative(value, name) {
    if (typeof value !== "number" || !isFinite(value) || value < 0 || Math.floor(value) !== value)
      throw new Error("bad " + name)
    return value
  }

  function boolean(value, name) {
    if (typeof value !== "boolean") throw new Error("bad " + name)
    return value
  }

  function parseAgent(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new Error("agent")
    var agent = {
      id: boundedText(raw.id, "agent id"),
      address: boundedText(raw.address, "agent address"),
      depth: nonNegative(raw.depth, "agent depth")
    }
    if (raw.state !== undefined) agent.state = boundedText(raw.state, "agent state")
    if (raw.name !== undefined) agent.name = boundedText(raw.name, "agent name")
    if (raw.dir !== undefined) agent.dir = boundedText(raw.dir, "agent dir")
    if (raw.waiting !== undefined) agent.waiting = boolean(raw.waiting, "agent waiting")
    if (raw.subagent !== undefined) agent.subagent = boolean(raw.subagent, "agent subagent")
    if (raw.machine !== undefined) agent.machine = boundedText(raw.machine, "agent machine")
    if (raw.harness !== undefined) agent.harness = boundedText(raw.harness, "agent harness")
    if (raw.model !== undefined) agent.model = boundedText(raw.model, "agent model")
    if (raw.since !== undefined) agent.since = boundedText(raw.since, "agent since")
    return agent
  }

  function parse(line) {
    var value
    try { value = JSON.parse(line) } catch (e) { throw new Error("not JSON") }
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("not an object")
    if (value.v !== 1) throw new Error("unknown version")
    var waiting = nonNegative(value.waiting, "waiting")
    var asking = nonNegative(value.asking, "asking")
    if (!Array.isArray(value.machines)) throw new Error("machines")
    var machines = []
    var agentsLeft = maxAgents
    for (var i = 0; i < value.machines.length; i++) {
      var rawMachine = value.machines[i]
      if (!rawMachine || typeof rawMachine !== "object" || Array.isArray(rawMachine)) throw new Error("machine")
      if (!Array.isArray(rawMachine.agents)) throw new Error("agents")
      var machine = {
        name: boundedText(rawMachine.name, "machine name"),
        status: boundedText(rawMachine.status, "machine status"),
        agents: []
      }
      if (rawMachine.error !== undefined) machine.error = boundedText(rawMachine.error, "machine error")
      if (rawMachine.as_of !== undefined) machine.as_of = boundedText(rawMachine.as_of, "machine as_of")
      for (var j = 0; j < rawMachine.agents.length; j++) {
        var agent = parseAgent(rawMachine.agents[j])
        if (agentsLeft > 0) {
          machine.agents.push(agent)
          agentsLeft--
        }
      }
      machines.push(machine)
    }
    return { v: 1, waiting: waiting, asking: asking, machines: machines }
  }

  function received(line) {
    if (!active) return
    silenceTimer.restart()
    var text = String(line)
    if (text.length > maxLine) return
    var next
    try {
      next = parse(text)
    } catch (e) {
      fail("invalid", true)
      return
    }
    snapshot = next
    error = ""
    heardSnapshot = true
    retryDelay = retryMin
  }

  function exited(exitCode, exitStatus) {
    if (!active) return
    var reason = "ended"
    if (!heardSnapshot && exitCode === 127) reason = "missing"
    else if (!heardSnapshot && exitCode === 2) reason = "old"
    fail(reason, false)
  }

  function fail(reason, stop) {
    if (!active) return
    active = false
    silenceTimer.stop()
    snapshot = null
    error = reason
    if (stop && stream.running) stream.signal(9)
    retryTimer.interval = retryDelay
    retryTimer.restart()
    retryDelay = Math.min(retryMax, retryDelay * 2)
  }

  Component.onCompleted: startAttempt()
  Component.onDestruction: {
    retryTimer.stop()
    silenceTimer.stop()
    active = false
    if (stream.running) stream.signal(9)
  }

  Process {
    id: stream
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) { root.received(line) }
    }
    onStarted: {
      if (root.remoteSeconds !== 60) stream.write("remote " + root.remoteSeconds + "\n")
    }
    onExited: function(exitCode, exitStatus) { root.exited(exitCode, exitStatus) }
  }

  Timer {
    id: retryTimer
    repeat: false
    onTriggered: root.startAttempt()
  }

  Timer {
    id: silenceTimer
    interval: root.silentLimit
    repeat: false
    onTriggered: root.fail("silent", true)
  }
}
