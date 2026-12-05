import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

BarWidget {
  id: root

  property var service: null
  property bool popupOpen: false

  function attachService() {
    var api = bar && bar.shell
    var next = api && typeof api.serviceFor === "function" ? api.serviceFor("io.github.labrat-0.omafade") : null
    if (next !== service) service = next
  }

  function configuredInt(key, fallback, min, max) {
    var n = Math.round(Number(setting(key, fallback)))
    if (!isFinite(n)) n = fallback
    return Math.max(min, Math.min(max, n))
  }

  function stepPercent() { return configuredInt("step", 5, 1, 25) }
  function floorPercent() { return configuredInt("minimum", 15, 5, 80) }

  readonly property color ink: bar ? bar.foreground : "white"
  readonly property color barInk: bar ? bar.barForeground : "white"
  readonly property string face: bar ? bar.fontFamily : ""
  readonly property bool ready: service && service.hasWindow
  readonly property bool video: ready && service.targetIsVideo
  readonly property string tooltipText: {
    if (!service) return "OmaFade is starting"
    if (!service.hasWindow) return "No focused window"
    var name = service.classText || service.windowTitle || "Window"
    if (service.targetIsVideo) return name + " · Video, always kept solid"
    var detail = service.opaque
      ? "Forced opaque (" + service.level + "% underneath)"
      : service.level + "% opacity"
    var hint = "Click for the slider · scroll to step · right-click resets"
    return service.lastError ? name + " · " + detail + "\n" + service.lastError : name + " · " + detail + "\n" + hint
  }

  function handleChipClick(mouse) {
    if (!service) return
    if (mouse.button === Qt.RightButton) service.resetWindow()
    else if (mouse.button === Qt.MiddleButton) service.toggleOpaque()
    else toggle()
  }

  function close() { popupOpen = false }
  function open() {
    if (service) service.pin()
    popupOpen = true
  }
  function toggle() { popupOpen ? close() : open() }

  onPopupOpenChanged: if (!popupOpen && service) service.unpin()
  onBarChanged: attachService()
  Component.onCompleted: attachService()

  implicitWidth: vertical ? barSize : chip.implicitWidth + Style.space(10)
  implicitHeight: vertical ? Math.max(barSize, chip.implicitHeight + Style.space(8)) : barSize

  Row {
    id: chip
    anchors.centerIn: parent
    spacing: Style.space(6)

    OpacityMark {
      id: mark
      anchors.verticalCenter: parent.verticalCenter
      iconSize: Math.max(12, Math.round(root.barSize * 0.46))
      color: root.service && root.service.opaque && root.bar ? root.bar.urgent : root.barInk
      opacity: root.ready ? 1 : 0.45

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: function(mouse) { root.handleChipClick(mouse) }
        onWheel: function(wheel) {
          if (!root.service || wheel.angleDelta.y === 0) return
          root.service.nudgeBy(wheel.angleDelta.y > 0 ? 1 : -1, root.stepPercent(), root.floorPercent())
          wheel.accepted = true
        }
        onEntered: if (root.bar) root.bar.showTooltip(mark, root.tooltipText)
        onExited: if (root.bar) root.bar.hideTooltip(mark)
      }
    }
  }

  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: root.attachService()
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    Aurora { anchors.fill: parent; z: -1; running: root.popupOpen }
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Row {
        width: parent.width
        spacing: Style.space(10)

        OpacityMark {
          iconSize: Style.space(28)
          color: root.ink
          anchors.verticalCenter: parent.verticalCenter
        }

        Column {
          width: parent.width - Style.space(38)
          spacing: Style.space(2)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            width: parent.width
            text: "OmaFade"
            textFormat: Text.PlainText
            color: root.ink
            font.family: root.face
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Text {
            width: parent.width
            text: root.ready
              ? ((root.service.classText || "Window") + (root.service.windowTitle ? " · " + root.service.windowTitle : ""))
              : "Focus a window to change its opacity"
            textFormat: Text.PlainText
            color: Qt.darker(root.ink, 1.35)
            font.family: root.face
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(6)
        visible: root.ready

        Item {
          width: parent.width
          implicitHeight: Math.max(header.implicitHeight, valueLabel.implicitHeight)

          PanelSectionHeader {
            id: header
            text: "OPACITY"
            foreground: root.ink
            fontFamily: root.face
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            id: valueLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.video ? "video, locked solid" : root.service && root.service.opaque
              ? "opaque"
              : (opacitySlider.dragging ? Math.round(opacitySlider.liveValue) : (root.service ? root.service.level : 100)) + "%"
            textFormat: Text.PlainText
            color: Qt.darker(root.ink, 1.3)
            font.family: root.face
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        OpacitySlider {
          id: opacitySlider
          width: parent.width
          height: Style.space(36)
          color: root.ink
          minimum: root.floorPercent()
          maximum: 100
          step: 1
          value: root.service ? root.service.level : 100
          opacity: root.video || (root.service && root.service.opaque) ? 0.45 : 1
          enabled: !root.video
          onMoved: function(v) { if (root.service) root.service.setLevel(v, root.floorPercent()) }
          onReleased: function(v) { if (root.service) root.service.setLevel(v, root.floorPercent()) }
          onRightClicked: if (root.service) root.service.resetWindow()
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [100, 90, 80, 70, 50]

            Button {
              required property int modelData
              required property int index
              width: (parent.width - Style.space(6) * 4) / 5
              text: String(modelData)
              bordered: true
              enabled: !root.video && modelData >= root.floorPercent()
              selected: root.service && !root.service.opaque && root.service.level === modelData
              foreground: root.ink
              fontFamily: root.face
              fontSize: Style.font.body
              horizontalPadding: Style.space(4)
              onClicked: if (root.service) root.service.setLevel(modelData, root.floorPercent())
            }
          }
        }

        Toggle {
          width: parent.width
          label: "Force opaque"
          description: "Same result as Super+Backspace. The level underneath is kept."
          checked: root.video || (root.service ? root.service.opaque : false)
          enabled: !root.video
          foreground: root.ink
          fontFamily: root.face
          titleSize: Style.font.body
          descriptionSize: Style.font.caption
          onClicked: if (root.service) root.service.toggleOpaque()
        }

        Toggle {
          width: parent.width
          label: "Borderless everywhere"
          description: "Every window on every workspace, new ones too."
          checked: root.service ? root.service.globalBorderless : false
          foreground: root.ink
          fontFamily: root.face
          titleSize: Style.font.body
          descriptionSize: Style.font.caption
          onClicked: if (root.service) root.service.toggleGlobalBorderless()
        }

        Toggle {
          width: parent.width
          label: "Borderless, this window"
          description: "Hide just this window's border. Reset brings it back."
          checked: root.service ? root.service.borderless : false
          foreground: root.ink
          fontFamily: root.face
          titleSize: Style.font.body
          descriptionSize: Style.font.caption
          onClicked: if (root.service) root.service.toggleBorderless()
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Button {
            width: (parent.width - Style.space(8) * 2) / 3
            text: "All windows"
            bordered: true
            foreground: root.ink
            fontFamily: root.face
            fontSize: Style.font.bodySmall
            onClicked: if (root.service) root.service.applyAll(root.service.level, root.floorPercent())
          }

          Button {
            width: (parent.width - Style.space(8) * 2) / 3
            text: "Reset"
            bordered: true
            foreground: root.ink
            fontFamily: root.face
            fontSize: Style.font.bodySmall
            onClicked: if (root.service) root.service.resetWindow()
          }

          Button {
            width: (parent.width - Style.space(8) * 2) / 3
            text: "Reset all"
            bordered: true
            foreground: root.ink
            fontFamily: root.face
            fontSize: Style.font.bodySmall
            onClicked: if (root.service) root.service.resetAll()
          }
        }
      }

      Text {
        visible: root.service && root.service.lastError !== ""
        width: parent.width
        text: root.service ? root.service.lastError : ""
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: root.bar ? root.bar.urgent : root.ink
        font.family: root.face
        font.pixelSize: Style.font.caption
      }
    }
  }
}
