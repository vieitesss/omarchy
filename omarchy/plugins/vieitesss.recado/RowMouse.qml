import QtQuick

// A row's pointer target. The clicked signal carries a plain object so a test
// can call it with a button, while a real click forwards the MouseArea button.
Item {
  id: root
  property int acceptedButtons: Qt.LeftButton | Qt.RightButton
  property bool hoverEnabled: true
  property int cursorShape: Qt.PointingHandCursor
  signal entered()
  signal exited()
  signal positionChanged(var mouse)
  signal clicked(var mouse)

  MouseArea {
    anchors.fill: parent
    acceptedButtons: root.acceptedButtons
    hoverEnabled: root.hoverEnabled
    cursorShape: root.cursorShape
    onEntered: root.entered()
    onExited: root.exited()
    onPositionChanged: function(mouse) { root.positionChanged(mouse) }
    onClicked: function(mouse) { root.clicked({ button: mouse.button }) }
  }
}
