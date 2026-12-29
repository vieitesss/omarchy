import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property string query: ""
  property string base: Quickshell.env("HOME")
  property var paths: []
  property int selectedIndex: 0
  property bool listPending: false
  property bool loaded: false
  // Where to open, in Hyprland's global coordinates: the focused app's text
  // cursor, else its window, else null for the middle of the screen.
  property var caret: null
  property var appWindow: null
  property bool opening: false

  readonly property string home: Quickshell.env("HOME")
  readonly property int rowHeight: Style.font.bodySmall + Style.spacing.sm * 2
  readonly property int visibleRows: 8

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function scriptPath(name) { return Qt.resolvedUrl(name).toString().replace(/^file:\/\//, "") }

  function open(payloadJson) {
    if (opened || opening) return
    filter.text = ""
    query = ""
    paths = []
    selectedIndex = 0
    loaded = false
    base = home
    opening = true
    cwdProcess.running = true
    // Opening takes the focus from the app, and its text cursor with it, so
    // the window waits for this answer.
    caretProcess.running = true
  }

  function show() {
    if (!opening) return
    opening = false
    opened = true
    Qt.callLater(function() { filter.forceActiveFocus() })
  }

  function close() { opening = false; opened = false }

  function dismiss() {
    close()
    if (shell && typeof shell.hide === "function") shell.hide((manifest && manifest.id) || "vieitesss.paths")
  }

  function shorten(path) {
    return path === home || path.indexOf(home + "/") === 0 ? "~" + path.slice(home.length) : path
  }

  function label(path) {
    var prefix = base === "/" ? "/" : base + "/"
    // The base folder itself has nothing left after its prefix, so name it in full.
    return path !== prefix && path.indexOf(prefix) === 0 ? path.slice(prefix.length) : shorten(path)
  }

  // One listing at a time; a change during it runs once more afterwards.
  function refresh() {
    if (lister.running) { listPending = true; return }
    listPending = false
    lister.command = [scriptPath("list.sh"), base, query]
    lister.running = true
  }

  function setQuery(next) { filter.text = next }

  function queryEdited() {
    if (!opened) return
    query = filter.text
    selectedIndex = 0
    debounce.restart()
  }

  function select(delta) {
    if (paths.length === 0) return
    selectedIndex = (selectedIndex + delta + paths.length) % paths.length
    list.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function complete() {
    // The first path is the folder already typed, so complete to what is in it.
    var index = selectedIndex === 0 && query.endsWith("/") ? 1 : selectedIndex
    if (index < paths.length) setQuery(shorten(paths[index]))
  }

  function insert(relative) {
    if (selectedIndex >= paths.length) return
    var command = [scriptPath("insert.sh"), paths[selectedIndex]]
    if (relative) command.push(base)
    dismiss()
    Quickshell.execDetached(command)
  }

  Timer { id: debounce; interval: 40; onTriggered: root.refresh() }

  Process {
    id: cwdProcess
    command: ["omarchy-cmd-terminal-cwd"]
    stdout: StdioCollector {
      onStreamFinished: {
        var dir = text.trim()
        if (dir.charAt(0) === "/") root.base = dir
        root.refresh()
      }
    }
  }

  Process {
    id: caretProcess
    // "caret" comes from the Hyprland plugin in caret/; without it, or in an
    // app that reports no text cursor, the active window is used.
    command: ["sh", "-c", "hyprctl caret; echo; hyprctl activewindow -j"]
    stdout: StdioCollector {
      onStreamFinished: {
        var match = /^(-?\d+) (-?\d+) (\d+) (\d+)\s/.exec(text)
        root.caret = match && Number(match[4]) > 0
          ? { x: Number(match[1]), y: Number(match[2]), height: Number(match[4]) } : null
        root.appWindow = null
        try {
          var win = JSON.parse(text.slice(text.indexOf("{")))
          if (win.at && win.size) root.appWindow = { x: win.at[0], y: win.at[1], width: win.size[0], height: win.size[1] }
        } catch (e) {}
        root.show()
      }
    }
  }

  Process {
    id: lister
    stdout: StdioCollector {
      onStreamFinished: {
        if (root.listPending) return
        root.paths = text.split("\n").filter(function(line) { return line.length > 0 }).slice(0, 200)
        root.selectedIndex = 0
        root.loaded = true
        list.positionViewAtBeginning()
      }
    }
    onExited: if (root.listPending) Qt.callLater(root.refresh)
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "vieitesss-paths"

    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    BorderSurface {
      id: card
      readonly property int gap: Style.space(4)
      readonly property real originX: panel.targetMonitor ? panel.targetMonitor.x : 0
      readonly property real originY: panel.targetMonitor ? panel.targetMonitor.y : 0
      readonly property var area: root.appWindow || { x: originX, y: originY, width: panel.width, height: panel.height }
      readonly property real maxX: panel.width - width - Style.gapsOut
      readonly property real maxY: panel.height - height - Style.gapsOut
      readonly property real below: root.caret ? root.caret.y - originY + root.caret.height + gap : 0
      readonly property real above: root.caret ? root.caret.y - originY - gap - height : 0
      // Under the text cursor, or over it when there is no room below, so the
      // line being typed stays visible.
      readonly property real wantedX: root.caret ? root.caret.x - originX : area.x - originX + (area.width - width) / 2
      readonly property real wantedY: root.caret ? (below <= maxY ? below : above) : area.y - originY + (area.height - height) / 2
      x: Math.round(Math.max(Style.gapsOut, Math.min(wantedX, maxX)))
      y: Math.round(Math.max(Style.gapsOut, Math.min(wantedY, maxY)))
      width: Math.min(Style.space(380), panel.width - Style.gapsOut * 2)
      height: column.implicitHeight + contentTopInset + contentBottomInset
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.lg

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        Keys.onPressed: function(event) {
          var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
          event.accepted = true
          if (event.key === Qt.Key_Escape) root.dismiss()
          else if (event.key === Qt.Key_Down || (ctrl && (event.key === Qt.Key_N || event.key === Qt.Key_J))) root.select(1)
          else if (event.key === Qt.Key_Up || (ctrl && (event.key === Qt.Key_P || event.key === Qt.Key_K))) root.select(-1)
          else if (event.key === Qt.Key_Tab) root.complete()
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.insert((event.modifiers & Qt.ShiftModifier) !== 0)
          else if (ctrl && (event.key === Qt.Key_Backspace || event.key === Qt.Key_W)) root.setQuery(root.query.replace(/[^\/]*\/?$/, ""))
          else if (ctrl && event.key === Qt.Key_U) root.setQuery("")
          else event.accepted = false
        }
      }

      Column {
        id: column
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        spacing: Style.spacing.md

        // FilterInput, not key events: dead keys and AltGr (~ on a Spanish
        // keyboard) arrive as input-method text.
        FilterInput {
          id: filter
          keyHandler: keyCatcher
          width: parent.width
          leftPadding: Style.spacing.md
          rightPadding: Style.spacing.md
          maximumLength: 1024
          color: Commons.Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.body
          onTextChanged: root.queryEdited()

          Text {
            textFormat: Text.PlainText
            anchors.fill: parent
            anchors.leftMargin: Style.spacing.md
            visible: !filter.text && !filter.preeditText
            text: strings.t("search")
            color: Commons.Color.menu.text
            opacity: 0.58
            font: filter.font
          }
        }

        ListView {
          id: list
          width: parent.width
          height: root.rowHeight * root.visibleRows
          model: root.paths
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            required property int index
            required property string modelData
            readonly property bool current: index === root.selectedIndex
            readonly property bool directory: modelData.charAt(modelData.length - 1) === "/"
            width: list.width
            height: root.rowHeight
            radius: Style.cornerRadius
            color: current ? Commons.Color.menu.selectedBackground : "transparent"

            Text {
              id: icon
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.leftMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              width: Style.font.body * 1.5
              text: parent.directory ? "󰉋" : "󰈔"
              color: parent.current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
              opacity: parent.directory ? 1 : 0.6
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.heading
            }

            Text {
              textFormat: Text.PlainText
              anchors.left: icon.right
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.rightMargin: Style.spacing.md
              verticalAlignment: Text.AlignVCenter
              text: root.label(parent.modelData)
              color: parent.current ? Commons.Color.menu.selectedText : Commons.Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideMiddle
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: { root.selectedIndex = parent.index; root.insert(false) }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: root.loaded && root.paths.length === 0
            text: strings.t("noMatches")
            color: Commons.Color.menu.text
            opacity: 0.7
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        Item {
          width: parent.width
          height: hint.implicitHeight
          opacity: 0.5

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: hint.left
            anchors.leftMargin: Style.spacing.md
            anchors.rightMargin: Style.spacing.lg
            text: root.shorten(root.base)
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideLeft
          }

          Text {
            id: hint
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.rightMargin: Style.spacing.md
            text: strings.t("hint")
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
