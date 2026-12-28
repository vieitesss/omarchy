import QtQuick
import qs.Commons
import qs.Commons as Commons

// Stands in for Omarchy's KeyboardPanel, which needs a Wayland compositor. Shows
// the panel's content on a card, without a window, focus or animations.
Rectangle {
  id: root
  property Item anchorItem
  property var bar
  property var owner
  property bool open: false
  property Item focusTarget: null
  property int contentWidth: 0
  property int contentHeight: 0
  property alias content: loader.sourceComponent
  readonly property Item loadedContent: loader.item
  readonly property real loadedContentHeight: loader.item ? loader.item.implicitHeight : 0
  property bool built: false
  onOpenChanged: if (open) built = true

  function fittedContentWidth(width) { return width }
  function fittedContentHeight(height) { return height + 2 * Style.spacing.popupPadding }

  objectName: "panel"
  visible: open
  width: contentWidth
  height: contentHeight
  color: Commons.Color.popups.background
  radius: Style.cornerRadius
  border.width: Math.max(1, Style.space(1))
  border.color: Commons.Color.popups.border

  Loader {
    id: loader
    anchors.fill: parent
    anchors.margins: Style.spacing.popupPadding
    active: root.built
  }
}
