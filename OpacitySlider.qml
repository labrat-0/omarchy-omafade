import QtQuick
import qs.Commons
import qs.Commons as Commons

// Fat track and a full-height grab area. The stock panel slider is a hairline,
// which is hard to hit inside the bar.
Item {
  id: root

  property color color: Commons.Color.foreground
  property real value: 100
  property real minimum: 0
  property real maximum: 100
  property real step: 1
  property bool integer: true
  property bool dragging: false
  property real liveValue: value

  signal moved(real value)
  signal released(real value)
  signal rightClicked()

  implicitWidth: Style.space(168)
  implicitHeight: Style.space(28)

  readonly property real range: Math.max(0.0001, maximum - minimum)
  readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
  readonly property real knobSize: Math.max(14, Math.round(Math.min(width, height) * 0.62))
  readonly property real trackHeight: Math.max(6, Math.round(height * 0.30))
  readonly property bool hot: mouseArea.containsMouse || dragging

  onValueChanged: if (!dragging) liveValue = value

  function snap(raw) {
    var next = raw
    if (integer) next = Math.round(next)
    var stride = Math.max(1, step)
    if (stride > 1) next = Math.round(next / stride) * stride
    return Math.max(minimum, Math.min(maximum, next))
  }

  Item {
    id: trackHost
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: root.knobSize / 2
    anchors.rightMargin: root.knobSize / 2
    height: root.trackHeight

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: root.color
      opacity: 0.55
    }

    Rectangle {
      width: Math.max(height, parent.width * root.progress)
      height: parent.height
      radius: height / 2
      color: root.color
    }
  }

  Rectangle {
    width: root.knobSize
    height: root.knobSize
    radius: width / 2
    color: root.color
    border.color: "#1a1a1a"
    border.width: 2
    anchors.verticalCenter: parent.verticalCenter
    x: {
      var travel = trackHost.width
      var pos = trackHost.x + travel * root.progress - width / 2
      return Math.max(0, Math.min(root.width - width, pos))
    }

    Behavior on x {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    preventStealing: true

    function valueFromX(x) {
      var local = x - trackHost.x
      var clamped = Math.max(0, Math.min(trackHost.width, local))
      var raw = root.minimum + (clamped / Math.max(1, trackHost.width)) * root.range
      return root.snap(raw)
    }

    onPressed: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = true
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onPositionChanged: function(mouse) {
      if (!root.dragging) return
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onReleased: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = false
      root.released(root.liveValue)
    }
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.rightClicked()
    }
    onWheel: function(wheel) {
      if (wheel.angleDelta.y === 0) return
      var next = root.snap(root.liveValue + (wheel.angleDelta.y > 0 ? root.step : -root.step))
      root.liveValue = next
      root.moved(next)
      root.released(next)
      wheel.accepted = true
    }
  }
}
