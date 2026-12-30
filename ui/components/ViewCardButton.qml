import QtQuick
import qs.Commons

// The eye on a graph node: it opens the node's card. The node under it has its
// own click (focus the branch) and its own drag, so a press that starts on the
// eye must end there: the button takes the click, and the DragHandler takes a
// drag off the node's and the canvas's own handlers and does nothing with it.
Item {
  id: eye
  objectName: "graphNodeView"

  property var theme: null
  signal clicked()

  implicitWidth: Style.space(22)
  implicitHeight: Style.space(20)
  width: implicitWidth
  height: implicitHeight

  ActionButton {
    objectName: "graphNodeViewButton"
    anchors.fill: parent
    theme: eye.theme
    bordered: false
    text: ""
    iconText: ""
    iconSize: Style.font.body
    horizontalPadding: 0
    verticalPadding: 0
    tooltipText: "Open card"
    onClicked: eye.clicked()
  }

  DragHandler {
    objectName: "graphNodeViewDragGuard"
    target: null
    acceptedButtons: Qt.LeftButton
  }
}
