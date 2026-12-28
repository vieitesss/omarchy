pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Commons as Commons

// Saves one picture of the plugin's real BarWidget.qml in every state: before
// the first snapshot, zero, waiting, asking, and each failure reason.
ShellRoot {
  id: root

  readonly property var states: [
    { label: "connecting", service: { condition: "connecting", waiting: 0, asking: 0, live: 0, error: "" } },
    { label: "zero", service: { condition: "ok", waiting: 0, asking: 0, live: 4, error: "" } },
    { label: "waiting", service: { condition: "ok", waiting: 1, asking: 0, live: 2, error: "" } },
    { label: "many", service: { condition: "ok", waiting: 12, asking: 0, live: 15, error: "" } },
    { label: "asking", service: { condition: "ok", waiting: 4, asking: 2, live: 6, error: "" } },
    { label: "missing", service: { condition: "error", waiting: 0, asking: 0, live: 0, error: "missing" } },
    { label: "old", service: { condition: "error", waiting: 0, asking: 0, live: 0, error: "old" } },
    { label: "invalid", service: { condition: "error", waiting: 0, asking: 0, live: 0, error: "invalid" } },
    { label: "ended", service: { condition: "error", waiting: 0, asking: 0, live: 0, error: "ended" } },
    { label: "silent", service: { condition: "error", waiting: 0, asking: 0, live: 0, error: "silent" } }
  ]

  component Sheet: Column {
    id: sheet
    property bool vertical: false
    spacing: 4

    QtObject {
      id: bar
      property bool vertical: sheet.vertical
      property int barSize: vertical ? Commons.Style.bar.sizeVertical : Commons.Style.bar.sizeHorizontal
      property string fontFamily: Quickshell.env("FONT") || Commons.Style.font.family
      property color barForeground: Commons.Color.foreground
      property color urgent: Commons.Color.urgent
      property bool foregroundAnimationEnabled: false
      property var shell: null
    }

    Repeater {
      model: root.states
      Row {
        id: line
        required property var modelData
        height: sheet.vertical ? 78 : 32
        spacing: 8

        Text {
          width: 76
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: line.modelData.label
          color: Commons.Color.foreground
          font.family: bar.fontFamily
          font.pixelSize: 11
        }
        Item {
          id: cell
          width: sheet.vertical ? 46 : 130
          height: sheet.vertical ? 76 : 30
          Component.onCompleted: {
            const component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
            if (component.status === Component.Ready)
              component.createObject(cell, { bar: bar, service: line.modelData.service })
            else
              console.log("PREVIEW_ERROR " + component.errorString())
          }
        }
      }
    }
  }

  FloatingWindow {
    implicitWidth: paper.width
    implicitHeight: paper.height
    Rectangle {
      id: paper
      width: sheets.width + 20
      height: sheets.height + 20
      color: Commons.Color.background
      Row {
        id: sheets
        x: 10
        y: 10
        spacing: 20
        Sheet {}
        Sheet { vertical: true }
      }
    }
  }

  Timer {
    interval: 600
    running: true
    onTriggered: paper.grabToImage(image => {
      image.saveToFile(Quickshell.env("PICTURE"))
      Qt.exit(0)
    })
  }
}
