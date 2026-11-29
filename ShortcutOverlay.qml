import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Shortcut overlay for Omarchy Voice: large cards at the bottom centre showing the
// keyboard shortcut and a description of the action the agent just performed.
// Several cards stack upwards (newest at the bottom) and each fades out on its own
// timer, so a burst of actions stays readable for a while.
//
// IPC: omarchy-shell omarchy-voice-shortcut show '{"keys":"Super + J","text":"Toggle split","duration":6000}'
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property int pad: Style.space(22)
  readonly property int gap: Style.space(22)
  readonly property int cardGap: Style.space(10)
  readonly property int maxTextWidth: Math.min(Style.space(620), panel.width - Style.gapsOut * 4)
  readonly property bool opened: cards.count > 0

  ListModel { id: cards }

  function show(payloadJson) {
    var p = ({})
    try { p = JSON.parse(payloadJson || "{}") } catch (e) { p = ({}) }
    var duration = p.duration === undefined ? 6000 : parseInt(p.duration) || 6000
    cards.append({ keys: String(p.keys || ""), text: String(p.text || ""), duration: duration, serial: Date.now() })
  }

  function close() { cards.clear() }

  function remove(serial) {
    for (var i = 0; i < cards.count; i++) {
      if (cards.get(i).serial === serial) { cards.remove(i); return }
    }
  }

  TextMetrics {
    id: iconMetrics
    font.family: Style.font.family
    font.pixelSize: Math.round(Style.font.displayLarge * 1.5)
    text: "󰌌"
  }

  ShellIpc {
    target: "omarchy-voice-shortcut"
    function show(payloadJson: string): string { root.show(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-voice-shortcut"
    // Display only: empty input region so clicks pass through to the desktop.
    mask: Region {}

    // Cards are placed by hand from the bottom up (index 0 = oldest, last =
    // newest at the bottom). All cards share one height, so a card's slot is
    // just the number of newer cards; y animates, nothing jumps.
    Item {
      id: stack
      anchors.fill: parent
      readonly property int stackBottom: height - Style.space(90)

      Repeater {
        model: cards

        delegate: BorderSurface {
          id: card
          required property string keys
          required property string text
          required property int duration
          required property double serial

          readonly property int iconWidth: Math.ceil(iconMetrics.tightBoundingRect.width)
          readonly property int textWidth: Math.min(Math.ceil(Math.max(keysMetrics.advanceWidth, textMetrics.advanceWidth)), root.maxTextWidth)
          readonly property int contentWidth: iconWidth + root.gap + textWidth
          readonly property int contentHeight: Math.ceil(keysMetrics.height + Style.space(6) + textMetrics.height)

          required property int index

          anchors.horizontalCenter: parent.horizontalCenter
          y: stack.stackBottom - (cards.count - 1 - index) * (height + root.cardGap) - height
          Behavior on y { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
          opacity: 0
          Component.onCompleted: appear.start()
          width: card.borderLeft + root.pad + contentWidth + root.pad + card.borderRight
          height: card.borderTop + root.pad + contentHeight + root.pad + card.borderBottom
          color: Util.alpha(Commons.Color.background, 0.96)
          borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(1, Style.space(2)))
          radius: Style.cornerRadius

          TextMetrics {
            id: keysMetrics
            font.family: Style.font.family
            font.bold: true
            font.pixelSize: Style.font.displayLarge
            text: card.keys
          }

          TextMetrics {
            id: textMetrics
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            text: card.text
          }

          // Hold, then fade; the model entry goes once the fade is over.
          Timer {
            running: true
            interval: card.duration
            onTriggered: fade.start()
          }

          NumberAnimation {
            id: appear
            target: card
            property: "opacity"
            to: 1
            duration: Style.duration(180)
            easing.type: Easing.OutCubic
          }

          NumberAnimation {
            id: fade
            target: card
            property: "opacity"
            to: 0
            duration: Style.duration(600)
            easing.type: Easing.InCubic
            onFinished: root.remove(card.serial)
          }

          Row {
            anchors.fill: parent
            anchors.topMargin: card.borderTop + root.pad
            anchors.rightMargin: card.borderRight + root.pad
            anchors.bottomMargin: card.borderBottom + root.pad
            anchors.leftMargin: card.borderLeft + root.pad
            spacing: root.gap

            Item {
              width: card.iconWidth
              height: parent.height
              Text {
                textFormat: Text.PlainText
                x: Math.round(-iconMetrics.tightBoundingRect.x)
                anchors.verticalCenter: parent.verticalCenter
                text: "󰌌"
                font: iconMetrics.font
                color: Commons.Color.accent
              }
            }

            Column {
              width: card.textWidth
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: card.keys
                font: keysMetrics.font
                color: Commons.Color.popups.text
                elide: Text.ElideRight
                maximumLineCount: 1
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: card.text
                font: textMetrics.font
                color: Commons.Color.popups.text
                opacity: 0.8
                elide: Text.ElideRight
                maximumLineCount: 1
              }
            }
          }
        }
      }
    }
  }
}
