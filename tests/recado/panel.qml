import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// Saves pictures of the real panel, through BarWidget.qml and PanelContent.qml,
// for each scenario. PICTURE_DIR is where the PNGs go.
ShellRoot {
  id: root

  function ago(seconds) { return new Date(Date.now() - seconds * 1000).toISOString() }
  function agent(id, overrides) {
    return Object.assign({
      id: id, address: "recado://local/" + id, name: "agent-" + id,
      depth: 0, state: "idle", waiting: false, dir: "~/w/" + id,
      harness: "claude", model: "claude-opus-5-6", since: ago(125)
    }, overrides || {})
  }

  function treeSnapshot() {
    return {
      v: 1, waiting: 2, asking: 1,
      machines: [
        { name: "local", status: "ok", as_of: ago(30), agents: [
          agent("a1", { depth: 0, state: "busy", dir: "~/personal/omarchy-recado",
            harness: "claude", model: "claude-opus-5-6", since: ago(3 * 3600) }),
          agent("a2", { depth: 1, state: "idle", waiting: true,
            dir: "~/personal/omarchy-recado/omarchy/plugins/vieitesss.recado/very/long/directory/path",
            harness: "pi", model: "anthropic/claude-sonnet-4-5", since: ago(12 * 60) }),
          agent("a3", { depth: 2, state: "asking", waiting: true, dir: "~/personal/recado",
            harness: "codex", model: "gpt-5", since: ago(45) }),
          { id: "a4", address: "recado://local/a4", name: "agent-a4", depth: 1, state: "idle", waiting: false },
          agent("a5", { depth: 0, state: "compacting", dir: "~/w/sub",
            harness: "opencode", model: "claude-haiku-4-5", since: ago(2 * 86400),
            subagent: true, machine: "box" })
        ] },
        { name: "rpi", status: "ok", agents: [
          agent("r1", { address: "recado://rpi/r1", depth: 0, state: "busy",
            dir: "/srv/recado", harness: "claude", model: "claude-opus-5-6", since: ago(3 * 3600) })
        ] }
      ]
    }
  }

  function nobodySnapshot() {
    return {
      v: 1, waiting: 0, asking: 0,
      machines: [
        { name: "local", status: "ok", as_of: ago(20), agents: [
          agent("n1", { depth: 0, state: "busy", dir: "~/personal/recado",
            harness: "claude", model: "claude-opus-5-6", since: ago(8 * 60) }),
          agent("n2", { depth: 0, state: "idle", dir: "~/personal/omarchy",
            harness: "pi", model: "claude-sonnet-4-5", since: ago(2 * 3600) })
        ] },
        { name: "rpi", status: "ok", as_of: ago(20), agents: [] }
      ]
    }
  }

  function unreachableSnapshot() {
    return {
      v: 1, waiting: 0, asking: 0,
      machines: [
        { name: "local", status: "ok", as_of: ago(20), agents: [
          agent("a1", { depth: 0, state: "busy", dir: "~/personal/recado", since: ago(120) }),
          agent("a2", { depth: 0, state: "idle", dir: "~/personal/omarchy",
            harness: "pi", model: "claude-sonnet-4-5", since: ago(300) })
        ] },
        { name: "rpi", status: "unreachable", error: "no answer in 10s", as_of: ago(120), agents: [
          agent("g1", { address: "recado://rpi/g1", depth: 0, state: "busy", dir: "/srv/work",
            harness: "pi", model: "claude-haiku-4-5", since: ago(600) }),
          { id: "g2", address: "recado://rpi/g2", name: "agent-g2", depth: 0, state: "gone",
            dir: "/srv/old", harness: "claude", model: "claude-opus-5-6" },
          { id: "g3", address: "recado://rpi/g3", name: "agent-g3", depth: 0, state: "unknown", dir: "/srv/never" }
        ] },
        { name: "box", status: "connecting", agents: [
          { id: "u1", address: "recado://box/u1", name: "agent-u1", depth: 0, state: "unknown", dir: "/home/x/new" }
        ] },
        { name: "nas", status: "unreachable", error: "ssh failed", agents: [] },
        { name: "spare", status: "ok", as_of: ago(20), agents: [] }
      ]
    }
  }

  function manySnapshot() {
    var agents = []
    var waiting = 0, asking = 0
    for (var i = 0; i < 18; i++) {
      var state = i % 5 === 2 ? "asking" : (i % 3 === 0 ? "busy" : "idle")
      var waits = state === "asking" || (state === "idle" && i % 4 === 0)
      if (waits) waiting++
      if (state === "asking") asking++
      agents.push(agent("m" + i, {
        depth: i % 3 === 1 ? 1 : 0, state: state, waiting: waits,
        dir: "~/work/" + i,
        harness: i % 2 ? "pi" : "claude", model: i % 2 ? "claude-sonnet-4-5" : "claude-opus-5-6",
        since: ago(60 * (i + 1))
      }))
    }
    return { v: 1, waiting: waiting, asking: asking,
      machines: [{ name: "local", status: "ok", as_of: ago(20), agents: agents }] }
  }

  readonly property var scenarios: [
    { id: "tree", condition: "ok", waiting: 2, asking: 1, live: 6, snapshot: treeSnapshot() },
    { id: "nobody", condition: "ok", waiting: 0, asking: 0, live: 2, snapshot: nobodySnapshot() },
    { id: "unreachable", condition: "ok", waiting: 0, asking: 0, live: 3, snapshot: unreachableSnapshot() },
    { id: "failing", condition: "error", error: "ended", waiting: 0, asking: 0, live: 0, snapshot: null },
    { id: "many", condition: "ok", waiting: 7, asking: 4, live: 18, snapshot: manySnapshot() },
    { id: "jumpfail", condition: "ok", waiting: 2, asking: 1, live: 6, snapshot: treeSnapshot(),
      jumpFailureKind: "recado", jumpFailureDetail: "agent agent-a3 is gone" },
    { id: "copied", condition: "ok", waiting: 2, asking: 1, live: 6, snapshot: treeSnapshot(),
      jumpFailureKind: "copied", jumpFailureDetail: "recado://local/a1" }
  ]

  component FakeService: QtObject {
    property var snapshot: null
    property string condition: "ok"
    property string error: ""
    property int waiting: 0
    property int asking: 0
    property int live: 0
    property var openPanels: []
    property int remoteSeconds: 60
    property bool jumping: false
    property string jumpFailureKind: ""
    property string jumpFailureDetail: ""
    function jump(address) {}
    function cancelJump() { jumpFailureKind = ""; jumpFailureDetail = "" }
    function clearJumpFailure() { jumpFailureKind = ""; jumpFailureDetail = "" }
    function panelOpened(owner) { openPanels = openPanels.concat([owner]); setRemote(10) }
    function panelClosed(owner) {
      openPanels = openPanels.filter(item => item !== owner)
      if (openPanels.length === 0) setRemote(60)
    }
    function setRemote(seconds) { remoteSeconds = seconds }
  }

  function findPanel(item) {
    if (!item) return null
    if (item.objectName === "panel") return item
    var kids = Array.from(item.children || [])
    for (var i = 0; i < kids.length; i++) {
      var found = findPanel(kids[i])
      if (found) return found
    }
    return null
  }

  component Preview: Rectangle {
    id: paper
    required property var modelData
    readonly property var scenario: modelData
    readonly property var panelItem: widgetItem ? findPanel(widgetItem) : null
    readonly property real panelHeight: panelItem ? panelItem.height : 0
    property var widgetItem: null
    width: 572
    height: 32 + (panelHeight > 0 ? panelHeight : 40)
    radius: Style.cornerRadius
    color: Commons.Color.background
    border.width: 1
    border.color: Commons.Color.popups.border

    FakeService {
      id: svc
      snapshot: paper.scenario.snapshot
      condition: paper.scenario.condition || "ok"
      error: paper.scenario.error || ""
      waiting: paper.scenario.waiting || 0
      asking: paper.scenario.asking || 0
      live: paper.scenario.live || 0
      jumpFailureKind: paper.scenario.jumpFailureKind || ""
      jumpFailureDetail: paper.scenario.jumpFailureDetail || ""
    }

    QtObject {
      id: fakeBar
      property bool vertical: false
      property int barSize: Style.bar.sizeHorizontal
      property string fontFamily: Quickshell.env("FONT") || Style.font.family
      property color barForeground: Commons.Color.foreground
      property color urgent: Commons.Color.urgent
      property bool foregroundAnimationEnabled: false
      property var shell: null
    }

    Loader {
      id: loader
      x: 16
      y: 16
      active: true
      source: "file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml"
      onLoaded: {
        item.service = svc
        item.bar = fakeBar
        paper.widgetItem = item
        item.open()
      }
    }
  }

  FloatingWindow {
    id: win
    visible: true
    implicitWidth: 612
    implicitHeight: Math.max(1900, board.height + 40)
    color: Commons.Color.background
    Column {
      id: board
      x: 20
      y: 20
      spacing: 16
      Repeater {
        id: previews
        model: root.scenarios
        Preview {}
      }
    }
  }

  Timer {
    id: shooter
    interval: 1000
    running: true
    property int saved: 0
    property string dir: Quickshell.env("PICTURE_DIR")
    function save(paper) {
      var name = paper.scenario.id
      paper.grabToImage(function(image) {
        image.saveToFile(shooter.dir + "/" + name + ".png")
        shooter.saved++
        if (shooter.saved === previews.count) Qt.exit(0)
      })
    }
    onTriggered: {
      for (var i = 0; i < previews.count; i++) save(previews.itemAt(i))
    }
  }
}
