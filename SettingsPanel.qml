import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Central settings hub for the blitz.* plugins. A real FloatingWindow —
// summoned with `omarchy-shell shell summon blitz.settings '{}'` — that stays
// open until closed with Esc or the ✕ button. Never hides on mouse movement.
Item {
  id: root

  property bool closingFromHost: false
  property var shell: null

  function open(payloadJson) {
    closingFromHost = false
    window.visible = true
    Qt.callLater(function() { collectProc.running = true; keyCatcher.forceActiveFocus() })
  }

  function close() {
    closingFromHost = true
    window.visible = false
    closingFromHost = false
  }

  function requestClose() {
    if (shell && typeof shell.hide === "function") shell.hide("blitz.settings")
    else window.visible = false
  }

  readonly property color foreground: Color.foreground
  readonly property color background: Color.background
  readonly property color dimColor: Util.alpha(Color.foreground, 0.55)
  readonly property color okColor: Qt.rgba(0.45, 0.82, 0.52, 1)
  readonly property color cardColor: Color.popups.background
  // The settings window IS a popup surface: presets in blitz.theme restyle it.
  readonly property color glassColor: Color.popups.background
  readonly property color hairline: Util.alpha(Color.foreground, 0.12)
  readonly property string fontFamily: Style.font.family
  property string toast: ""
  property string section: "style"
  property bool ready: false
  property var state: ({})
  property string providerFilter: ""
  property string tsAddName: ""
  property string tsAddDaemon: ""

  readonly property var sections: [
    { id: "style", label: "Style", glyph: "\uF1FC" },
    { id: "bar", label: "Bar & Widgets", glyph: "\uF0DB" },
    { id: "ai", label: "AI Providers", glyph: "\uEF15" },
    { id: "followcast", label: "Followcast", glyph: "\uF03D" },
    { id: "tailscale", label: "Tailscale", glyph: "\uEF09" },
    { id: "system", label: "System", glyph: "\uF011" }
  ]

  function apply(payload) {
    try { var d = JSON.parse(String(payload)) } catch (e) { return }
    if (d.ok !== true) return
    ready = true
    state = d
  }

  function run(command, args) {
    actionProc.command = ["python3", collectorPath, command].concat(args || [])
    actionProc.running = true
  }

  function themeRun(args) {
    actionProc.command = ["python3", collectorPath, "theme"].concat(args)
    actionProc.running = true
  }

  function showToast(text) {
    toast = text
    toastTimer.restart()
  }

  readonly property string collectorPath: {
    var url = String(Qt.resolvedUrl("settings_collect.py"))
    return url.startsWith("file://") ? url.substring(7) : url
  }

  readonly property var themeState: state.theme || ({})

  readonly property var codexbarProviders: {
    var rows = (state.codexbar && state.codexbar.providers ? state.codexbar.providers : [])
    var q = providerFilter.toLowerCase()
    if (!q) return rows
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i]
      if (String(r.label || "").toLowerCase().indexOf(q) >= 0 || String(r.id || "").toLowerCase().indexOf(q) >= 0)
        out.push(r)
    }
    return out
  }

  readonly property var followcastMonitors: {
    var fc = state.followcast
    return fc && fc.monitors ? fc.monitors : []
  }

  onSectionChanged: if (section === "bar") collectProc.running = !collectProc.running

  FloatingWindow {
    id: window
    title: "Omarchy Settings"
    color: "transparent"
    implicitWidth: 980
    implicitHeight: 700
    minimumSize: Qt.size(720, 560)

    onVisibleChanged: {
      if (!visible && !root.closingFromHost && root.shell && typeof root.shell.hide === "function")
        root.shell.hide("blitz.settings")
    }

    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.requestClose()

      // The glass card. Window color is transparent so the compositor blurs
      // whatever is behind it; the card itself is the theme's popup surface —
      // blitz.theme presets restyle this window like any dropdown.
      BorderSurface {
        id: glassCard
        anchors.fill: parent
        radius: Math.max(Style.cornerRadius, Style.space(10))
        color: root.glassColor
        borderSpec: Border.localOrSurfaceSpec("popups", "border", Color.popups.border, Color.popups.border, Math.max(1, Style.space(1)))

        // header ---------------------------------------------------------------
        Item {
          id: header
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: Style.space(48)

        Text {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
          text: "Settings"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          anchors.right: closeButton.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          text: root.toast
          visible: root.toast !== ""
          color: root.okColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Button {
          id: closeButton
          anchors.right: parent.right
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(28)
          text: "✕"
          foreground: root.foreground
          onClicked: root.requestClose()
        }

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: root.hairline
        }
      }

      // sidebar --------------------------------------------------------------
      Rectangle {
        id: sidebar
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: Style.space(196)
        color: Util.alpha(Color.foreground, 0.03)

        Rectangle {
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: parent.right
          width: 1
          color: root.hairline
        }

        Column {
          anchors.fill: parent
          anchors.margins: Style.space(10)
          spacing: Style.space(4)

            Repeater {
              model: root.sections
              delegate: BorderSurface {
                id: navRow
                required property var modelData
                readonly property bool active: root.section === modelData.id
                width: parent.width
                height: Style.space(34)
                radius: Style.spacing.labelGap
                color: active
                  ? Style.selectedFillFor(root.foreground, Color.accent)
                  : (navHover.hovered ? Util.alpha(root.foreground, 0.04) : "transparent")
                borderSpec: Border.none()
                Behavior on color { ColorAnimation { duration: 120 } }

                // Accent pill marking the active section.
                Rectangle {
                  visible: navRow.active
                  anchors.left: parent.left
                  anchors.leftMargin: -Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(3)
                  height: parent.height * 0.55
                  radius: width / 2
                  color: Color.accent
                }

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(10)
                  spacing: Style.space(10)

                  Text {
                    text: navRow.modelData.glyph
                    color: navRow.active ? Color.accent : root.dimColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: navRow.modelData.label
                    color: navRow.active ? root.foreground : root.dimColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: navRow.active
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                HoverHandler { id: navHover }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.section = navRow.modelData.id
                }
              }
            }
        }
      }

      // content --------------------------------------------------------------
      Flickable {
        id: content
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.leftMargin: Style.space(14)
        anchors.rightMargin: Style.space(14)
        anchors.topMargin: Style.space(12)
        anchors.bottomMargin: Style.space(12)
        clip: true
        contentWidth: width
        contentHeight: contentCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar {}

        Column {
          id: contentCol
          width: content.width - Style.space(8)
          spacing: Style.space(12)

          // ===== STYLE =====
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.section === "style"

            PanelSectionHeader { text: "STYLE PRESETS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Repeater {
              model: {
                var rows = (root.themeState.builtinPresets || []).concat(root.themeState.userPresets || [])
                return rows.length ? rows : []
              }
              delegate: BorderSurface {
                id: presetRow
                required property var modelData
                readonly property bool active: (root.themeState.preset || "default") === modelData.id
                width: parent.width
                height: Style.space(52)
                radius: Style.spacing.labelGap
                color: active ? Style.selectedFillFor(root.foreground, Color.accent) : "transparent"
                borderSpec: active ? Border.controlSpec("normal", root.foreground, Color.accent) : Border.none()

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(10)

                  // Live swatch preview: bar, panel, border.
                  Item {
                    width: swatchRow.width
                    anchors.verticalCenter: parent.verticalCenter
                    height: Style.space(26)

                    Row {
                      id: swatchRow
                      anchors.centerIn: parent
                      spacing: -6

                      Repeater {
                        model: presetRow.modelData.swatches || []
                        delegate: Rectangle {
                          required property var modelData
                          width: Style.space(20)
                          height: width
                          radius: width / 2
                          color: modelData
                          border.width: 1
                          border.color: Util.alpha(root.foreground, 0.35)
                        }
                      }
                    }
                  }

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    width: parent.width - swatchRow.width - checkMark.width - parent.spacing * 2

                    Text {
                      width: parent.width
                      text: presetRow.modelData.label
                      color: presetRow.active ? root.foreground : root.dimColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                      elide: Text.ElideRight
                    }

                    Text {
                      width: parent.width
                      text: presetRow.modelData.description || ""
                      color: root.dimColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  Text {
                    id: checkMark
                    anchors.verticalCenter: parent.verticalCenter
                    text: presetRow.active ? "\uF00C" : ""
                    color: Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: { root.themeRun(["apply", presetRow.modelData.id]); root.showToast("Applied " + presetRow.modelData.label) }
                }
              }
            }

            PanelSectionHeader { text: "LIVE CONTROLS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Repeater {
              model: [
                { key: "bar-alpha", label: "Bar opacity", min: 0, max: 1, step: 0.05 },
                { key: "panel-alpha", label: "Panel opacity", min: 0, max: 1, step: 0.05 },
                { key: "text-dim", label: "Bar text dim", min: 0, max: 0.6, step: 0.05 },
                { key: "font-size", label: "Font size", min: 8, max: 20, step: 1, integer: true }
              ]
              delegate: Row {
                required property var modelData
                width: parent.width
                spacing: Style.space(10)

                Text {
                  id: sliderLabel
                  text: modelData.label
                  color: root.dimColor
                  font.family: root.fontFamily; font.pixelSize: Style.font.caption
                  width: parent.width * 0.25
                  anchors.verticalCenter: parent.verticalCenter
                }

                PanelSlider {
                  width: parent.width - sliderLabel.width - parent.spacing
                  minimum: modelData.min
                  maximum: modelData.max
                  step: modelData.step
                  integer: !!modelData.integer
                  value: (root.themeState.sliders || {})[modelData.key] !== undefined
                    ? (root.themeState.sliders || {})[modelData.key]
                    : (modelData.key === "font-size" ? 12 : (modelData.key === "text-dim" ? 0 : 1))
                  onReleased: function(v) {
                    root.themeRun(["slide", modelData.key, String(modelData.integer ? Math.round(v) : v)])
                  }
                }
              }
            }

            PanelSectionHeader { text: "OMARCHY THEME"; foreground: root.foreground; fontFamily: root.fontFamily }

            // Theme gallery: each card previews the theme's own palette.
            Grid {
              width: parent.width
              columns: Math.max(2, Math.floor(width / Style.space(170)))
              spacing: Style.space(8)

              Repeater {
                model: root.themeState.themes || []
                delegate: BorderSurface {
                  id: themeCard
                  required property var modelData
                  width: (parent.width - parent.spacing * (parent.columns - 1)) / parent.columns
                  height: Style.space(58)
                  radius: Style.spacing.labelGap
                  color: themeCard.modelData.active
                    ? Style.selectedFillFor(root.foreground, Color.accent)
                    : (themeHover.hovered ? Util.alpha(root.foreground, 0.04) : "transparent")
                  borderSpec: themeCard.modelData.active
                    ? Border.controlSpec("normal", root.foreground, Color.accent)
                    : Border.none()
                  Behavior on color { ColorAnimation { duration: 120 } }

                  Row {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(8)

                    // The theme's own palette, in miniature.
                    Rectangle {
                      width: Style.space(24)
                      height: width
                      radius: width / 2
                      color: themeCard.modelData.background
                      border.width: 1
                      border.color: Util.alpha(root.foreground, 0.3)
                      anchors.verticalCenter: parent.verticalCenter

                      Rectangle {
                        width: parent.width / 2.6
                        height: width
                        radius: width / 2
                        color: themeCard.modelData.accent
                        anchors.centerIn: parent
                      }
                    }

                    Text {
                      width: parent.width - parent.children[0].width - parent.spacing * 2
                      text: themeCard.modelData.name
                      color: themeCard.modelData.active ? root.foreground : root.dimColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: themeCard.modelData.active
                      elide: Text.ElideRight
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  HoverHandler { id: themeHover }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.themeRun(["set-theme", themeCard.modelData.name]); root.showToast("Theme: " + themeCard.modelData.name) }
                  }
                }
              }
            }
          }

          // ===== BAR & WIDGETS =====
          Column {
            width: parent.width
            spacing: Style.space(14)
            visible: root.section === "bar"

            Repeater {
              model: root.state.layouts || []
              delegate: Column {
                id: screenCol
                required property var modelData
                width: parent.width
                spacing: Style.space(8)

                PanelSectionHeader {
                  text: screenCol.modelData.label.toUpperCase()
                  foreground: root.foreground; fontFamily: root.fontFamily
                }

                Repeater {
                  model: ["left", "center", "right"]
                  delegate: Column {
                    id: sectionCol
                    required property var modelData
                    width: parent.width
                    spacing: Style.space(4)

                    property string sectionName: modelData

                    Text {
                      text: sectionCol.modelData
                      color: root.dimColor
                      font.family: root.fontFamily; font.pixelSize: Style.font.caption
                      font.bold: true
                    }

                    Repeater {
                      model: screenCol.modelData.sections ? (screenCol.modelData.sections[sectionCol.modelData] || []) : []
                      delegate: Item {
                        id: widgetRow
                        required property var modelData
                        width: parent.width
                        height: widgetRow.modelData.present ? Style.space(40) : Style.space(30)

                        Column {
                          anchors.left: parent.left
                          anchors.leftMargin: Style.space(6)
                          anchors.right: widgetSwitch.left
                          anchors.rightMargin: Style.space(10)
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: 1

                          Text {
                            width: parent.width
                            text: widgetRow.modelData.id + (widgetRow.modelData.present ? "" : "  (hidden)")
                            color: widgetRow.modelData.present ? root.foreground : root.dimColor
                            font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall
                            font.italic: !widgetRow.modelData.present
                            elide: Text.ElideRight
                          }

                          Row {
                            visible: (root.state.widgetSettings || {}).hasOwnProperty(widgetRow.modelData.id)
                            spacing: Style.space(8)

                            Repeater {
                              model: (root.state.widgetSettings || {})[widgetRow.modelData.id] || []
                              delegate: Item {
                                id: segRow
                                required property var modelData
                                property bool segOn: {
                                  var v = widgetRow.modelData.settings ? widgetRow.modelData.settings[segRow.modelData.key] : undefined
                                  return v === undefined ? true : (v === true || v === "true")
                                }

                                width: segLabel.implicitWidth
                                height: segLabel.implicitHeight

                                Text {
                                  id: segLabel
                                  anchors.fill: parent
                                  text: segRow.modelData.label
                                  color: segRow.segOn ? root.foreground : root.dimColor
                                  font.family: root.fontFamily; font.pixelSize: Style.font.caption
                                  font.bold: segRow.segOn
                                }
                                MouseArea {
                                  anchors.fill: parent
                                  anchors.margins: -4
                                  cursorShape: Qt.PointingHandCursor
                                  onClicked: root.run("widget-setting", [widgetRow.modelData.id, segRow.modelData.key, segRow.segOn ? "false" : "true"])
                                }
                              }
                            }
                          }
                        }

                        ToggleSwitch {
                          id: widgetSwitch
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          checked: widgetRow.modelData.present !== false
                          foreground: root.foreground
                          onToggled: root.run("layout-toggle", [screenCol.modelData.name, sectionCol.sectionName, widgetRow.modelData.id, checked ? "on" : "off"])
                        }
                      }
                    }
                  }
                }
              }
            }

            Text {
              width: parent.width
              text: "Toggles write shell.json — the bar rebuilds instantly. Removed widgets are remembered per screen+section and restored with their settings."
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ===== AI PROVIDERS =====
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.section === "ai"

            PanelSectionHeader { text: "CODEXBAR PROVIDERS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Text {
              width: parent.width
              visible: (root.state.codexbar || {}).installed !== true
              text: "The codexbar CLI is not installed. Install it from https://github.com/steipete/CodexBar/releases and every provider you enable appears on the blitz.ai chip."
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            TextField {
              width: Math.min(Style.space(320), parent.width)
              visible: (root.state.codexbar || {}).installed === true
              placeholderText: "Filter providers…"
              text: root.providerFilter
              onTextChanged: root.providerFilter = text
            }

            Repeater {
              model: root.codexbarProviders
              delegate: Item {
                id: providerRow
                required property var modelData
                width: parent.width
                height: Style.space(40)

                Column {
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(6)
                  anchors.right: providerSwitch.left
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 1

                  Text {
                    width: parent.width
                    text: providerRow.modelData.label
                    color: root.foreground
                    font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall
                    elide: Text.ElideRight
                  }
                  Text {
                    width: parent.width
                    text: providerRow.modelData.id + (providerRow.modelData.default ? " · default" : "")
                    color: root.dimColor
                    font.family: root.fontFamily; font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                ToggleSwitch {
                  id: providerSwitch
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  checked: providerRow.modelData.enabled
                  foreground: root.foreground
                  onToggled: {
                    root.run("codexbar", [providerRow.modelData.enabled ? "disable" : "enable", providerRow.modelData.id])
                    root.showToast((providerRow.modelData.enabled ? "Disabled " : "Enabled ") + providerRow.modelData.label)
                  }
                }
              }
            }

            Text {
              width: parent.width
              text: "Enabled providers appear on the blitz.ai chip within one cache refresh (~5 min). Cookie/web sources marked macOS-only report no windows on Linux and are skipped."
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ===== FOLLOWCAST =====
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.section === "followcast"

            PanelSectionHeader { text: "MONITORS & APPS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Text {
              width: parent.width
              visible: root.followcastMonitors.length === 0
              text: "Followcast is not running. Start it with `followcast` or install it from https://github.com/itz4blitz/followcast/releases"
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: root.followcastMonitors
              delegate: Column {
                id: monCol
                required property var modelData
                width: parent.width
                spacing: Style.space(4)

                Row {
                  width: parent.width
                  spacing: Style.space(10)

                  Text {
                    text: monCol.modelData.name
                    color: root.foreground
                    font.family: root.fontFamily; font.pixelSize: Style.font.body
                    font.bold: true
                    width: parent.width - monToggle.width - parent.spacing - monState.width - parent.spacing
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    id: monState
                    text: monCol.modelData.enabled ? "sharing" : "muted"
                    color: monCol.modelData.enabled ? root.okColor : root.dimColor
                    font.family: root.fontFamily; font.pixelSize: Style.font.caption
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  ToggleSwitch {
                    id: monToggle
                    anchors.verticalCenter: parent.verticalCenter
                    checked: monCol.modelData.enabled
                    foreground: root.foreground
                    onToggled: root.run("followcast", ["monitor", monCol.modelData.name, checked ? "on" : "off"])
                  }
                }

                Repeater {
                  model: monCol.modelData.apps || []
                  delegate: Item {
                    id: appRow
                    required property var modelData
                    width: parent.width
                    height: Style.space(30)

                    Text {
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(18)
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.right: appSwitch.left
                      anchors.rightMargin: Style.space(10)
                      text: appRow.modelData.className || appRow.modelData.title || "?"
                      color: appRow.modelData.enabled ? root.foreground : root.dimColor
                      font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                    }

                    ToggleSwitch {
                      id: appSwitch
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      checked: appRow.modelData.enabled
                      foreground: root.foreground
                      onToggled: root.run("followcast", ["app", appRow.modelData.className, checked ? "on" : "off"])
                    }
                  }
                }
              }
            }
          }

          // ===== TAILSCALE =====
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.section === "tailscale"

            PanelSectionHeader { text: "SERVICE SHORTCUTS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Text {
              width: parent.width
              text: "Services your tailnet hides from this machine's peer list (ACLs) cannot be auto-discovered. List them per daemon and the blitz.tailscale chip shows, probes, and links them."
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Repeater {
              model: (root.state.tailscale || {}).daemons || []
              delegate: Column {
                id: tsDaemonCol
                required property var modelData
                width: parent.width
                spacing: Style.space(4)

                property string daemonId: modelData

                Text {
                  text: tsDaemonCol.daemonId
                  color: root.foreground
                  font.family: root.fontFamily; font.pixelSize: Style.font.body
                  font.bold: true
                }

                Repeater {
                  model: ((root.state.tailscale || {}).services || {})[tsDaemonCol.daemonId] || []
                  delegate: Item {
                    id: svcRow
                    required property var modelData
                    width: parent.width
                    height: Style.space(28)

                    Text {
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(16)
                      anchors.verticalCenter: parent.verticalCenter
                      text: svcRow.modelData
                      color: root.foreground
                      font.family: root.fontFamily; font.pixelSize: Style.font.bodySmall
                    }

                    Button {
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      text: "Remove"
                      foreground: root.foreground
                      onClicked: root.run("ts-service", ["remove", tsDaemonCol.daemonId, svcRow.modelData])
                    }
                  }
                }

                Row {
                  width: parent.width
                  spacing: Style.space(8)

                  TextField {
                    id: tsNameField
                    width: parent.width - tsAddButton.width - parent.spacing
                    placeholderText: "hostname (e.g. ci)"
                    text: root.tsAddName
                    onTextChanged: root.tsAddName = text
                  }

                  Button {
                    id: tsAddButton
                    text: "Add to " + tsDaemonCol.daemonId
                    foreground: root.foreground
                    enabled: root.tsAddName !== ""
                    onClicked: {
                      root.run("ts-service", ["add", tsDaemonCol.daemonId, root.tsAddName])
                      root.tsAddName = ""
                    }
                  }
                }
              }
            }
          }

          // ===== SYSTEM =====
          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.section === "system"

            PanelSectionHeader { text: "SHELL"; foreground: root.foreground; fontFamily: root.fontFamily }

            Text {
              width: parent.width
              text: "Theme: " + (root.themeState.theme || "—") + " · Preset: " + (root.themeState.preset || "default")
              color: root.dimColor
              font.family: root.fontFamily; font.pixelSize: Style.font.caption
            }

            Button {
              text: "Restart the shell"
              foreground: root.foreground
              onClicked: { root.showToast("Restarting…"); root.run("restart-shell", []) }
            }

            PanelSectionHeader { text: "PLUGINS"; foreground: root.foreground; fontFamily: root.fontFamily }

            Repeater {
              model: root.state.enabledPlugins || []
              delegate: Text {
                required property var modelData
                text: "· " + modelData
                color: root.dimColor
                font.family: root.fontFamily; font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }

      // busy shimmer while the first state loads — inline, never blocking
      Text {
        anchors.right: header.right
        anchors.rightMargin: Style.space(48)
        anchors.verticalCenter: header.verticalCenter
        text: root.ready ? "" : "loading…"
        visible: !root.ready && root.toast === ""
        color: root.dimColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.italic: true
      }
      } // glassCard
    }

    Process {
      id: collectProc
      command: ["python3", root.collectorPath, "state"]
      stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.apply(text) }
    }

    Process {
      id: actionProc
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: {
          collectProc.running = true
        }
      }
    }
  }

  Timer {
    id: toastTimer
    interval: 2400
    onTriggered: root.toast = ""
  }
}
