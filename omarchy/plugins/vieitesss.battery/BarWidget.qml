pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "vieitesss.battery"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The plugin's Service.qml, shared by the widgets on every monitor.
  property var service: null
  // open(), close() and opened are what the shell looks for to open the panel
  // with a key, and the other two to move between panels with Tab.
  property bool opened: false
  property bool popoutSwitchClosing: false

  readonly property bool ready: service !== null && service.ready
  readonly property string statusText: ready ? strings.t("status." + service.status) : ""
  readonly property string errorText: service === null ? ""
    : service.readFailed ? strings.t("readFailed")
    : service.switchFailed ? strings.t("switchFailed")
    : service.saveFailed ? strings.t("saveFailed") : ""
  readonly property string historyText: service === null ? ""
    : service.recordFailed ? strings.t("recordFailed")
    : service.recordingSince > 0 ? strings.t("recordingSince").arg(new Date(service.recordingSince)
      .toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "d MMM yyyy")) : ""
  readonly property var icons: ({ battery: "󰁹", charging: "󰂄", held: "󰌾", full: "󰂅", idle: "󰚥" })

  function open() { opened = true }
  function close() { opened = false }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(() => { popoutSwitchClosing = false })
  }
  function switchPanel(direction) { if (bar) bar.switchPanelFrom(root, direction) }

  onOpenedChanged: if (opened && service) service.refresh()

  // The shell can start the service after the widget, and says nothing when it does.
  Timer {
    interval: 500
    repeat: true
    triggeredOnStart: true
    running: root.service === null && root.bar !== null
    onTriggered: root.service = root.bar.shell ? root.bar.shell.serviceFor("vieitesss.battery") : null
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.errorText !== ""
    text: !root.ready ? "󰂑"
      : root.icons[root.service.status] + (root.vertical ? "\n" : " ") + Commons.I18n.formatNumber(Math.round(root.service.level)) + (root.vertical ? "" : "%")
    tooltipText: root.errorText || (root.ready
      ? strings.t("tooltip").arg(Commons.I18n.formatNumber(Math.round(root.service.level))).arg(root.statusText) : strings.t("title"))
    onPressed: root.opened = !root.opened
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)
    content: PanelContent { widget: root }
  }
}
