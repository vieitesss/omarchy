pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Commons as Commons

// Saves one picture of the plugin's real BarWidget.qml in every state at several
// levels: at bar size, and enlarged. tests/battery.test.sh runs it, once for each
// theme and font, when it is given a folder.
ShellRoot {
  id: root

  readonly property var levels: [0, 10, 11, 25, 45, 65, 80, 95, 100]
  readonly property var states: ["battery", "charging", "held", "idle", "full", "unknown", "failed"]

  component Sheet: Column {
    id: sheet
    property bool vertical: false
    QtObject {
      id: bar
      property bool vertical: sheet.vertical
      property int barSize: vertical ? Commons.Style.bar.sizeVertical : Commons.Style.bar.sizeHorizontal
      property string fontFamily: Quickshell.env("FONT")
      property color barForeground: Commons.Color.foreground
      property color urgent: Commons.Color.urgent
      property var shell: null
    }
    Repeater {
      model: root.states
      Row {
        id: line
        required property string modelData
        Text {
          width: 60
          anchors.verticalCenter: parent.verticalCenter
          text: line.modelData
          color: Commons.Color.foreground
          font.pixelSize: 11
        }
        Repeater {
          model: root.levels
          Item {
            id: cell
            required property int modelData
            width: sheet.vertical ? 30 : 66
            height: sheet.vertical ? 44 : 26
            Component.onCompleted: {
              const component = Qt.createComponent("file://" + Quickshell.env("PLUGIN_DIR") + "/BarWidget.qml")
              component.createObject(cell, { bar: bar, service: {
                ready: line.modelData !== "unknown", status: line.modelData === "failed" ? "battery" : line.modelData, level: cell.modelData,
                readFailed: line.modelData === "failed", recordFailed: false, recordingSince: 0, refresh: () => {}
              } })
            }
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
    interval: 500
    running: true
    onTriggered: paper.grabToImage(image => { image.saveToFile(Quickshell.env("PICTURE")); Qt.exit(0) })
  }
}
