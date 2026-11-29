import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Shortcut-Overlay von Omarchy Voice: eine große Karte unten in der Mitte mit
// dem Tastenkürzel und der Beschreibung der Aktion, die der Sprachagent gerade
// ausgeführt hat. Aufruf: omarchy-shell omarchy-voice-shortcut show '{"keys":"Super + J","text":"Fenster-Split umschalten","duration":4500}'
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string keys: ""
  property string text: ""
  property int duration: 4500

  readonly property int pad: Style.space(22)
  readonly property int gap: Style.space(22)
  readonly property int maxTextWidth: Math.min(Style.space(620), panel.width - Style.gapsOut * 4)
  readonly property int iconWidth: Math.ceil(iconMetrics.tightBoundingRect.width)
  readonly property int textWidth: Math.min(Math.ceil(Math.max(keysMetrics.advanceWidth, textMetrics.advanceWidth)), root.maxTextWidth)
  readonly property int contentWidth: root.iconWidth + root.gap + root.textWidth
  readonly property int contentHeight: Math.ceil(keysMetrics.height + Style.space(6) + textMetrics.height)

  function show(payloadJson) {
    var p = ({})
    try { p = JSON.parse(payloadJson || "{}") } catch (e) { p = ({}) }
    root.keys = String(p.keys || "")
    root.text = String(p.text || "")
    root.duration = p.duration === undefined ? 4500 : parseInt(p.duration) || 4500
    root.opened = true
    if (root.duration > 0) hideTimer.restart()
    else hideTimer.stop()
  }

  function close() { root.opened = false }

  Timer {
    id: hideTimer
    interval: root.duration
    onTriggered: root.opened = false
  }

  TextMetrics {
    id: keysMetrics
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Style.font.displayLarge
    text: root.keys
  }

  TextMetrics {
    id: textMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.title
    text: root.text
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
    // Nur Anzeige: leere Eingaberegion, damit Klicks zum Desktop durchgehen.
    mask: Region {}

    BorderSurface {
      id: card
      width: card.borderLeft + root.pad + root.contentWidth + root.pad + card.borderRight
      height: card.borderTop + root.pad + root.contentHeight + root.pad + card.borderBottom
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(90)
      color: Util.alpha(Commons.Color.background, 0.96)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      opacity: root.opened ? 1 : 0

      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

      Row {
        anchors.fill: parent
        anchors.topMargin: card.borderTop + root.pad
        anchors.rightMargin: card.borderRight + root.pad
        anchors.bottomMargin: card.borderBottom + root.pad
        anchors.leftMargin: card.borderLeft + root.pad
        spacing: root.gap

        Item {
          width: root.iconWidth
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
          width: root.textWidth
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.keys
            font: keysMetrics.font
            color: Commons.Color.popups.text
            elide: Text.ElideRight
            maximumLineCount: 1
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.text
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
