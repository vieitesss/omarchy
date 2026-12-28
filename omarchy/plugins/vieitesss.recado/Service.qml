import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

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

  // Jumping to an agent in Rex. The command and the window raising are
  // replaceable in tests. The address is passed as $1, never in the shell
  // string.
  property string focusLauncher:
    'if p=$(command -v recado); then :; ' +
    'elif [ -x "$HOME/.local/bin/recado" ]; then p="$HOME/.local/bin/recado"; ' +
    'else exit 127; fi; ' +
    'exec /usr/bin/setpriv --pdeathsig KILL "$p" focus -- "$1"'
  // Runs focusLauncher in a process group of its own. When this shell dies, the
  // kernel sends timeout an ALRM, as if the time were up, and timeout kills its
  // group. So stopping a jump never names a process by an id that may be reused.
  readonly property string jumpKeeper:
    '/usr/bin/setpriv --pdeathsig ALRM /usr/bin/timeout -s KILL "$1" /bin/sh -c "$2" recado-focus "$3"; exit $?'
  // Milliseconds a jump may take, with any wait for a cancelled one to end,
  // before it is stopped and counts as failed.
  property int jumpTimeLimit: 15000
  // Milliseconds a jump waits for Hyprland's fresh window list before deciding.
  property int windowRefreshLimit: 500
  // Tests supply a function returning windows, or an array, and a function
  // that raises one: both replace the Hyprland lookup and dispatch.
  property var windowList: null
  property var windowRaiser: null

  property bool jumping: false
  // Empty, or why the last jump failed: recado, missing, timeout, no-window,
  // failed. jumpFailureDetail carries recado's reason for "recado".
  property string jumpFailureKind: ""
  property string jumpFailureDetail: ""
  property var jumpFailureOwner: null
  // Notices shown by one panel: failed jumps and copy results. Each belongs to
  // the panel that asked, until that panel's next key, click or close.
  property var notices: []
  property int noticeRevision: 0
  // Copies text through wl-copy, as Omarchy's own plugins do. The text is the
  // last argument, never part of a shell string. Tests replace the command.
  property string copyCommand: "wl-copy"
  // Milliseconds a copy command may run before it is stopped as failed.
  property int copyTimeLimit: 5000
  property int copyToken: 0
  property bool copyPending: false
  property bool copyStarted: false
  property var copyOwner: null
  property string copyTarget: ""
  property bool copyUpstream: false
  // Sends a desktop notification when copying succeeds, through Omarchy's own
  // notification helper. Tests replace the command. Every text is its own
  // argument, never part of a shell string.
  property string notificationCommand: "/usr/share/omarchy/bin/omarchy-notification-send"
  readonly property string notificationGlyph: "󰚩"
  property int notificationTime: 2000
  // Milliseconds a notification command may run before it is stopped.
  property int notifyTimeLimit: 5000
  property int notificationId: 0
  property int notifyToken: 0
  property int notifyActiveToken: 0
  property bool notifyStarted: false
  property bool notifyTimedOut: false
  property string notifyOutput: ""
  property var pendingNotification: null
  property int jumpToken: 0
  property int windowToken: 0
  property string windowBaseline: ""
  property string jumpOutText: ""
  property string jumpErrText: ""
  property string pendingJump: ""
  property var jumpOwner: null

  signal jumpSucceeded(var owner)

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

  function noticeEntry(owner) {
    var key = owner === undefined ? null : owner
    var _ = noticeRevision
    for (var i = 0; i < notices.length; i++)
      if (notices[i].owner === key) return notices[i]
    return null
  }

  function noticeKindFor(owner) {
    var entry = noticeEntry(owner)
    return entry ? entry.kind : ""
  }

  function noticeDetailFor(owner) {
    var entry = noticeEntry(owner)
    return entry ? entry.detail : ""
  }

  function setNotice(owner, kind, detail) {
    var key = owner === undefined ? null : owner
    var next = []
    for (var i = 0; i < notices.length; i++)
      if (notices[i].owner !== key) next.push(notices[i])
    if (kind !== "") next.push({ owner: key, kind: kind, detail: detail || "" })
    notices = next
    noticeRevision++
  }

  function showNotice(owner, kind, detail) {
    setNotice(owner, kind, detail)
  }

  function cancelCopy(owner) {
    if (!copyPending) return
    if (owner !== undefined && owner !== null && copyOwner !== owner) return
    copyToken++
    copyPending = false
    copyStarted = false
    copyOwner = null
    copyTarget = ""
    copyUpstream = false
    copyTimer.stop()
    if (copyProcess.running) stopCopyProcess()
  }

  function stopCopyProcess() {
    if (copyProcess.running) copyProcess.signal(9)
  }

  function startCopyProcess(token) {
    if (!copyPending || token !== copyToken) return
    copyStarted = false
    copyProcess.token = token
    var target = copyTarget
    copyProcess.command = [copyCommand, "--", target]
    copyTimer.interval = Math.max(1, copyTimeLimit)
    copyTimer.restart()
    copyProcess.running = true
  }

  function copyStopped() {
    if (copyProcess.running) return
    if (copyPending && copyProcess.token !== copyToken) {
      startCopyProcess(copyToken)
      return
    }
    if (copyPending && !copyStarted && copyProcess.token === copyToken) {
      var token = copyProcess.token
      Qt.callLater(function() { copyEnded(token, false) })
    }
  }

  function copyText(text, owner, upstream) {
    var target = String(text === undefined || text === null ? "" : text)
    if (target === "") return
    if (owner === undefined) clearJumpFailure()
    else clearJumpFailure(owner)
    copyToken++
    copyOwner = owner === undefined ? null : owner
    copyTarget = target
    copyUpstream = upstream === true
    copyPending = true
    copyStarted = false
    if (copyProcess.running) {
      copyTimer.stop()
      stopCopyProcess()
    } else {
      startCopyProcess(copyToken)
    }
  }

  function copyEnded(token, ok) {
    if (!copyPending || token !== copyToken) return
    copyTimer.stop()
    copyPending = false
    copyStarted = false
    var owner = copyOwner
    var target = copyTarget
    var upstream = copyUpstream
    copyOwner = null
    copyTarget = ""
    copyUpstream = false
    if (ok) {
      setNotice(owner, "copied", target)
      notifyCopied(upstream, target)
    } else {
      setNotice(owner, "copy-failed", "")
    }
  }

  function timeoutCopy() {
    if (!copyPending) return
    copyToken++
    var owner = copyOwner
    copyPending = false
    copyStarted = false
    copyOwner = null
    copyTarget = ""
    copyUpstream = false
    copyTimer.stop()
    if (copyProcess.running) stopCopyProcess()
    setNotice(owner, "copy-failed", "")
  }

  function notifyCopied(upstream, target) {
    pendingNotification = { upstream: upstream === true, target: target }
    if (!notifyProcess.running) startNotification()
  }

  function startNotification() {
    if (pendingNotification === null) return
    var item = pendingNotification
    pendingNotification = null
    var title = item.upstream
      ? strings.t("notify.upstreamCopied") : strings.t("notify.copied")
    var args = [notificationCommand, "-p", "-g", notificationGlyph,
      "-t", String(notificationTime), "--transient"]
    if (notificationId > 0) args.push("-r", String(notificationId))
    args.push(title, item.target)
    notifyToken++
    notifyActiveToken = notifyToken
    notifyStarted = false
    notifyTimedOut = false
    notifyOutput = ""
    notifyTimer.stop()
    notifyProcess.token = notifyToken
    notifyProcess.command = args
    notifyTimer.interval = Math.max(1, notifyTimeLimit)
    notifyTimer.restart()
    notifyProcess.running = true
  }

  function stopNotifyProcess() {
    if (notifyProcess.running) notifyProcess.signal(9)
  }

  function timeoutNotify() {
    notifyTimer.stop()
    if (!notifyProcess.running || notifyActiveToken === 0) return
    notifyTimedOut = true
    stopNotifyProcess()
  }

  function notifyEnded(token, exitCode) {
    if (token !== notifyActiveToken) return
    notifyTimer.stop()
    notifyActiveToken = 0
    var timedOut = notifyTimedOut
    notifyTimedOut = false
    if (!timedOut && exitCode === 0) {
      var id = parseInt(String(notifyOut.text || notifyOutput || "").trim(), 10)
      if (isFinite(id) && id > 0) notificationId = id
    }
    startNotification()
  }

  function notifyStopped(token) {
    if (notifyProcess.running) return
    if (token !== notifyActiveToken || notifyStarted) return
    notifyTimer.stop()
    notifyActiveToken = 0
    notifyTimedOut = false
    startNotification()
  }

  function clearJumpFailure(owner) {
    var all = owner === undefined
    var key = owner === undefined ? null : owner
    if (all) cancelCopy()
    else cancelCopy(owner)
    var next = []
    var changed = false
    for (var i = 0; i < notices.length; i++) {
      if (all || notices[i].owner === key) changed = true
      else next.push(notices[i])
    }
    if (changed) {
      notices = next
      noticeRevision++
    }
    if (all || jumpFailureOwner === key) {
      jumpFailureKind = ""
      jumpFailureDetail = ""
      jumpFailureOwner = null
    }
  }

  function failJump(kind, detail) {
    jumpTimer.stop()
    jumpRefreshPoll.stop()
    jumpRefreshTimer.stop()
    windowToken++
    var owner = jumpOwner
    jumping = false
    jumpOwner = null
    setNotice(owner, kind, detail || "")
    jumpFailureOwner = owner
    jumpFailureKind = kind
    jumpFailureDetail = detail || ""
  }

  function startJumpProcess(target) {
    jumpProcess.token = jumpToken
    // jumpTimer comes first; timeout's own limit is for when the shell hangs.
    jumpProcess.command = ["/usr/bin/setpriv", "--pdeathsig", "KILL", "/bin/sh", "-c", jumpKeeper,
      "recado-jump", String(jumpTimeLimit / 1000 + 1), focusLauncher, target]
    jumpProcess.running = true
  }

  function stopJumpProcess() {
    if (jumpProcess.running) jumpProcess.signal(9)
  }

  function startPendingJump() {
    pendingTimer.stop()
    if (pendingJump === "") return
    if (jumpProcess.running) {
      pendingTimer.interval = 20
      pendingTimer.restart()
      return
    }
    var target = pendingJump
    pendingJump = ""
    if (!jumping) return
    startJumpProcess(target)
  }

  function jump(address, owner) {
    if (jumping) return
    var target = String(address || "")
    if (target === "") return
    if (owner === undefined) clearJumpFailure()
    else clearJumpFailure(owner)
    jumpToken++
    jumpOutText = ""
    jumpErrText = ""
    jumping = true
    jumpOwner = owner === undefined ? null : owner
    jumpTimer.interval = Math.max(1, jumpTimeLimit)
    jumpTimer.restart()
    if (jumpProcess.running) {
      pendingJump = target
      pendingTimer.interval = 20
      pendingTimer.restart()
      return
    }
    pendingJump = ""
    startJumpProcess(target)
  }

  function cancelJump(owner) {
    if (owner !== undefined && owner !== null && jumping
        && jumpOwner !== null && jumpOwner !== owner) {
      clearJumpFailure(owner)
      return
    }
    pendingJump = ""
    pendingTimer.stop()
    jumpToken++
    jumpTimer.stop()
    jumpRefreshPoll.stop()
    jumpRefreshTimer.stop()
    windowToken++
    stopJumpProcess()
    jumping = false
    jumpOwner = null
    if (owner === undefined) clearJumpFailure()
    else clearJumpFailure(owner)
  }

  function timeoutJump() {
    if (!jumping) return
    // Fails at once, without waiting for the process to end.
    jumpToken++
    pendingJump = ""
    pendingTimer.stop()
    stopJumpProcess()
    failJump("timeout", "")
  }

  function jumpReason(stderr, stdout) {
    var raw = String(stderr || "")
    if (raw.trim() === "") raw = String(stdout || "")
    var text = raw.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim()
    if (text.indexOf("recado:") === 0) text = text.slice(7).replace(/^\s+/, "")
    return boundedText(text, "jump reason")
  }

  function jumpExited(token, exitCode, stdout, stderr) {
    if (!jumping || token !== jumpToken) return
    if (exitCode === 127) {
      failJump("missing", "")
      return
    }
    if (exitCode !== 0) {
      var reason = jumpReason(stderr, stdout)
      if (reason !== "") failJump("recado", reason)
      else failJump("failed", "")
      return
    }
    jumpTimer.stop()
    beginWindowSelection(token)
  }

  function windowsKey() {
    var windows = listWindows()
    var parts = []
    for (var i = 0; i < windows.length; i++)
      parts.push(windows[i].wmClass + "|" + windows[i].address + "|" + windows[i].focusOrder)
    return parts.join(",")
  }

  function pollWindowRefresh() {
    if (!jumping || windowToken !== jumpToken) {
      jumpRefreshPoll.stop()
      jumpRefreshTimer.stop()
      return
    }
    if (windowsKey() !== windowBaseline) finishJump(windowToken)
  }

  function finishJump(token) {
    jumpRefreshPoll.stop()
    jumpRefreshTimer.stop()
    if (!jumping || token !== jumpToken || token !== windowToken) return
    var win = brexWindow()
    if (!win) {
      failJump("no-window", "")
      return
    }
    raiseBrexWindow(win)
    var owner = jumpOwner
    jumping = false
    jumpOwner = null
    clearJumpFailure(owner)
    jumpSucceeded(owner)
  }

  function brexWindowCount() {
    var windows = listWindows()
    var count = 0
    for (var i = 0; i < windows.length; i++) {
      var win = windows[i]
      if (win.wmClass !== "brex") continue
      if (/^0x[0-9a-f]+$/i.test(win.address)) count++
    }
    return count
  }

  function beginWindowSelection(token) {
    if (!jumping || token !== jumpToken) return
    windowToken = token
    if (typeof windowList === "function"
        || (windowList !== null && windowList !== undefined)) {
      finishJump(token)
      return
    }
    // One brex window needs no fresh focus order. Quickshell does not signal
    // an unchanged refresh answer, so other counts still wait for the bound.
    if (brexWindowCount() === 1) {
      finishJump(token)
      return
    }
    windowBaseline = windowsKey()
    jumpRefreshPoll.restart()
    jumpRefreshTimer.interval = Math.max(1, windowRefreshLimit)
    jumpRefreshTimer.restart()
    if (Hyprland && Hyprland.refreshToplevels) Hyprland.refreshToplevels()
  }

  function normaliseWindow(raw) {
    if (!raw || typeof raw !== "object") return null
    var cls = raw.wmClass
    if (cls === undefined) cls = raw["class"]
    if (cls === undefined) cls = raw.className
    var address = raw.address !== undefined ? raw.address : raw.windowAddress
    var order = raw.focusOrder
    if (order === undefined) order = raw.focusHistoryID
    var n = Number(order)
    if (!isFinite(n)) n = 9999
    return { wmClass: String(cls || ""), address: String(address || ""), focusOrder: n }
  }

  function hyprlandWindows() {
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var toplevel = list[i]
      var ipc = toplevel ? toplevel.lastIpcObject : null
      if (!ipc) continue
      var cls = String(ipc["class"] || "")
      if (cls === "") continue
      out.push({
        wmClass: cls,
        address: String(ipc.address || ""),
        focusOrder: ipc.focusHistoryID !== undefined ? Number(ipc.focusHistoryID) : 9999
      })
    }
    return out
  }

  function listWindows() {
    var raw = null
    if (typeof windowList === "function") raw = windowList()
    else if (windowList !== null && windowList !== undefined) raw = windowList
    else raw = hyprlandWindows()
    var out = []
    if (!raw) return out
    for (var i = 0; i < raw.length; i++) {
      var win = normaliseWindow(raw[i])
      if (win) out.push(win)
    }
    return out
  }

  function brexWindow() {
    var windows = listWindows()
    var best = null
    for (var i = 0; i < windows.length; i++) {
      var win = windows[i]
      if (win.wmClass !== "brex") continue
      if (!/^0x[0-9a-f]+$/i.test(win.address)) continue
      if (!best || win.focusOrder < best.focusOrder) best = win
    }
    return best
  }

  function raiseBrexWindow(win) {
    if (!win) return
    if (typeof windowRaiser === "function") { windowRaiser(win); return }
    if (!/^0x[0-9a-f]+$/i.test(String(win.address || ""))) return
    Hyprland.dispatch('hl.dsp.focus({window = hl.get_window("address:' + win.address + '")})')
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
    if (raw.upstream !== undefined) agent.upstream = boundedText(raw.upstream, "agent upstream")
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

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Component.onCompleted: startAttempt()
  Component.onDestruction: {
    retryTimer.stop()
    silenceTimer.stop()
    active = false
    cancelJump()
    if (stream.running) stream.signal(9)
    cancelCopy()
    if (copyProcess.running) stopCopyProcess()
    notifyTimer.stop()
    // Quickshell itself kills a notification command that is still running.
    pendingNotification = null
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

  Timer {
    id: copyTimer
    repeat: false
    onTriggered: root.timeoutCopy()
  }

  Timer {
    id: notifyTimer
    repeat: false
    onTriggered: root.timeoutNotify()
  }

  Process {
    id: copyProcess
    property int token: 0
    onStarted: if (copyProcess.token === root.copyToken) root.copyStarted = true
    onExited: function(exitCode) {
      var token = copyProcess.token
      Qt.callLater(function() { root.copyEnded(token, exitCode === 0) })
    }
    onRunningChanged: {
      if (!running) Qt.callLater(function() { root.copyStopped() })
    }
  }

  Process {
    id: notifyProcess
    property int token: 0
    stdout: StdioCollector {
      id: notifyOut
      waitForEnd: true
      onStreamFinished: root.notifyOutput = String(text || "")
    }
    onStarted: if (notifyProcess.token === root.notifyActiveToken) root.notifyStarted = true
    onExited: function(exitCode) {
      var token = notifyProcess.token
      Qt.callLater(function() { root.notifyEnded(token, exitCode) })
    }
    onRunningChanged: {
      if (!running) {
        var token = notifyProcess.token
        Qt.callLater(function() { root.notifyStopped(token) })
      }
    }
  }

  Process {
    id: jumpProcess
    property int token: 0
    stdout: StdioCollector {
      id: jumpOut
      waitForEnd: true
      onStreamFinished: if (jumpProcess.token === root.jumpToken) root.jumpOutText = String(text || "")
    }
    stderr: StdioCollector {
      id: jumpErr
      waitForEnd: true
      onStreamFinished: if (jumpProcess.token === root.jumpToken) root.jumpErrText = String(text || "")
    }
    onExited: function(exitCode) {
      var token = jumpProcess.token
      var out = String(jumpOut.text || root.jumpOutText || "")
      var err = String(jumpErr.text || root.jumpErrText || "")
      Qt.callLater(function() {
        if (token !== root.jumpToken) return
        root.jumpExited(token, exitCode,
          String(jumpOut.text || root.jumpOutText || out),
          String(jumpErr.text || root.jumpErrText || err))
      })
    }
  }

  Timer {
    id: jumpTimer
    repeat: false
    onTriggered: root.timeoutJump()
  }

  Timer {
    id: pendingTimer
    repeat: false
    onTriggered: root.startPendingJump()
  }

  Timer {
    id: jumpRefreshPoll
    interval: 20
    repeat: true
    onTriggered: root.pollWindowRefresh()
  }

  Timer {
    id: jumpRefreshTimer
    repeat: false
    onTriggered: root.finishJump(root.windowToken)
  }
}
