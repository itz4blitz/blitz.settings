import QtQuick
import qs.Ui

// Gear chip: summons the blitz.settings panel — a real FloatingWindow that
// stays open until closed, never auto-hides.
BarWidget {
  id: root
  moduleName: "blitz.settings"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uF013"
    horizontalMargin: 7.5
    onPressed: function(button) {
      if (!root.bar) return
      root.bar.run("omarchy-shell shell summon blitz.settings '{}'")
    }
  }
}
