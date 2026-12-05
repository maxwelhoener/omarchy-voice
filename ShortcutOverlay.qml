import QtQuick
import Quickshell
import Quickshell.Io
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
//
// The same overlay asks for confirmation when the agent wants to do something
// consequential (state "confirm" in the daemon's state.json): Enter allows,
// Escape declines, Space ticks "Always". It takes the keyboard while it is open.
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
    cards.append({ keys: String(p.keys || ""), text: String(p.text || ""), kind: p.kind === "command" ? "command" : "shortcut",
                   duration: duration, serial: Date.now() })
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
          required property string kind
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
                // Tastatur für Shortcuts, Terminal für Befehle im Auto-Modus.
                text: card.kind === "command" ? "󰆍" : "󰌌"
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

  // ------------------------------------------------------------ confirmation
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var confirm: null
  property bool always: false
  property real confirmStarted: 0
  property real now: Date.now()
  readonly property bool confirming: confirm !== null
  // Keys and clicks count only after the card has been visible for a moment, so a
  // keystroke meant for another window cannot answer a card that just appeared.
  readonly property int armDelay: 600
  readonly property bool armed: confirming && now - confirmStarted >= armDelay
  // The same card warns before auto mode is switched on.
  readonly property bool isAuto: confirming && confirm.action === "auto"
  readonly property int secondsLeft: confirming
    ? Math.max(0, Math.ceil(Number(confirm.timeout || 30) - (now - confirmStarted) / 1000)) : 0

  function readState(text) {
    var parsed = null
    try { parsed = JSON.parse(text) } catch (e) { confirmRetry.restart(); return }
    // A request of the session (state "confirm") or the auto mode warning.
    var next = parsed && parsed.confirm ? parsed.confirm : null
    if (next && (!root.confirm || root.confirm.id !== next.id)) {
      root.always = false
      root.confirmStarted = Date.now()
      root.now = root.confirmStarted
    }
    root.confirm = next
  }

  // The answer names the request it belongs to; the daemon ignores it for any other.
  function answer(allowed) {
    if (!root.armed) return
    var id = String(root.confirm.id)
    answerProc.command = allowed
      ? (root.always && root.confirm.always ? ["omarchy-voice", "allow", id, "always"] : ["omarchy-voice", "allow", id])
      : ["omarchy-voice", "deny", id]
    answerProc.running = true
    root.confirm = null
  }

  function actionText(action) {
    switch (action) {
      case "run": return strings.t("confirm.run", "wants to run a command")
      case "run-unsandboxed": return strings.t("confirm.runUnsandboxed", "wants to run a command outside the sandbox")
      case "write": return strings.t("confirm.write", "wants to write a file")
      case "edit": return strings.t("confirm.edit", "wants to change a file")
      case "fetch": return strings.t("confirm.fetch", "wants to open a web page")
      case "search": return strings.t("confirm.search", "wants to search the web")
      case "auto": return strings.t("autoWarn.title", "Switch on auto mode?")
      default: return strings.t("confirm.tool", "wants to use a tool")
    }
  }

  Process { id: answerProc }

  // A half-written state.json (truncate, then write) is read again shortly.
  Timer {
    id: confirmRetry
    interval: 150
    onTriggered: confirmState.reload()
  }

  FileView {
    id: confirmState
    path: Quickshell.env("HOME") + "/.local/state/omarchy-voice/state.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readState(text())
    onLoadFailed: root.confirm = null
  }

  Timer {
    running: root.confirming
    repeat: true
    interval: 100
    onTriggered: root.now = Date.now()
  }

  OverlayWindow {
    id: confirmPanel
    shown: root.confirming
    WlrLayershell.namespace: "omarchy-voice-confirm"
    onShownChanged: if (shown) Qt.callLater(function() { keyCatcher.forceActiveFocus() })

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    BorderSurface {
      id: confirmCard
      readonly property int inner: Math.min(Style.space(560), confirmPanel.width - Style.gapsOut * 6)
      width: confirmCard.borderLeft + root.pad + inner + root.pad + confirmCard.borderRight
      height: confirmCard.borderTop + root.pad + confirmBody.implicitHeight + root.pad + confirmCard.borderBottom
      anchors.centerIn: parent
      color: Util.alpha(Commons.Color.background, 0.98)
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.accent, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          // Only a fresh press answers: a key held down from before (auto-repeat)
          // cannot approve or decline, nor tick "always".
          var answering = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
            || event.key === Qt.Key_Escape || event.key === Qt.Key_Space || event.key === Qt.Key_Tab
          if (answering && event.isAutoRepeat) { event.accepted = true; return }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.answer(true)
          else if (event.key === Qt.Key_Escape) root.answer(false)
          else if (event.key === Qt.Key_Down) detailView.scrollBy(Style.font.body * 2)
          else if (event.key === Qt.Key_Up) detailView.scrollBy(-Style.font.body * 2)
          else if (event.key === Qt.Key_PageDown) detailView.scrollBy(detailView.height * 0.9)
          else if (event.key === Qt.Key_PageUp) detailView.scrollBy(-detailView.height * 0.9)
          else if ((event.key === Qt.Key_Space || event.key === Qt.Key_Tab) && root.confirm && root.confirm.always) root.always = !root.always
          else return
          event.accepted = true
        }
      }

      Column {
        id: confirmBody
        x: confirmCard.borderLeft + root.pad
        y: confirmCard.borderTop + root.pad
        width: confirmCard.inner
        spacing: Style.space(14)

        Row {
          spacing: Style.space(12)
          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            text: "󰀦"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.displayLarge
          }
          Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            Text {
              textFormat: Text.PlainText
              text: "Omarchy Voice"
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              text: root.confirming ? root.actionText(root.confirm.action) : ""
              color: Commons.Color.popups.text
              opacity: 0.8
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }
          }
        }

        // What exactly would run, complete: the command, file or address, and for
        // file changes the new content. Long text scrolls (wheel, arrows, Page keys).
        Rectangle {
          width: parent.width
          height: detailView.height + Style.space(20)
          radius: Math.max(0, Style.cornerRadius / 2)
          color: Util.alpha(Commons.Color.popups.text, 0.07)
          Flickable {
            id: detailView
            x: Style.space(12)
            y: Style.space(10)
            width: parent.width - Style.space(24)
            height: Math.min(detailText.implicitHeight, confirmPanel.height * 0.5)
            contentWidth: width
            contentHeight: detailText.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            function scrollBy(dy) {
              contentY = Math.max(0, Math.min(contentHeight - height, contentY + dy))
            }
            Text {
              id: detailText
              width: detailView.width
              textFormat: Text.PlainText
              text: !root.confirming ? ""
                : root.isAuto ? strings.t("autoWarn.body", "")
                : String(root.confirm.detail || "") + (root.confirm.body ? "\n\n" + String(root.confirm.body) : "")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              wrapMode: Text.WrapAnywhere
            }
          }
          // Scroll position, shown only when there is more than fits.
          Rectangle {
            visible: detailView.contentHeight > detailView.height
            x: parent.width - Style.space(6)
            y: Style.space(10) + detailView.visibleArea.yPosition * detailView.height
            width: Style.space(3)
            height: Math.max(Style.space(16), detailView.visibleArea.heightRatio * detailView.height)
            radius: width / 2
            color: Util.alpha(Commons.Color.popups.text, 0.4)
          }
        }

        Row {
          visible: root.confirming && String(root.confirm.always || "") !== ""
          spacing: Style.space(10)

          BorderSurface {
            id: checkbox
            width: Style.space(18)
            height: Style.space(18)
            anchors.verticalCenter: parent.verticalCenter
            radius: Math.max(2, Style.cornerRadius / 2)
            color: root.always ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent) : "transparent"
            borderSpec: root.always
              ? Border.controlSpec("selected", Commons.Color.popups.text, Commons.Color.accent)
              : Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
            Text {
              anchors.centerIn: parent
              visible: root.always
              text: "✓"
              color: Style.selectedStateColor(Commons.Color.popups.text, Commons.Color.accent)
              font.family: Style.font.family
              font.pixelSize: Math.round(checkbox.height * 0.85)
              font.bold: true
            }
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: confirmCard.inner - checkbox.width - parent.spacing
            textFormat: Text.PlainText
            text: root.isAuto ? strings.t("autoWarn.dontShow", "Don't show this again")
              : strings.t("confirm.always", "Always allow: %1").arg(root.confirming ? String(root.confirm.always || "") : "")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideMiddle
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(10)
          layoutDirection: Qt.RightToLeft

          Repeater {
            model: [
              { label: (root.isAuto ? strings.t("autoWarn.enable", "Switch on") : strings.t("confirm.allow", "Allow")) + "  ⏎", allow: true },
              { label: (root.isAuto ? strings.t("autoWarn.cancel", "Cancel") : strings.t("confirm.deny", "Decline")) + "  Esc", allow: false }
            ]
            BorderSurface {
              required property var modelData
              opacity: root.armed ? 1 : 0.45
              width: Math.max(Style.space(120), buttonLabel.implicitWidth + Style.space(28))
              height: Style.space(36)
              radius: Math.max(0, Style.cornerRadius / 2)
              color: modelData.allow ? Util.alpha(Commons.Color.accent, 0.18) : "transparent"
              borderSpec: Border.flat(modelData.allow ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.38), Style.normalBorderWidth)
              Text {
                id: buttonLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: modelData.allow ? Commons.Color.accent : Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.answer(modelData.allow)
              }
            }
          }

          Item { width: 1; height: 1 }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: (root.isAuto
                ? strings.t("autoWarn.spaceHint", "Space: don't show again") + "  ·  " + strings.t("autoWarn.timeout", "cancels in %1 s")
                : (root.confirming && root.confirm.always ? strings.t("confirm.spaceHint", "Space: always") + "  ·  " : "")
                  + strings.t("confirm.timeout", "declines in %1 s")).arg(root.secondsLeft)
            color: Commons.Color.popups.text
            opacity: 0.6
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }

      // Clicking the "Always" row ticks it.
      MouseArea {
        visible: root.confirming && String(root.confirm.always || "") !== ""
        x: confirmBody.x
        y: confirmBody.y + confirmBody.children[2].y
        width: confirmBody.width
        height: confirmBody.children[2].height
        cursorShape: Qt.PointingHandCursor
        onClicked: root.always = !root.always
      }
    }
  }
}
