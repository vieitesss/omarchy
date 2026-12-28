pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "vieitesss.recado"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The plugin's Service.qml, shared by the widgets on every monitor.
  property var service: null
  // open(), close() and opened are what the shell looks for to open the panel
  // with a key, and the other two to move between panels with Tab.
  property bool opened: false
  property bool popoutSwitchClosing: false

  function open() { opened = true }
  function close() { opened = false }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(() => { popoutSwitchClosing = false })
  }
  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") return bar.switchPanelFrom(root, direction)
    return false
  }

  onOpenedChanged: {
    if (!service) return
    if (opened) {
      if (typeof service.panelOpened === "function") service.panelOpened(root)
    } else if (typeof service.panelClosed === "function") {
      service.panelClosed(root)
    }
  }
  onServiceChanged: {
    if (opened && service && typeof service.panelOpened === "function") service.panelOpened(root)
  }
  Component.onDestruction: {
    if (opened && service && typeof service.panelClosed === "function") service.panelClosed(root)
  }

  readonly property string condition: service ? service.condition : "connecting"
  // md-robot, from the Material Design set.
  readonly property string icon: "󰚩"
  readonly property string countText: condition === "error" ? "?"
    : condition === "ok" && service.waiting > 0 ? Commons.I18n.formatNumber(service.waiting) : ""
  readonly property bool urgent: service !== null && service.asking > 0
  readonly property string tooltip: condition === "connecting" ? strings.t("connecting")
    : condition === "error" ? strings.t("reason." + service.error)
    : strings.t("tooltip")
      .arg(Commons.I18n.formatNumber(service.waiting))
      .arg(Commons.I18n.formatNumber(service.asking))
      .arg(Commons.I18n.formatNumber(service.live))

  // The shell can start the service after the widget, and says nothing when it does.
  Timer {
    interval: 500
    repeat: true
    triggeredOnStart: true
    running: root.service === null && root.bar !== null
    onTriggered: root.service = root.bar.shell ? root.bar.shell.serviceFor("vieitesss.recado") : null
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.urgent
    readonly property color ink: active ? activeColor : foreground
    // Drawn below: in a label, a font can squeeze an icon into the width of a digit.
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? -1 : Math.max(Style.bar.iconSlot, Math.ceil(content.width + 2 * scaledHorizontalMargin))
    fixedHeight: vertical ? Math.max(Style.bar.iconSlot, Math.ceil(content.height + 2 * scaledVerticalPadding)) : -1
    tooltipText: root.tooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.opened = !root.opened
    }

    Grid {
      id: content
      anchors.centerIn: parent
      scale: button.pressScale
      columns: root.vertical ? 1 : 2
      columnSpacing: Style.space(6)
      horizontalItemAlignment: Grid.AlignHCenter
      verticalItemAlignment: Grid.AlignVCenter

      Glyph { text: root.icon; size: Style.bar.iconSize }
      // As high as the bar, to write the number on the line of its other labels.
      Item {
        visible: root.countText !== ""
        width: number.implicitWidth
        height: root.vertical ? number.implicitHeight : button.height
        Text {
          id: number
          anchors.centerIn: parent
          // Centres the digits, not their line box, as WidgetButton does in its own label.
          anchors.verticalCenterOffset: root.vertical ? 0
            : (metrics.descent - metrics.ascent + metrics.tightBoundingRect("0").height) / 2
          textFormat: Text.PlainText
          text: root.countText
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
    focusTarget: panel.loadedContent ? (panel.loadedContent.focusScope || panel.loadedContent) : null
    contentWidth: panel.fittedContentWidth(Style.space(540))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)
    content: PanelContent { widget: root }
  }
}
