import QtQuick
import qs.Commons
import qs.Commons as Commons

// Opacity lens: a ring with the left half filled and the right half clear.
// Drawn so it takes the bar color and stays a solid mark at bar size.
Item {
  id: root

  property real iconSize: Style.font.body
  property color color: Commons.Color.foreground

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize

  readonly property real stroke: Math.max(1, Math.round(iconSize / 9))

  Rectangle {
    anchors.fill: parent
    radius: width / 2
    color: "transparent"
    border.color: root.color
    border.width: root.stroke
  }

  Item {
    anchors.fill: parent
    anchors.margins: root.stroke

    Item {
      width: parent.width / 2
      height: parent.height
      clip: true

      Rectangle {
        width: parent.width * 2
        height: parent.height
        radius: width / 2
        color: root.color
      }
    }
  }
}
