# blitz.settings

Central settings hub for the blitz.* Omarchy plugins — one **⚙ gear chip**
that opens a real settings window (`FloatingWindow`, summoned via
`omarchy-shell shell summon blitz.settings`). It stays open until you close
it with Esc or the ✕ button; it never hides on mouse movement.

```bash
omarchy plugin add https://github.com/itz4blitz/blitz.settings.git --enable
omarchy plugin update blitz.settings
```

## Sections

- **Style** — the full `blitz.theme` surface inside the window: style
  presets (Clear Glass, Frost, Ink, Whisper…), live sliders (bar/panel
  opacity, text dim, font size), and the Omarchy theme switcher. Restyles
  the bar and every dropdown instantly.
- **Bar & Widgets** — every screen's bar layout (default + per-monitor
  overrides): toggle widgets on/off with switches, restore hidden ones with
  their original settings, and flip per-widget segments (stats CPU/RAM/SSD/
  network/GPU). Writes `shell.json`, so the bar rebuilds immediately.
- **AI Providers** — enable/disable every CodexBar provider (searchable);
  enabled ones appear on the `blitz.ai` chip within one cache refresh.
- **Followcast** — monitor and per-app share policy, live.
- **Tailscale** — manage the `blitz.tailscale` service shortcuts
  (`services.json`) per daemon.
- **System** — current theme/preset, enabled plugin list, shell restart.

Everything is discovered at runtime: screens from your `shell.json`,
providers from your CodexBar config, monitors from the Followcast CLI,
daemons from `/run/tailscale*.sock`. Nothing about any machine is baked in.

Sibling plugins are optional — Style degrades to a hint if `blitz.theme` is
missing, the panel works without any of them.

## Test

```bash
python3 -m unittest discover -s . -p 'test_*.py'
```
