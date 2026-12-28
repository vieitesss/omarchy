pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// What the recado panel shows: every Machine's agents as one nested tree.
// PanelKeyCatcher supplies the semantic keys; the selected agent is kept by
// address so a new snapshot leaves it where it was.
PanelKeyCatcher {
  id: root
  focus: false

  // BarWidget.qml, which has the service and the texts about it.
  required property var widget
  readonly property var service: widget ? widget.service : null
  readonly property var snapshot: service ? service.snapshot : null
  readonly property string condition: service ? service.condition : "connecting"
  readonly property bool opened: widget ? widget.opened : false
  readonly property bool mirrored: Commons.I18n.rightToLeft
  LayoutMirroring.enabled: mirrored
  LayoutMirroring.childrenInherit: true

  // Selected agent address, empty until a key or the mouse picks a row.
  property string cursor: ""
  // Current time, advanced only while the panel is open.
  property double nowMs: Date.now()
  property int revision: 0

  readonly property int indentStep: Style.space(8)
  readonly property int columnGap: Style.space(8)
  readonly property int rowHeight: Style.spacing.popupRowHeight
  readonly property int headerHeight: Style.space(30)
  readonly property real rowTextSize: Style.font.body
  readonly property real secondarySize: Style.font.bodySmall
  // Whole rows only, so the last visible row is never cut in half.
  readonly property int maxListHeight: headerHeight
    + Math.max(1, Math.floor((Style.space(420) - headerHeight) / rowHeight)) * rowHeight

  // Exposed to BarWidget's focusTarget and to the tests.
  property alias focusScope: keys
  property alias entries: entries
  property alias listView: tree
  property alias ageTimer: ageTimer
  property alias summaryLabel: summary
  property alias messageLabel: message
  property alias jumpFailureLabel: jumpFailure

  readonly property real treeHeight: {
    if (root.condition !== "ok" || root.snapshot === null) return 0
    var _ = root.revision
    var total = 0
    for (var i = 0; i < entries.count; i++) total += Number(entries.get(i).entryHeight) || 0
    return Math.min(root.maxListHeight, total)
  }

  implicitHeight: {
    if (root.condition !== "ok" || root.snapshot === null)
      return Math.max(message.implicitHeight, Style.font.body * 1.4)
    return summary.implicitHeight + Style.spacing.md + treeHeight
      + (jumpFailure.visible ? jumpFailure.implicitHeight + Style.spacing.xs : 0)
  }

  onOpenedChanged: {
    if (opened) {
      nowMs = Date.now()
      applyModel()
    } else {
      cursor = ""
      root.cancelJump()
    }
  }
  onServiceChanged: applyModel()
  Component.onCompleted: applyModel()
  Component.onDestruction: root.cancelJump()

  Connections {
    target: root.service
    function onSnapshotChanged() { root.applyModel() }
    function onConditionChanged() { root.applyModel() }
    function onErrorChanged() { root.applyModel() }
    function onJumpSucceeded(owner) { if (root.widget && owner === root.widget) root.widget.close() }
  }

  function clearJumpFailure() {
    if (root.service && typeof root.service.clearJumpFailure === "function")
      root.service.clearJumpFailure(root.widget)
  }

  function cancelJump() {
    if (root.service && typeof root.service.cancelJump === "function") root.service.cancelJump(root.widget)
    else root.clearJumpFailure()
  }

  function noticeKindValue() {
    if (!root.service) return ""
    if (typeof root.service.noticeKindFor === "function")
      return String(root.service.noticeKindFor(root.widget) || "")
    return String(root.service.jumpFailureKind || "")
  }

  function noticeDetailValue() {
    if (!root.service) return ""
    if (typeof root.service.noticeDetailFor === "function")
      return String(root.service.noticeDetailFor(root.widget) || "")
    return String(root.service.jumpFailureDetail || "")
  }

  readonly property string noticeKindText: noticeKindValue()
  readonly property string noticeDetailText: noticeDetailValue()

  function jumpFailureMessage() {
    if (!root.service) return ""
    switch (root.noticeKindText) {
      case "missing": return strings.t("reason.missing")
      case "timeout": return strings.t("jump.timeout")
      case "no-window": return strings.t("jump.noWindow")
      case "failed": return strings.t("jump.failed")
      case "recado": return clean(root.noticeDetailText)
      case "copied": return strings.t("copy.copied").arg(clean(root.noticeDetailText))
      case "upstream-remote": return strings.t("copy.upstreamRemote")
      case "upstream-none": return strings.t("copy.upstreamNone")
      case "copy-failed": return strings.t("copy.failed")
      default: return ""
    }
  }
  readonly property string jumpFailureText: jumpFailureMessage()
  readonly property bool noticeIsCopy: root.noticeKindText === "copied"

  function entryForAddress(address) {
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row && row.kind === "agent" && row.address === address) return row
    }
    return null
  }

  function showNotice(kind, detail) {
    if (!root.service || typeof root.service.showNotice !== "function") return
    root.service.showNotice(root.widget, kind, detail || "")
  }

  function copyText(target, upstream) {
    if (!root.service || typeof root.service.copyText !== "function") return
    root.service.copyText(target, root.widget, upstream === true)
  }

  function copyAddress(address) {
    var row = root.entryForAddress(address === undefined ? root.cursor : address)
    if (!row) return
    var target = row.agentAddress !== undefined ? row.agentAddress : row.address
    if (target === "") return
    root.copyText(target)
  }

  function agentIsLocal(row) {
    var match = /^recado:\/\/([^\/]+)\//.exec(String(row.agentAddress || ""))
    if (match) return match[1] === "local"
    if (row.agentMachineTag !== "") return row.agentMachineTag === "local"
    return row.machineLocal
  }

  function copyUpstream(address) {
    var row = root.entryForAddress(address === undefined ? root.cursor : address)
    if (!row) return
    if (row.agentUpstream) {
      root.copyText(row.agentUpstream, true)
      return
    }
    if (!root.agentIsLocal(row)) root.showNotice("upstream-remote", "")
    else root.showNotice("upstream-none", "")
  }

  function copyCursor(upstream) {
    if (root.cursor === "") return
    if (upstream) root.copyUpstream(root.cursor)
    else root.copyAddress(root.cursor)
  }

  function activateCursor() {
    if (!root.service || typeof root.service.jump !== "function") return
    if (root.cursor === "" || root.service.jumping) return
    root.service.jump(root.cursor, root.widget)
  }

  Timer {
    id: ageTimer
    objectName: "ageTimer"
    interval: 1000
    repeat: true
    running: root.opened && root.condition === "ok"
    triggeredOnStart: true
    onTriggered: root.nowMs = Date.now()
  }

  onMoveRequested: function(dx, dy) {
    root.clearJumpFailure()
    if (dy !== 0) root.moveCursor(dy)
  }
  onActivateRequested: function(modifiers) {
    root.clearJumpFailure()
    root.activateCursor()
  }
  onCloseRequested: {
    root.clearJumpFailure()
    if (root.widget) root.widget.close()
  }
  onTabRequested: function(direction) {
    root.clearJumpFailure()
    if (root.widget && typeof root.widget.switchPanel === "function") root.widget.switchPanel(direction)
  }
  onTextKey: function(text, modifiers) {
    root.clearJumpFailure()
    if (text !== "y" && text !== "Y") return
    root.copyCursor(text === "Y" || ((modifiers || 0) & Qt.ShiftModifier) !== 0)
  }
  onDeleteRequested: root.clearJumpFailure()

  FontMetrics {
    id: bodyMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  FontMetrics {
    id: boldMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: true
  }
  FontMetrics {
    id: secondaryMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // Every role a row can have. A ListModel fixes its roles from the first row
  // it sees, so every row carries every field.
  readonly property var shape: ({
    key: "", kind: "", entryHeight: 0,
    machineName: "", machineStatus: "", machineError: "", machineAsOf: "", machineLocal: false, stale: false,
    address: "", agentAddress: "", agentUpstream: "", depth: 0, agentState: "", agentWaiting: false,
    agentDir: "", agentHarness: "", agentModel: "", agentSince: "", agentMachineTag: "", agentSubagent: false
  })

  function normalise(row) {
    var out = {}
    for (var k in shape) {
      var value = row ? row[k] : undefined
      if (typeof shape[k] === "string") out[k] = typeof value === "string" ? value : shape[k]
      else if (typeof shape[k] === "number") out[k] = typeof value === "number" && isFinite(value) ? value : shape[k]
      else out[k] = value === true
    }
    return out
  }

  function clean(value) {
    if (value === undefined || value === null) return ""
    return String(value).replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim()
  }

  function summaryText() {
    var count = snapshot ? snapshot.waiting : 0
    if (!count) return strings.t("summary.none")
    return strings.tn("summary.waiting", count).arg(Commons.I18n.formatNumber(count))
  }

  function messageText() {
    if (root.condition === "error") {
      var reason = root.service && root.service.error ? String(root.service.error) : ""
      return strings.t("reason." + reason, clean(reason) || strings.t("reason.ended"))
    }
    return strings.t("connecting")
  }

  function formatAge(since) {
    if (!since) return "-"
    var ts = Date.parse(String(since))
    if (!isFinite(ts)) return "-"
    var d = (root.nowMs - ts) / 1000
    if (!(d > 0)) d = 0
    if (d < 60) return Math.floor(d) + "s"
    if (d < 3600) return Math.floor(d / 60) + "m"
    if (d < 86400) return Math.floor(d / 3600) + "h"
    return Math.floor(d / 86400) + "d"
  }

  function displayDir(value) {
    var s = clean(value)
    return s === "" ? "-" : s
  }

  function displayHarness(value) {
    var s = clean(value)
    return s === "" ? "-" : s
  }

  function displayModel(value) {
    var s = clean(value)
    if (s === "") return "-"
    var slash = s.lastIndexOf("/")
    if (slash >= 0) s = s.slice(slash + 1)
    if (s.indexOf("claude-") === 0) s = s.slice(7)
    return s === "" ? "-" : s
  }

  function displayState(agentState, waiting) {
    if (agentState === "asking") return { text: strings.t("state.asking"), tone: "urgent" }
    if (waiting) return { text: strings.t("state.waiting"), tone: "warning" }
    switch (agentState) {
      case "busy": return { text: strings.t("state.busy"), tone: "normal" }
      case "idle": return { text: strings.t("state.idle"), tone: "normal" }
      case "gone": return { text: strings.t("state.gone"), tone: "dim" }
      case "unknown": return { text: strings.t("state.unknown"), tone: "dim" }
      default: return { text: clean(agentState) || "-", tone: "normal" }
    }
  }

  function markText(machineTag, subagent) {
    var parts = []
    var tag = clean(machineTag)
    if (tag !== "") parts.push("@" + tag)
    if (subagent) parts.push(strings.t("subagent"))
    return parts.join(" ")
  }

  function formatAsOf(value) {
    var raw = clean(value)
    if (raw === "") return ""
    var date = new Date(raw)
    if (isNaN(date.getTime())) return ""
    return date.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
  }

  function machineHeading(machineName, status, asOf, error, local) {
    var name = local ? strings.t("machine.local") : (clean(machineName) || "-")
    if (status === "connecting") return strings.t("machine.connecting").arg(name)
    if (status === "unreachable") {
      var when = formatAsOf(asOf)
      var why = clean(error) || "-"
      return when !== ""
        ? strings.t("machine.unreachableSince").arg(name, when, why)
        : strings.t("machine.unreachable").arg(name, why)
    }
    if (status !== "" && status !== "ok") {
      var detail = clean(error)
      return name + " · " + clean(status) + (detail !== "" ? ": " + detail : "")
    }
    return name
  }

  function buildEntries() {
    var out = []
    if (root.condition !== "ok" || !root.snapshot) return out
    var machines = root.snapshot.machines || []
    for (var m = 0; m < machines.length; m++) {
      var machine = machines[m]
      if (!machine) continue
      var name = clean(machine.name) || "-"
      var status = clean(machine.status)
      var stale = status === "unreachable"
      var group = {
        machineName: name,
        machineStatus: status,
        machineError: clean(machine.error || ""),
        machineAsOf: clean(machine.as_of || ""),
        machineLocal: name === "local",
        stale: stale
      }
      out.push(Object.assign({
        key: "m:" + name,
        kind: "machine",
        entryHeight: root.headerHeight
      }, group))
      var agents = machine.agents || []
      if (agents.length === 0) {
        out.push(Object.assign({
          key: "e:" + name,
          kind: "empty",
          entryHeight: root.rowHeight
        }, group))
        continue
      }
      for (var a = 0; a < agents.length; a++) {
        var agent = agents[a] || {}
        var rawAddress = typeof agent.address === "string" ? agent.address : ""
        var rawUpstream = typeof agent.upstream === "string" ? agent.upstream : ""
        // An agent with no address is selected by its id, never by "".
        var address = clean(rawAddress) || clean(agent.id) || String(a)
        out.push(Object.assign({
          key: "a:" + address,
          kind: "agent",
          entryHeight: root.rowHeight,
          address: address,
          agentAddress: rawAddress,
          agentUpstream: rawUpstream,
          depth: typeof agent.depth === "number" && isFinite(agent.depth) && agent.depth > 0 ? Math.floor(agent.depth) : 0,
          agentState: clean(agent.state),
          agentWaiting: agent.waiting === true,
          agentDir: clean(agent.dir),
          agentHarness: clean(agent.harness),
          agentModel: clean(agent.model),
          agentSince: typeof agent.since === "string" ? agent.since : "",
          agentMachineTag: clean(agent.machine),
          agentSubagent: agent.subagent === true
        }, group))
      }
    }
    return out
  }

  // Reconciles by key, matching repeated keys one occurrence at a time, so
  // delegates still in the snapshot keep their item, their age bindings, and
  // the scroll position, and no row stays past the snapshot's rows.
  function applyModel() {
    var desired = buildEntries()
    for (var d = 0; d < desired.length; d++) desired[d] = normalise(desired[d])
    var oldCount = entries.count
    var used = []
    var desiredOfOld = []
    for (var old = 0; old < oldCount; old++) {
      used.push(false)
      desiredOfOld.push(-1)
    }
    for (var j = 0; j < desired.length; j++) {
      for (var e = 0; e < oldCount; e++) {
        if (used[e] || entries.get(e).key !== desired[j].key) continue
        used[e] = true
        desiredOfOld[e] = j
        break
      }
    }
    var order = []
    for (var o = 0; o < oldCount; o++) {
      if (used[o]) order.push(desiredOfOld[o])
    }
    for (var r = oldCount - 1; r >= 0; r--) {
      if (!used[r]) entries.remove(r)
    }
    for (var index = 0; index < desired.length; index++) {
      var at = order.indexOf(index)
      if (at === -1) {
        entries.insert(index, desired[index])
        order.splice(index, 0, index)
      } else {
        if (at !== index) {
          entries.move(at, index, 1)
          order.splice(index, 0, order.splice(at, 1)[0])
        }
        var current = entries.get(index)
        var want = desired[index]
        for (var k in shape) {
          if (current[k] !== want[k]) entries.setProperty(index, k, want[k])
        }
      }
    }
    revision++
    if (root.cursor !== "") {
      var found = false
      for (var j = 0; j < entries.count; j++) {
        var row = entries.get(j)
        if (row.kind === "agent" && row.address === root.cursor) { found = true; break }
      }
      if (!found) root.cursor = ""
    }
  }

  function agentAddresses() {
    var out = []
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind === "agent") out.push(row.address)
    }
    return out
  }

  function moveCursor(dy) {
    var list = agentAddresses()
    if (list.length === 0) return
    var at = list.indexOf(root.cursor)
    var next = at === -1 ? (dy > 0 ? 0 : list.length - 1)
      : Math.max(0, Math.min(list.length - 1, at + dy))
    setCursor(list[next])
  }

  function selectFirst() {
    var list = agentAddresses()
    if (list.length > 0) setCursor(list[0])
  }

  function selectLast() {
    var list = agentAddresses()
    if (list.length > 0) setCursor(list[list.length - 1])
  }

  function setCursor(address) {
    root.cursor = address || ""
    revealCursor()
  }

  function handleKey(event) {
    if (!event) return false
    root.clearJumpFailure()
    if (event.key === Qt.Key_Home) {
      selectFirst()
      event.accepted = true
      return true
    }
    if (event.key === Qt.Key_End) {
      selectLast()
      event.accepted = true
      return true
    }
    return false
  }

  function revealCursor() {
    if (root.cursor === "") return
    var firstAgent = -1
    var found = -1
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind !== "agent") continue
      if (firstAgent === -1) firstAgent = i
      if (row.address === root.cursor) found = i
    }
    if (found === -1) return
    // The first agent also brings its Machine heading back into view.
    if (found === firstAgent) tree.positionViewAtIndex(0, ListView.Beginning)
    else tree.positionViewAtIndex(found, ListView.Contain)
  }

  readonly property real stateColumn: {
    var _ = revision
    var max = 0
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind !== "agent") continue
      var shown = displayState(row.agentState, row.agentWaiting)
      var width = row.depth * indentStep
        + Math.max(bodyMetrics.advanceWidth(shown.text), boldMetrics.advanceWidth(shown.text))
        + Style.space(2)
      if (width > max) max = width
    }
    var cap = Math.max(Style.space(100), root.width > 0 ? root.width * 0.38 : 0)
    return Math.ceil(Math.min(max, cap))
  }

  readonly property real harnessColumn: {
    var _ = revision
    var max = 0
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind !== "agent") continue
      max = Math.max(max, secondaryMetrics.advanceWidth(displayHarness(row.agentHarness)))
    }
    return Math.ceil(Math.min(max, Style.space(90)))
  }

  readonly property real modelColumn: {
    var _ = revision
    var max = 0
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind !== "agent") continue
      max = Math.max(max, secondaryMetrics.advanceWidth(displayModel(row.agentModel)))
    }
    return Math.ceil(Math.min(max, Style.space(140)))
  }

  readonly property real ageColumn: Math.ceil(bodyMetrics.advanceWidth("9999d"))

  readonly property real tagColumn: {
    var _ = revision
    var max = 0
    for (var i = 0; i < entries.count; i++) {
      var row = entries.get(i)
      if (row.kind !== "agent") continue
      max = Math.max(max, secondaryMetrics.advanceWidth(markText(row.agentMachineTag, row.agentSubagent)))
    }
    return Math.ceil(Math.min(max, Style.space(140)))
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  ListModel { id: entries }

  FocusScope {
    id: keys
    anchors.fill: parent
    focus: true
    Keys.priority: Keys.AfterItem
    Keys.onPressed: function(event) { root.handleKey(event) }
  }

  Text {
    id: summary
    objectName: "summary"
    parent: keys
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    visible: root.condition === "ok" && root.snapshot !== null
    textFormat: Text.PlainText
    wrapMode: Text.NoWrap
    elide: Text.ElideRight
    text: root.summaryText()
    horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.subtitle
    font.bold: true
  }

  Text {
    id: jumpFailure
    objectName: "jumpFailure"
    parent: keys
    anchors.top: summary.bottom
    anchors.topMargin: Style.spacing.xs
    anchors.left: parent.left
    anchors.right: parent.right
    visible: root.condition === "ok" && root.snapshot !== null && root.jumpFailureText !== ""
    textFormat: Text.PlainText
    wrapMode: Text.NoWrap
    elide: root.mirrored ? Text.ElideLeft : Text.ElideRight
    text: root.jumpFailureText
    horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
    color: root.noticeIsCopy ? Commons.Color.popups.text : Commons.Color.urgent
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  Text {
    id: message
    objectName: "message"
    parent: keys
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    visible: !(root.condition === "ok" && root.snapshot !== null)
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    text: root.messageText()
    horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
    color: root.condition === "error" ? Commons.Color.urgent : Commons.Color.popups.text
    opacity: root.condition === "error" ? 1 : 0.7
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  ListView {
    id: tree
    parent: keys
    anchors.top: jumpFailure.visible ? jumpFailure.bottom : summary.bottom
    anchors.topMargin: Style.spacing.md
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    visible: root.condition === "ok" && root.snapshot !== null
    clip: true
    model: entries
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    spacing: 0
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    delegate: Item {
      id: entryRow
      objectName: "entry"
      required property string kind
      required property int entryHeight
      required property string machineName
      required property string machineStatus
      required property string machineError
      required property string machineAsOf
      required property bool machineLocal
      required property bool stale
      required property string address
      required property int depth
      required property string agentState
      required property bool agentWaiting
      required property string agentDir
      required property string agentHarness
      required property string agentModel
      required property string agentSince
      required property string agentMachineTag
      required property bool agentSubagent
      readonly property string entryKind: kind
      readonly property string entryAddress: address
      readonly property string entryMachine: machineName
      readonly property var shownState: root.displayState(agentState, agentWaiting)
      readonly property real stateTextWidth: Math.max(
        bodyMetrics.advanceWidth(shownState.text), boldMetrics.advanceWidth(shownState.text)) + Style.space(2)
      readonly property real indentWidth: Math.min(depth * root.indentStep,
        Math.max(0, root.stateColumn - stateTextWidth))
      readonly property bool dimmedState: kind === "agent" && (agentState === "gone" || agentState === "unknown")
      readonly property bool dimmed: stale || dimmedState
      width: tree.width
      height: entryHeight
      opacity: dimmedState ? 0.68 : (stale ? 0.78 : 1)

      RowLayout {
        visible: entryRow.entryKind === "machine"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.columnGap

        Text {
          objectName: "machineHeading"
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: root.machineHeading(machineName, machineStatus, machineAsOf, machineError, machineLocal)
          horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
          color: Commons.Color.popups.text
          opacity: stale ? 1 : 0.85
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }
      }

      Text {
        visible: entryRow.entryKind === "empty"
        objectName: "emptyGroup"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: strings.t("machine.noAgents")
        horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
        color: Commons.Color.popups.text
        opacity: stale ? 1 : 0.82
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
      }

      Item {
        visible: entryRow.entryKind === "agent"
        anchors.fill: parent

        CursorSurface {
          anchors.fill: parent
          hasCursor: root.cursor === entryRow.entryAddress
          foreground: Commons.Color.popups.text
          accent: Commons.Color.accent
        }

        RowLayout {
          anchors.fill: parent
          spacing: root.columnGap

          Item {
            Layout.preferredWidth: root.stateColumn
            Layout.maximumWidth: root.stateColumn
            Layout.fillHeight: true

            Item {
              id: indent
              x: root.mirrored ? parent.width - width : 0
              width: entryRow.indentWidth
              height: 1
            }
            Text {
              objectName: "stateLabel"
              x: root.mirrored ? 0 : indent.width
              width: parent.width - indent.width
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: entryRow.shownState.text
              horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
              color: entryRow.shownState.tone === "urgent" ? Commons.Color.urgent
                : entryRow.shownState.tone === "warning" ? Commons.Color.warning
                : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: root.rowTextSize
              font.bold: entryRow.shownState.tone === "urgent" || entryRow.shownState.tone === "warning"
              wrapMode: Text.NoWrap
              elide: root.mirrored ? Text.ElideLeft : Text.ElideRight
            }
          }

          Text {
            objectName: "dirLabel"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: root.displayDir(agentDir)
            horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: root.rowTextSize
            wrapMode: Text.NoWrap
            elide: root.mirrored ? Text.ElideRight : Text.ElideLeft
          }

          Text {
            objectName: "harnessLabel"
            Layout.preferredWidth: root.harnessColumn
            Layout.maximumWidth: root.harnessColumn
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: root.displayHarness(agentHarness)
            horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
            color: Commons.Color.popups.text
            opacity: entryRow.dimmed ? 1 : 0.82
            font.family: Style.font.family
            font.pixelSize: root.secondarySize
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
          }

          Text {
            objectName: "modelLabel"
            Layout.preferredWidth: root.modelColumn
            Layout.maximumWidth: root.modelColumn
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: root.displayModel(agentModel)
            horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
            color: Commons.Color.popups.text
            opacity: entryRow.dimmed ? 1 : 0.82
            font.family: Style.font.family
            font.pixelSize: root.secondarySize
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
          }

          Text {
            objectName: "ageLabel"
            Layout.preferredWidth: root.ageColumn
            Layout.maximumWidth: root.ageColumn
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: root.formatAge(agentSince)
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: root.rowTextSize
            horizontalAlignment: root.mirrored ? Text.AlignLeft : Text.AlignRight
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
          }

          Text {
            objectName: "tagLabel"
            visible: root.tagColumn > 0
            Layout.preferredWidth: root.tagColumn
            Layout.maximumWidth: root.tagColumn
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: root.markText(agentMachineTag, agentSubagent)
            horizontalAlignment: root.mirrored ? Text.AlignRight : Text.AlignLeft
            color: Commons.Color.popups.text
            opacity: entryRow.dimmed ? 1 : 0.82
            font.family: Style.font.family
            font.pixelSize: root.secondarySize
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
          }
        }

        RowMouse {
          objectName: "agentMouse"
          anchors.fill: parent
          onPositionChanged: function(mouse) { root.setCursor(entryRow.entryAddress) }
          onClicked: function(mouse) {
            root.clearJumpFailure()
            if (mouse && mouse.button === Qt.RightButton) {
              root.setCursor(entryRow.entryAddress)
              root.copyAddress(entryRow.entryAddress)
              return
            }
            if (root.service && root.service.jumping) return
            root.setCursor(entryRow.entryAddress)
            root.activateCursor()
          }
        }
      }
    }
  }
}
