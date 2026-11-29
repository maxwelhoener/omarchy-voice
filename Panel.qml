import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Omarchy Voice: Leisten-Icon mit Popup für die unsichtbare Agenten-Session, die der
// Daemon `omarchy-voice` (systemd --user) hält; das Backend (derzeit Claude Code) ist
// dort austauschbar. Der Daemon schreibt seinen Zustand nach
// ~/.local/state/omarchy-voice/state.json; dieses Panel liest nur.
Panel {
  id: root
  moduleName: "io.github.maxwelhoener.omarchy-voice"
  ipcTarget: "io.github.maxwelhoener.omarchy-voice"
  manageIpc: false

  // Strings follow the Omarchy language (Setup > Language); catalogs in i18n/.
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var info: ({})
  readonly property string voiceState: String(info.state || "off")
  readonly property string prompt: String(info.prompt || "")
  readonly property string reply: String(info.reply || "")
  readonly property string errorText: String(info.error || "")
  readonly property string sessionId: String(info.session_id || "")
  readonly property string model: String(info.model || "")
  readonly property string backend: String(info.backend || "")
  readonly property bool muted: info.muted === true
  readonly property bool dialog: info.dialog === true
  readonly property bool listening: voiceState === "listening"
  readonly property bool active: ["listening", "transcribing", "thinking", "speaking"].indexOf(voiceState) >= 0

  function icon() {
    switch (voiceState) {
      case "listening": return "󰑊"
      case "transcribing": return "󰔟"
      case "thinking": return "󰔟"
      case "speaking": return "󰕾"
      case "terminal": return ""
      case "off": return "󰍭"
      case "starting": return "󰍭"
      default: return "󰭹"
    }
  }

  function stateLabel() {
    switch (voiceState) {
      case "listening": return strings.t("state.listening", "listening")
      case "transcribing": return strings.t("state.transcribing", "understanding")
      case "thinking": return strings.t("state.thinking", "thinking")
      case "speaking": return strings.t("state.speaking", "speaking")
      case "terminal": return strings.t("state.terminal", "in terminal")
      case "off": return strings.t("state.off", "off")
      case "starting": return strings.t("state.starting", "starting")
      default: return strings.t("state.ready", "ready")
    }
  }

  function parseState(text) {
    try {
      var parsed = JSON.parse(text)
      if (parsed && typeof parsed === "object") root.info = parsed
    } catch (e) {
      // Halb geschriebene Datei: alten Zustand behalten.
    }
  }

  function run(cmd) {
    if (cmdProc.running) cmdProc.running = false
    cmdProc.command = ["omarchy-voice", cmd]
    cmdProc.running = true
  }

  ShellIpc {
    target: "io.github.maxwelhoener.omarchy-voice"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function talk() { root.run("toggle") }
    function hush() { root.run("hush") }
    function mute() { root.run("mute") }
    function dialog() { root.run("dialog") }
  }

  FileView {
    id: stateFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy-voice/state.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseState(text())
    onLoadFailed: root.info = ({})
  }

  Process {
    id: cmdProc
    running: false
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon()
    // Kein Text in der Leiste: nur das Glyph wechselt mit dem Zustand, der Slot
    // bleibt gleich breit, damit nichts hin und her springt.
    labelText: ""
    tooltipText: "Omarchy Voice: " + root.stateLabel() + " · " + strings.t("tooltip.hint", "hold F10 to talk")
    onPressed: function(b) {
      if (b === Qt.RightButton) root.run("toggle")
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      // Alle Aktionsknöpfe gleich hoch, auch wenn ein Glyph fehlt oder kleiner ausfällt.
      readonly property real buttonHeight: Math.max(actionRow.rowHeight, actionRow2.rowHeight)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // ---------- Hero: Icon · Titel/Zustand ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            text: root.icon()
            color: root.active ? Commons.Color.accent : root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            Behavior on color { ColorAnimation { duration: Style.duration(200) } }
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: "Omarchy Voice"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              text: root.stateLabel().toUpperCase()
                + (root.backend ? "  ·  " + root.backend : "")
                + (root.model ? "  ·  " + root.model.replace("claude-", "") : "")
                + (root.sessionId ? "  ·  " + root.sessionId.substring(0, 8) : "")
              color: root.bar.foreground
              opacity: 0.6
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1
            }
          }
        }

        PanelSeparator {
          width: parent.width
          foreground: root.bar.foreground
        }

        // ---------- Letzte Frage ----------
        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: strings.t("section.you", "YOU")
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.prompt !== "" ? root.prompt : "—"
            color: root.bar.foreground
            opacity: root.prompt !== "" ? 1 : 0.5
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        // ---------- Letzte Antwort ----------
        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: strings.t("section.agent", "AGENT")
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.errorText !== "" ? strings.t("error.prefix", "Error") + ": " + root.errorText
              : (root.voiceState === "thinking" ? "…" : (root.reply !== "" ? root.reply : "—"))
            color: root.errorText !== "" ? Commons.Color.urgent : root.bar.foreground
            opacity: root.reply !== "" || root.errorText !== "" ? 1 : 0.5
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        PanelSeparator {
          width: parent.width
          foreground: root.bar.foreground
        }

        // ---------- Aktionen ----------
        // Beide Knopfreihen mit demselben Abstand wie zwischen den Knöpfen.
        Column {
          width: parent.width
          spacing: Style.space(6)

        Row {
          id: actionRow
          width: parent.width
          spacing: Style.space(6)
          readonly property real rowHeight: {
            var h = 0
            for (var i = 0; i < children.length; i++) h = Math.max(h, children[i].implicitHeight || 0)
            return h
          }

          readonly property int count: 3
          readonly property real cellWidth: (width - spacing * (count - 1)) / count

          Button {
            width: actionRow.cellWidth
            height: keyCatcher.buttonHeight
            iconText: root.listening ? "󰓛" : "󰍬"
            iconSize: Style.font.title
            text: root.listening ? strings.t("button.done", "Done") : strings.t("button.speak", "Speak")
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
            bordered: true
            active: root.listening
            onClicked: root.run("toggle")
          }

          Button {
            width: actionRow.cellWidth
            height: keyCatcher.buttonHeight
            iconText: "󰗋"
            iconSize: Style.font.title
            text: strings.t("button.dialog", "Dialog")
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
            bordered: true
            active: root.dialog
            onClicked: root.run("dialog")
          }

          Button {
            width: actionRow.cellWidth
            height: keyCatcher.buttonHeight
            iconText: "󰝟"
            iconSize: Style.font.title
            text: strings.t("button.mute", "Mute")
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
            bordered: true
            active: root.muted
            onClicked: root.run("mute")
          }

        }

        Row {
          id: actionRow2
          width: parent.width
          spacing: Style.space(6)
          readonly property real rowHeight: {
            var h = 0
            for (var i = 0; i < children.length; i++) h = Math.max(h, children[i].implicitHeight || 0)
            return h
          }
          readonly property real cellWidth: (width - spacing) / 2

          Button {
            width: actionRow2.cellWidth
            height: keyCatcher.buttonHeight
            iconText: "󰆍"
            iconSize: Style.font.title
            text: strings.t("button.terminal", "Terminal")
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
            bordered: true
            active: root.voiceState === "terminal"
            onClicked: { root.run("open"); root.close() }
          }

          Button {
            width: actionRow2.cellWidth
            height: keyCatcher.buttonHeight
            iconText: "󰑓"
            iconSize: Style.font.title
            text: strings.t("button.new", "New")
            fontSize: Style.font.bodySmall
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            horizontalPadding: Style.spacing.controlPaddingX
            verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
            bordered: true
            onClicked: root.run("new")
          }
        }

        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: strings.t("hint", "Hold F10: talk  ·  Super+Shift+F10: dialog mode  ·  Super+F10: stop speaking  ·  Mute: answers only here")
          color: root.bar.foreground
          opacity: 0.45
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
