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
  readonly property string errorText: service !== null && service.readFailed ? strings.t("readFailed") : ""
  readonly property string historyText: service === null ? ""
    : service.recordFailed ? strings.t("recordFailed")
    : service.recordingSince > 0 ? strings.t("recordingSince").arg(new Date(service.recordingSince)
      .toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "d MMM yyyy")) : ""

  // The number shown, which the icon goes by too.
  readonly property int level: ready ? Math.round(service.level) : 0
  // Glyphs for a level below 10%, below 20% and so on, as in Omarchy's own widget.
  readonly property var filled: ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
  readonly property string icon: ready ? filled[Math.min(9, Math.floor(level / 10))] : "󰂑"
  // Drawn small beside the battery, so that it stays the same in every state.
  readonly property string mark: {
    if (!ready) return ""
    if (service.status === "battery") return level <= 10 ? "󱈸" : ""
    return ({ charging: "󱐋", held: "󰌾", idle: "󰚥", full: "󰄬" })[service.status] || ""
  }

  function open() { opened = true }
  function close() { opened = false }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(() => { popoutSwitchClosing = false })
  }
  function switchPanel(direction) { if (bar) bar.switchPanelFrom(root, direction) }

  onOpenedChanged: {
    if (!service) return
    if (opened) service.refresh()
    // Seen, so it is gone the next time. One that comes while closed is kept.
    else service.changeFailed = false
  }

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
    readonly property color ink: active ? activeColor : foreground
    // Drawn below: in a label, a font can squeeze an icon into the width of a digit.
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? -1 : Math.max(Style.bar.iconSlot, Math.ceil(content.width + 2 * scaledHorizontalMargin))
    fixedHeight: vertical ? Math.max(Style.bar.iconSlot, Math.ceil(content.height + 2 * scaledVerticalPadding)) : -1
    tooltipText: root.errorText || (root.ready
      ? strings.t("tooltip").arg(Commons.I18n.formatNumber(root.level)).arg(root.statusText) : strings.t("title"))
    onPressed: root.opened = !root.opened

    Grid {
      id: content
      anchors.centerIn: parent
      scale: button.pressScale
      columns: root.vertical ? 1 : 2
      columnSpacing: Style.space(6)
      horizontalItemAlignment: Grid.AlignHCenter
      verticalItemAlignment: Grid.AlignVCenter

      Row {
        spacing: Style.space(2)
        Glyph { text: root.icon; size: Style.bar.iconSize }
        Glyph { visible: root.mark !== ""; text: root.mark; size: Style.bar.iconSize * 0.7 }
      }
      // As high as the bar, to write the number on the line of its other labels.
      Item {
        visible: root.ready
        width: number.implicitWidth
        height: root.vertical ? number.implicitHeight : button.height
        Text {
          id: number
          anchors.centerIn: parent
          // Centres the digits, not their line box, as WidgetButton does in its own label.
          anchors.verticalCenterOffset: root.vertical ? 0
            : (metrics.descent - metrics.ascent + metrics.tightBoundingRect("0").height) / 2
          textFormat: Text.PlainText
          text: Commons.I18n.formatNumber(root.level) + (root.vertical ? "" : "%")
          color: button.ink
          font.family: button.fontFamily
          font.pixelSize: button.fontSize
          renderType: Text.NativeRendering
        }
        FontMetrics { id: metrics; font: number.font }
      }
    }
  }

  // A glyph as wide as its ink, and as high as the bar's icons.
  component Glyph: Item {
    property alias text: optical.text
    property alias size: optical.paintedSize
    width: optical.paintedWidth
    height: Style.bar.iconCanvas
    OpticalGlyph {
      id: optical
      anchors.centerIn: parent
      width: Style.bar.iconCanvas
      height: Style.bar.iconCanvas
      fontFamily: button.fontFamily
      fontSize: button.fontSize
      color: button.ink
    }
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
