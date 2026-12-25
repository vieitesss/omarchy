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
  property bool popupOpen: false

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

  function close() { popupOpen = false }

  onPopupOpenChanged: if (popupOpen && service) service.refresh()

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
    onPressed: root.popupOpen = !root.popupOpen
  }

  component Reading: Item {
    id: row
    property string label: ""
    property string value: ""
    width: parent.width
    implicitHeight: valueText.implicitHeight

    Text {
      textFormat: Text.PlainText
      anchors.left: parent.left
      text: row.label
      color: Commons.Color.popups.text
      opacity: 0.7
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    Text {
      id: valueText
      textFormat: Text.PlainText
      anchors.right: parent.right
      text: row.value
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.spacing.rowGap

      Text {
        textFormat: Text.PlainText
        text: root.statusText || strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        visible: root.errorText !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.errorText
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Reading { label: strings.t("level"); value: root.ready ? Commons.I18n.formatNumber(Math.round(root.service.level)) + "%" : "–" }
      Reading { label: strings.t("power"); value: root.ready ? Commons.I18n.formatNumber(root.service.watts, 1) + " W" : "–" }
      Reading { label: strings.t("health"); value: root.ready ? Commons.I18n.formatNumber(root.service.health, 1) + "%" : "–" }
      Reading { label: strings.t("cycles"); value: root.ready ? Commons.I18n.formatNumber(root.service.cycles) : "–" }

      Toggle {
        width: parent.width
        label: strings.t("hold")
        description: root.ready && root.service.paused ? strings.t("holdPaused") : strings.t("holdDescription")
        checked: root.service !== null && root.service.hold
        onClicked: if (root.service) root.service.setHold(!root.service.hold)
      }

      Text {
        textFormat: Text.PlainText
        visible: root.historyText !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.historyText
        color: root.service !== null && root.service.recordFailed ? Commons.Color.urgent : Commons.Color.popups.text
        opacity: root.service !== null && root.service.recordFailed ? 1 : 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
  }
}
