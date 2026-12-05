import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Omarchy Voice: bar icon with a popup for the invisible agent session that the
// daemon `omarchy-voice` (systemd --user) keeps; the backend (Claude Code today)
// is swappable there. The daemon writes its state to
// ~/.local/state/omarchy-voice/state.json; this panel only reads it.
//
// The layout follows the first-party Agents panel: a hero with two small
// actions on its trailing edge, uppercase section headers, a row of three
// tiles, and a dim footer line.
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
  readonly property bool autoMode: info.auto === true
  readonly property bool listening: voiceState === "listening"
  readonly property bool active: ["listening", "transcribing", "thinking", "speaking", "confirm"].indexOf(voiceState) >= 0
  // After `omarchy plugin add` alone, the daemon is not installed yet: the popup
  // then offers the setup instead of the session.
  property bool setupNeeded: false
  readonly property string installScript: decodeURIComponent(Qt.resolvedUrl("install.sh").toString().replace(/^file:\/\//, ""))

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Keyboard: Left/Right walk the hero actions and the tiles in reading order,
  // Enter activates, Escape closes. Hovering moves the same cursor.
  readonly property var keyOrder: setupNeeded ? ["setup"] : ["terminal", "new", "speak", "mute", "auto"]
  property bool cursorActive: false
  property int keyIndex: 2
  function hasKey(name) { return cursorActive && keyOrder[keyIndex] === name }
  function pointAt(name) { cursorActive = true; keyIndex = Math.max(0, keyOrder.indexOf(name)) }
  function activateKey() {
    var name = keyOrder[keyIndex]
    if (name === "setup") runSetup()
    else if (name === "terminal") { run("open"); close() }
    else if (name === "new") run("new")
    else if (name === "speak") run("toggle")
    else if (name === "mute") run("mute")
    else if (name === "auto") run("auto")
  }

  function icon() {
    if (setupNeeded) return "󰍭"
    switch (voiceState) {
      case "listening": return "󰑊"
      case "transcribing": return "󰔟"
      case "thinking": return "󰔟"
      case "speaking": return "󰕾"
      case "confirm": return "󰀦"
      case "terminal": return "󰆍"
      case "off": return "󰍭"
      case "starting": return "󰍭"
      default: return "󰭹"
    }
  }

  function stateLabel() {
    if (setupNeeded) return strings.t("state.setup", "not set up")
    switch (voiceState) {
      case "listening": return strings.t("state.listening", "listening")
      case "transcribing": return strings.t("state.transcribing", "understanding")
      case "thinking": return strings.t("state.thinking", "thinking")
      case "speaking": return strings.t("state.speaking", "speaking")
      case "confirm": return strings.t("state.confirm", "waiting for you")
      case "terminal": return strings.t("state.terminal", "in terminal")
      case "off": return strings.t("state.off", "off")
      case "starting": return strings.t("state.starting", "starting")
      default: return strings.t("state.ready", "ready")
    }
  }

  function heroMeta() {
    var parts = [stateLabel()]
    if (backend) parts.push(backend)
    if (model) parts.push(model.replace("claude-", "").replace("-", " ").replace(/-/g, "."))
    return parts.join("  ·  ").toUpperCase()
  }

  function parseState(text) {
    try {
      var parsed = JSON.parse(text)
      if (parsed && typeof parsed === "object") root.info = parsed
    } catch (e) {
      // Half-written file (the daemon truncates, then writes): keep the previous
      // state and read again shortly, in case no further change event follows.
      stateRetry.restart()
    }
  }

  function run(cmd) {
    if (cmdProc.running) cmdProc.running = false
    cmdProc.command = ["omarchy-voice", cmd]
    cmdProc.running = true
  }

  // Opens the setup in a visible terminal: it asks before each install and
  // takes the sudo password there, never in the background.
  function runSetup() {
    if (setupProc.running) return
    setupProc.command = ["sh", "-c",
      'if command -v omarchy-launch-floating-terminal-with-presentation >/dev/null; then '
      + 'exec omarchy-launch-floating-terminal-with-presentation "bash \\"$1\\""; '
      + 'else exec xdg-terminal-exec bash "$1"; fi', "sh", installScript]
    setupProc.running = true
    close()
  }

  function checkSetup() {
    if (!setupCheck.running) setupCheck.running = true
  }

  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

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
    function auto() { root.run("auto") }
  }

  FileView {
    id: stateFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy-voice/state.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.parseState(text()); root.checkSetup() }
    onLoadFailed: root.info = ({})
  }

  Timer {
    id: stateRetry
    interval: 150
    onTriggered: stateFile.reload()
  }

  // Safety net while a turn is running: a missed change event must not leave the
  // icon stuck on "speaking" or "thinking".
  Timer {
    running: root.active
    repeat: true
    interval: 2000
    onTriggered: stateFile.reload()
  }

  Process {
    id: cmdProc
    running: false
  }

  Process {
    id: setupProc
    running: false
  }

  // Set up means: the daemon command exists and its service is enabled.
  Process {
    id: setupCheck
    running: false
    command: ["sh", "-c", "command -v omarchy-voice >/dev/null && systemctl --user -q is-enabled omarchy-voice.service"]
    onExited: function(exitCode) { root.setupNeeded = exitCode !== 0 }
  }

  Component.onCompleted: checkSetup()

  onOpenedChanged: if (opened) { cursorActive = false; keyIndex = setupNeeded ? 0 : 2; checkSetup() }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // While Voice works, the hourglass turns over like an egg timer: half a turn,
  // a short pause, the next half turn. Fixed durations, so the loop never spins
  // at zero length when animations are switched off.
  property real hourglassAngle: 0
  readonly property bool working: voiceState === "thinking" || voiceState === "transcribing"

  SequentialAnimation {
    running: root.working
    loops: Animation.Infinite
    onRunningChanged: if (!running) root.hourglassAngle = 0
    NumberAnimation { target: root; property: "hourglassAngle"; from: 0; to: 180; duration: 450; easing.type: Easing.InOutCubic }
    PauseAnimation { duration: 650 }
    NumberAnimation { target: root; property: "hourglassAngle"; from: 180; to: 360; duration: 450; easing.type: Easing.InOutCubic }
    PauseAnimation { duration: 650 }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon()
    textRotation: root.working ? root.hourglassAngle : 0
    // No text in the bar: only the glyph changes with the state, the slot keeps
    // its width so nothing shifts.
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
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dx !== 0) root.keyIndex = (root.keyIndex + dx + root.keyOrder.length) % root.keyOrder.length
        else if (dy < 0) root.keyIndex = 0
        else if (dy > 0) root.keyIndex = root.setupNeeded ? 0 : 2
      }
      onActivateRequested: if (root.cursorActive) root.activateKey()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        PanelHero {
          width: parent.width
          title: "Omarchy Voice"
          meta: root.heroMeta()
          foreground: root.foreground
          fontFamily: root.fontFamily

          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: root.icon()
              rotation: root.working ? root.hourglassAngle : 0
              color: root.active ? Commons.Color.accent : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display

              Behavior on color { ColorAnimation { duration: Style.duration(200) } }
            }
          }

          trailingControl: Component {
            Row {
              spacing: Style.space(6)
              visible: !root.setupNeeded

              HeroButton {
                glyph: "󰞷"
                tooltip: strings.t("tooltip.terminal", "Open the session in a terminal")
                hasCursor: root.hasKey("terminal")
                onHovered: root.pointAt("terminal")
                onClicked: { root.run("open"); root.close() }
              }

              HeroButton {
                glyph: "󰑓"
                tooltip: strings.t("tooltip.new", "Start a fresh session")
                hasCursor: root.hasKey("new")
                onHovered: root.pointAt("new")
                onClicked: root.run("new")
              }
            }
          }
        }

        PanelSeparator {
          width: parent.width
          foreground: root.foreground
        }

        // ---------- Setup ----------
        Column {
          width: parent.width
          spacing: Style.space(10)
          visible: root.setupNeeded

          PanelSectionHeader {
            text: strings.t("section.setup", "SETUP")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: strings.t("setup.body", "Omarchy Voice isn't set up yet. The setup opens in a terminal and asks before each step: Voxtype for listening, Piper and a voice for speaking, Claude Code, the F10 bindings and the background service.")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          ActionTile {
            width: parent.width
            glyph: "󰏗"
            title: strings.t("button.setup", "Set up")
            tooltip: strings.t("tooltip.setup", "Open the setup in a terminal")
            hasCursor: root.hasKey("setup")
            onHovered: root.pointAt("setup")
            onClicked: root.runSetup()
          }
        }

        // ---------- Last exchange ----------
        Column {
          width: parent.width
          spacing: Style.space(6)
          visible: !root.setupNeeded

          PanelSectionHeader {
            text: strings.t("section.you", "YOU")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.prompt !== "" ? root.prompt : "—"
            color: root.foreground
            opacity: root.prompt !== "" ? 1 : 0.5
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)
          visible: !root.setupNeeded

          PanelSectionHeader {
            text: strings.t("section.agent", "AGENT")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.errorText !== "" ? strings.t("error.prefix", "Error") + ": " + root.errorText
              : (root.voiceState === "thinking" ? "…" : (root.reply !== "" ? root.reply : "—"))
            color: root.errorText !== "" ? Commons.Color.urgent : root.foreground
            opacity: root.reply !== "" || root.errorText !== "" ? 1 : 0.5
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        PanelSeparator {
          width: parent.width
          foreground: root.foreground
          visible: !root.setupNeeded
        }

        // ---------- Actions ----------
        Column {
          width: parent.width
          spacing: Style.space(10)
          visible: !root.setupNeeded

          PanelSectionHeader {
            text: strings.t("section.actions", "TALK")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: tileRow
            width: parent.width
            spacing: Style.space(10)

            ActionTile {
              width: (tileRow.width - tileRow.spacing * 2) / 3
              glyph: root.listening ? "󰓛" : "󰍬"
              title: root.listening ? strings.t("button.done", "Done") : strings.t("button.speak", "Speak")
              tooltip: strings.t("tooltip.speak", "Record one request (or hold F10)")
              active: root.listening
              hasCursor: root.hasKey("speak")
              onHovered: root.pointAt("speak")
              onClicked: root.run("toggle")
            }

            ActionTile {
              width: (tileRow.width - tileRow.spacing * 2) / 3
              glyph: "󰝟"
              title: strings.t("button.mute", "Mute")
              tooltip: strings.t("tooltip.mute", "Answers only shown here, nothing spoken")
              active: root.muted
              hasCursor: root.hasKey("mute")
              onHovered: root.pointAt("mute")
              onClicked: root.run("mute")
            }

            ActionTile {
              width: (tileRow.width - tileRow.spacing * 2) / 3
              glyph: "󰁨"
              title: strings.t("button.auto", "Auto")
              tooltip: strings.t("tooltip.auto", "Claude Code's classifier decides what runs without asking (riskier)")
              active: root.autoMode
              hasCursor: root.hasKey("auto")
              onHovered: root.pointAt("auto")
              // Switching on shows a warning card; close the popup so it gets the keys.
              onClicked: { var on = root.autoMode; root.run("auto"); if (!on) root.close() }
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          topPadding: Style.space(2)
          visible: !root.setupNeeded
          text: strings.t("hint", "Hold F10: talk  ·  Super+F10: stop speaking")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  // Small accent-tinted square on the hero's trailing edge, as in the Agents panel.
  component HeroButton: Rectangle {
    id: heroButton
    signal clicked()
    signal hovered()
    property string glyph: ""
    property string tooltip: ""
    property bool hasCursor: false
    implicitWidth: Style.space(34)
    implicitHeight: implicitWidth
    radius: Style.cornerRadius
    color: root.alpha(Commons.Color.accent, hasCursor ? 0.3 : 0.12)
    border.width: hasCursor ? Math.max(1, Style.hoverBorderWidth) : 0
    border.color: Commons.Color.accent

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: heroButton.glyph
      color: Commons.Color.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.heading
    }

    MouseArea {
      id: heroMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: heroButton.hovered()
      onClicked: heroButton.clicked()
    }

    PanelToolTip {
      visible: heroMouse.containsMouse && heroButton.tooltip !== ""
      text: heroButton.tooltip
      fontFamily: root.fontFamily
    }
  }

  // Tinted tile with glyph and title, as the Agents panel's starter tiles;
  // `active` keeps the accent tint for a mode that is switched on.
  component ActionTile: Rectangle {
    id: tile
    signal clicked()
    signal hovered()
    property string glyph: ""
    property string title: ""
    property string tooltip: ""
    property bool active: false
    property bool hasCursor: false
    implicitHeight: tileBody.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    color: hasCursor ? root.alpha(Commons.Color.accent, 0.14)
      : (active ? root.alpha(Commons.Color.accent, 0.22) : root.alpha(root.foreground, 0.05))
    border.width: active ? Math.max(1, Style.hoverBorderWidth) : 0
    border.color: root.alpha(Commons.Color.accent, 0.6)

    Behavior on color { ColorAnimation { duration: Style.duration(120) } }

    Row {
      id: tileBody
      anchors.centerIn: parent
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tile.glyph
        color: Commons.Color.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: tile.title
        color: tile.hasCursor || tile.active ? Commons.Color.accent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: tile.hovered()
      onClicked: tile.clicked()
    }

    PanelToolTip {
      visible: tileMouse.containsMouse && tile.tooltip !== ""
      text: tile.tooltip
      fontFamily: root.fontFamily
    }
  }
}
