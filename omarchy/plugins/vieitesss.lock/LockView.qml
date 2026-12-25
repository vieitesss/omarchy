// Terminal-style lock screen: a clock above a terminal window with the screensaver
// logo, a little system info and the unlock prompt.
//
// Only this file differs from Omarchy's omarchy.lock. Service.qml (PAM,
// session lock, idle) is the cloned original, so the properties, signals and
// functions here are the interface it expects and must stay.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  // Set by Service.qml. This design draws no wallpaper, so the background ones
  // are accepted and ignored.
  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property string backgroundVersionPrefix: "v"
  property size wallpaperDecodeSize: Qt.size(0, 0)
  property bool loadBackground: true
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property string passwordText: ""
  property bool syncingPasswordText: false
  property bool viewReady: false

  property bool blinkOn: true
  // Steps of the opening animation: typed characters first, then info lines.
  // It is decoration only; the password field takes input from the first frame.
  property int step: 0

  readonly property string command: "fastfetch && unlock"
  readonly property string userName: String(Quickshell.env("USER") || "user")
  readonly property string hostName: String(hostFile.text() || "").trim() || "localhost"
  readonly property string kernel: String(kernelFile.text() || "").trim()
  readonly property string uptime: formatUptime(parseFloat(String(uptimeFile.text() || "0")))
  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!(battery && battery.isPresent)
  readonly property real charge: hasBattery ? Math.max(0, Math.min(1, battery.percentage)) : 0

  readonly property bool errorState: failureMessage.length > 0
  readonly property color accent: errorState ? Commons.Color.urgent : Commons.Color.accent
  readonly property color dim: Util.alpha(Commons.Color.foreground, 0.55)
  readonly property int fontSize: Math.round(Style.font.heading * 1.05)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  // Waking a DPMS-blanked display can stall the compositor for seconds while
  // the monitor modesets, so the wake key's release arrives late and client-side
  // key repeat floods the field with that character. A held key has no business
  // typing a password; only holding Backspace/Delete to clear stays useful.
  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  // The field loses focus while a password is checked (it is disabled then),
  // and forcing focus onto it would not stick until the check ends.
  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  function formatUptime(seconds) {
    if (!(seconds > 0)) return ""
    const days = Math.floor(seconds / 86400)
    const hours = Math.floor(seconds % 86400 / 3600)
    const minutes = Math.floor(seconds % 3600 / 60)
    return (days ? days + "d " : "") + (hours ? hours + "h " : "") + minutes + "m"
  }

  function replay() {
    step = Style.reduceMotion ? command.length + 10 : 0
  }

  onPasswordTextChanged: syncPasswordText()
  // Shake on a wrong password, not on initial construction or reset to 0.
  onFailedAttemptsChanged: {
    if (viewReady && failedAttempts > 0 && !Style.reduceMotion) shake.restart()
  }
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }
  onLoadBackgroundChanged: {
    if (loadBackground) {
      uptimeFile.reload()
      replay()
    }
  }

  // A VT switch takes the keyboard away and Qt drops the field's focus with it.
  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    viewReady = true
    replay()
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  FileView { id: hostFile; path: "/etc/hostname"; blockLoading: true }
  FileView { id: kernelFile; path: "/proc/sys/kernel/osrelease"; blockLoading: true }
  FileView { id: uptimeFile; path: "/proc/uptime"; blockLoading: true }
  FileView {
    id: logoFile
    path: String(Quickshell.env("HOME")) + "/.config/omarchy/branding/screensaver.txt"
    blockLoading: true
  }

  SystemClock {
    id: clock
    precision: SystemClock.Seconds
  }

  Timer {
    interval: 35
    repeat: true
    running: root.step < root.command.length + 10
    onTriggered: root.step += 1
  }

  Timer {
    interval: 530
    repeat: true
    running: root.inputEnabled && !Style.reduceMotion
    onTriggered: root.blinkOn = !root.blinkOn
    onRunningChanged: root.blinkOn = true
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.loadBackground
    onTriggered: uptimeFile.reload()
  }

  component Line: Text {
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: root.fontSize
  }

  // One "key  value" row of the system info, revealed in turn.
  component Info: Row {
    id: info
    property int order: 0
    property string label: ""
    property string value: ""
    spacing: 0
    opacity: root.step > root.command.length + order ? 1 : 0

    Line { width: root.fontSize * 6; text: info.label; color: Commons.Color.accent; font.bold: true }
    Line { text: info.value }
  }

  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0.0; color: Commons.Color.background }
      GradientStop { position: 1.0; color: Qt.tint(Commons.Color.background, Util.alpha(Commons.Color.accent, 0.14)) }
    }

    // Scanlines, like an old screen.
    Column {
      anchors.fill: parent
      spacing: 3
      clip: true
      Repeater {
        model: Math.ceil(root.height / 4)
        Rectangle { width: root.width; height: 1; color: Util.alpha(Commons.Color.foreground, 0.025) }
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.forcePasswordFocus() }
      onPositionChanged: root.wakeRequested()
    }

    Column {
      anchors.centerIn: parent
      spacing: 36
      scale: Math.min(1, root.width * 0.94 / Math.max(1, width), root.height * 0.92 / Math.max(1, height))

      Column {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 2

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 12
          Line {
            id: hoursMinutes
            text: Qt.formatDateTime(clock.date, "HH:mm")
            font.pixelSize: 112
          }
          Line {
            anchors.baseline: hoursMinutes.baseline
            text: Qt.formatDateTime(clock.date, "ss")
            color: Commons.Color.accent
            font.pixelSize: 36
          }
        }

        Line {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(clock.date, "dddd, d MMMM yyyy")
          color: root.dim
        }
      }

      Rectangle {
        id: terminal
        anchors.horizontalCenter: parent.horizontalCenter
        width: 980
        height: body.y + body.height + 24
        radius: 14
        color: Util.alpha(Qt.darker(Commons.Color.background, 1.35), 0.92)
        border.width: 2
        border.color: root.accent

        transform: Translate {
          id: offset
          SequentialAnimation on x {
            id: shake
            running: false
            NumberAnimation { to: -18; duration: 45; easing.type: Easing.OutQuad }
            NumberAnimation { to: 15; duration: 65; easing.type: Easing.InOutSine }
            NumberAnimation { to: -10; duration: 55; easing.type: Easing.InOutSine }
            NumberAnimation { to: 5; duration: 45; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0; duration: 40; easing.type: Easing.OutQuad }
          }
        }

        // Title bar
        Item {
          id: titleBar
          width: parent.width
          height: 40

          Row {
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9
            Repeater {
              model: [Commons.Color.urgent, Util.alpha(Commons.Color.foreground, 0.45), Commons.Color.accent]
              Rectangle { required property color modelData; width: 12; height: 12; radius: 6; color: modelData }
            }
          }

          Line {
            anchors.centerIn: parent
            text: root.userName + "@" + root.hostName + ": ~"
            color: root.dim
            font.pixelSize: Math.round(root.fontSize * 0.85)
          }

          Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Util.alpha(Commons.Color.foreground, 0.15)
          }
        }

        Column {
          id: body
          x: 28
          y: titleBar.height + 20
          width: parent.width - 56
          spacing: 16

          Row {
            Line { text: "❯ "; color: Commons.Color.accent; font.bold: true }
            Line { text: root.command.slice(0, root.step) }
          }

          Row {
            spacing: 32

            Item {
              width: 500
              height: 312

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                // Blank braille cells keep the columns aligned where the font
                // gives a space another width.
                text: String(logoFile.text() || "").replace(/ /g, "\u2800")
                color: Commons.Color.accent
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                scale: Math.min(1, parent.width / Math.max(1, implicitWidth), parent.height / Math.max(1, implicitHeight))
              }
            }

            Column {
              anchors.verticalCenter: parent.verticalCenter
              width: body.width - 532
              spacing: 9

              Line {
                text: root.userName + "@" + root.hostName
                width: parent.width
                elide: Text.ElideRight
                color: Commons.Color.accent
                font.bold: true
                opacity: root.step > root.command.length ? 1 : 0
              }
              Line {
                text: "─".repeat(24)
                color: root.dim
                opacity: root.step > root.command.length + 1 ? 1 : 0
              }
              Info { order: 2; label: "os"; value: "Omarchy (Arch)" }
              Info { order: 3; label: "kernel"; value: root.kernel }
              Info { order: 4; label: "wm"; value: "Hyprland" }
              Info { order: 5; label: "uptime"; value: root.uptime }
              Info {
                order: 6
                visible: root.hasBattery
                label: "battery"
                value: "█".repeat(Math.round(root.charge * 10)) + "░".repeat(10 - Math.round(root.charge * 10))
                  + " " + Math.round(root.charge * 100) + "%" + (UPower.onBattery ? "" : " ⚡")
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Util.alpha(Commons.Color.foreground, 0.15)
          }

          Row {
            width: parent.width

            Line {
              id: prompt
              text: "[unlock] password for " + root.userName + ": "
            }

            TextInput {
              id: passwordInput
              width: parent.width - prompt.width
              height: prompt.height
              clip: true
              activeFocusOnPress: true
              enabled: root.inputEnabled && !root.authenticatingPassword
              readOnly: root.authenticatingPassword
              echoMode: TextInput.Password
              passwordCharacter: "\u25CF"
              passwordMaskDelay: 0
              color: Commons.Color.foreground
              selectionColor: Commons.Color.lock.selection
              selectedTextColor: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: root.fontSize
              // The block cursor below replaces the built-in one.
              cursorDelegate: Item {}

              onTextChanged: {
                if (!root.syncingPasswordText) root.passwordTextEdited(text)
                if (text.length > 0) root.wakeRequested()
                if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
              }

              onAccepted: {
                var submitted = root.passwordText
                root.passwordTextEdited("")
                if (submitted.length > 0) root.submitPassword(submitted)
              }

              Keys.onPressed: function(event) {
                root.wakeRequested()
                if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
                  event.accepted = true
                  return
                }
                if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
                  root.passwordTextEdited("")
                  event.accepted = true
                }
              }

              Rectangle {
                x: passwordInput.cursorRectangle.x
                width: Math.round(root.fontSize * 0.6)
                height: parent.height
                color: root.accent
                visible: !root.authenticatingPassword && root.blinkOn
              }
            }
          }

          // Status line: always takes its space, so the window does not jump.
          Line {
            width: parent.width
            elide: Text.ElideRight
            text: root.authenticatingPassword ? Commons.I18n.t("lock.checking")
              : root.errorState ? "✗ " + root.failureMessage
              : root.fingerprintConfigured && root.fingerprintUnavailable ? Commons.I18n.t("lock.fingerprintUnavailable")
              : root.fingerprintConfigured ? "󰈷"
              : "enter ⏎ to unlock · esc to clear"
            color: root.errorState || (root.fingerprintConfigured && root.fingerprintUnavailable)
              ? Commons.Color.urgent : root.dim
          }
        }
      }
    }
  }
}
