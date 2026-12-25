import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Reads the battery and remembers whether to hold it. One instance serves the
// widget on every monitor.
Scope {
  id: root

  property int level: 0
  property int deviceState: 0
  property real watts: 0
  property real health: 0
  property int cycles: 0
  property bool longLife: false
  property bool onBattery: false
  property bool ready: false
  property bool readFailed: false

  // Anything but a stored "off" holds, so a first start does.
  property bool hold: holdFile.text().trim() !== "off"

  readonly property bool busy: reader.running

  // UPower's numbers for the battery's State.
  readonly property int stateCharging: 1
  readonly property int stateFull: 4

  readonly property string status: {
    if (onBattery) return "battery"
    if (deviceState === stateCharging) return "charging"
    if (longLife) return "held"
    return deviceState === stateFull ? "full" : "idle"
  }

  function refresh() {
    if (!reader.running) reader.running = true
  }

  function setHold(on) {
    hold = on
    holdFile.setText(on ? "on\n" : "off\n")
    refresh()
  }

  function take(text) {
    try {
      const values = text.trim().split("\n").map(line => JSON.parse(line).data)
      if (values.length !== 7) throw new Error("expected 7 values, got " + values.length)
      level = Math.round(values[0])
      deviceState = values[1]
      watts = values[2]
      health = values[3]
      cycles = values[4]
      longLife = values[5]
      onBattery = values[6]
      ready = true
      readFailed = false
    } catch (e) {
      readFailed = true
    }
  }

  Component.onCompleted: refresh()

  FileView {
    id: holdFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/vieitesss.battery/hold"
    blockLoading: true
    blockWrites: true
    atomicWrites: true
    printErrors: false
  }

  Process {
    id: reader
    command: [Qt.resolvedUrl("read.sh").toString().replace(/^file:\/\//, "")]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.take(text) }
  }

  Timer {
    interval: 30000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // Plugging and unplugging shows at once instead of at the next reading.
  Connections {
    target: UPower
    function onOnBatteryChanged() { root.refresh() }
  }
}
