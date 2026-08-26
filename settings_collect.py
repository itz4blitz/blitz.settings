#!/usr/bin/env python3
"""Central settings hub for the blitz.* Omarchy plugins.

One JSON collector behind the blitz.settings panel (a real FloatingWindow,
summoned via `omarchy-shell shell summon blitz.settings`). Every operation is
generic: it reads whatever shell.json, the sibling plugins, and the user's own
CLIs (followcast, codexbar) say. Nothing about a particular machine is baked
in — screens, providers, monitors, and services are all discovered.

Usage:
  settings_collect.py state
  settings_collect.py theme <args...>            # pass-through to blitz.theme
  settings_collect.py layout-toggle <screen|default> <section> <id> <on|off>
  settings_collect.py widget-setting <id> <key> <value>
  settings_collect.py codexbar <enable|disable> <provider>
  settings_collect.py followcast monitor <name> <on|off>
  settings_collect.py followcast app <class> <on|off>
  settings_collect.py ts-service add <daemon> <name>
  settings_collect.py ts-service remove <daemon> <name>
  settings_collect.py restart-shell
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
SHELL_JSON = HOME / ".config" / "omarchy" / "shell.json"
STATE_FILE = Path(__file__).resolve().parent / "state.json"
SECTIONS = ("left", "center", "right")
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")
PROVIDER_LINE = re.compile(r"^(\S+):\s+(enabled|disabled)(?:\s+(default))?\s+\((.+)\)$")

# Widget entries whose inline settings the panel exposes. Anything else is
# still toggleable; these just get their own settings row too.
WIDGET_SETTINGS = {
    "blitz.stats": [
        {"key": "showCpu", "label": "CPU"},
        {"key": "showRam", "label": "RAM"},
        {"key": "showDisk", "label": "SSD"},
        {"key": "showNet", "label": "Network"},
        {"key": "showGpu", "label": "GPU"},
    ],
}


def load_state() -> dict:
    try:
        raw = json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return raw if isinstance(raw, dict) else {}


def save_state(state: dict) -> None:
    STATE_FILE.write_text(json.dumps(state, indent=2, sort_keys=True), encoding="utf-8")


def read_shell_json() -> dict:
    try:
        raw = json.loads(SHELL_JSON.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return raw if isinstance(raw, dict) else {}


def write_shell_json(data: dict) -> None:
    SHELL_JSON.parent.mkdir(parents=True, exist_ok=True)
    tmp = SHELL_JSON.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    tmp.replace(SHELL_JSON)


def entry_id(entry) -> str:
    if isinstance(entry, str):
        return entry
    if isinstance(entry, dict) and entry.get("id"):
        return str(entry["id"])
    return ""


def _layout(data: dict, screen: str) -> dict:
    bar = data.get("bar") if isinstance(data.get("bar"), dict) else {}
    if screen != "default":
        layouts = bar.get("screenLayouts") if isinstance(bar.get("screenLayouts"), dict) else {}
        override = layouts.get(screen) if isinstance(layouts.get(screen), dict) else {}
        layout = override.get("layout")
        if isinstance(layout, dict):
            return layout
    layout = bar.get("layout")
    return layout if isinstance(layout, dict) else {}


def entry_settings(entry) -> dict:
    if not isinstance(entry, dict):
        return {}
    return {k: v for k, v in entry.items() if k != "id"}


def layout_snapshot(data: dict) -> list[dict]:
    """Screens in play: the default layout plus every explicit screenLayout.

    Rows remember `present: false` for widgets this tool removed, so the panel
    can offer them back (with their original settings) instead of hiding them.
    """
    bar = data.get("bar") if isinstance(data.get("bar"), dict) else {}
    state = load_state()
    removed = state.get("removedWidgets") if isinstance(state.get("removedWidgets"), dict) else {}
    screens = [{"name": "default", "label": "Primary (default)"}]
    layouts = bar.get("screenLayouts") if isinstance(bar.get("screenLayouts"), dict) else {}
    for name in layouts:
        if isinstance(name, str) and name:
            screens.append({"name": name, "label": name})
    out = []
    for screen in screens:
        layout = _layout(data, screen["name"])
        sections = {}
        for section in SECTIONS:
            entries = layout.get(section) if isinstance(layout.get(section), list) else []
            rows = [
                {"id": entry_id(entry), "settings": entry_settings(entry), "present": True}
                for entry in entries
            ]
            prefix = f"{screen['name']}|{section}|"
            for key, entry in removed.items():
                if key.startswith(prefix) and isinstance(entry, dict):
                    rows.append({"id": entry_id(entry), "settings": entry_settings(entry), "present": False})
            sections[section] = rows
        out.append({"name": screen["name"], "label": screen["label"], "sections": sections})
    return out


def layout_toggle(screen: str, section: str, widget_id: str, on: bool) -> dict:
    if section not in SECTIONS or not NAME_RE.fullmatch(widget_id or ""):
        return {"ok": False, "error": "invalid"}
    data = read_shell_json()
    layout = _layout(data, screen)
    if not layout:
        return {"ok": False, "error": "no-layout"}
    entries = layout.get(section)
    if not isinstance(entries, list):
        entries = []
        layout[section] = entries
    state = load_state()
    removed = state.get("removedWidgets") if isinstance(state.get("removedWidgets"), dict) else {}
    if on:
        key = f"{screen}|{section}|{widget_id}"
        entry = removed.get(key, {"id": widget_id})
        entries.append(entry)
        removed.pop(key, None)
    else:
        kept = []
        removed_entry = None
        for entry in entries:
            if entry_id(entry) == widget_id:
                removed_entry = entry
            else:
                kept.append(entry)
        if removed_entry is None:
            return {"ok": False, "error": "not-present"}
        entries[:] = kept
        removed[f"{screen}|{section}|{widget_id}"] = removed_entry
    state["removedWidgets"] = removed
    save_state(state)
    write_shell_json(data)
    return {"ok": True, "screen": screen, "section": section, "id": widget_id, "on": bool(on)}


def parse_value(raw: str):
    text = str(raw).strip()
    if text.lower() in ("true", "false"):
        return text.lower() == "true"
    try:
        return int(text)
    except ValueError:
        pass
    try:
        return float(text)
    except ValueError:
        pass
    return text


def widget_setting(widget_id: str, key: str, value: str) -> dict:
    if not NAME_RE.fullmatch(widget_id or "") or not NAME_RE.fullmatch(key or ""):
        return {"ok": False, "error": "invalid"}
    parsed = parse_value(value)
    data = read_shell_json()
    bar = data.get("bar") if isinstance(data.get("bar"), dict) else {}
    changed = 0
    targets = [bar.get("layout")]
    layouts = bar.get("screenLayouts") if isinstance(bar.get("screenLayouts"), dict) else {}
    for override in layouts.values():
        if isinstance(override, dict) and isinstance(override.get("layout"), dict):
            targets.append(override["layout"])
    for layout in targets:
        if not isinstance(layout, dict):
            continue
        for section in SECTIONS:
            entries = layout.get(section)
            if not isinstance(entries, list):
                continue
            for i, entry in enumerate(entries):
                if entry_id(entry) != widget_id or not isinstance(entry, dict):
                    continue
                if parsed is False and str(key).startswith("show"):
                    entry.pop(key, None)  # absent == default true
                else:
                    entry[key] = parsed
                changed += 1
    if not changed:
        return {"ok": False, "error": "not-present"}
    write_shell_json(data)
    return {"ok": True, "id": widget_id, "key": key, "value": parsed}


def parse_codexbar_providers(text: str) -> list[dict]:
    rows = []
    for line in str(text or "").splitlines():
        match = PROVIDER_LINE.match(line.strip())
        if not match:
            continue
        pid, status, default, label = match.groups()
        rows.append({"id": pid, "enabled": status == "enabled", "default": bool(default), "label": label})
    return rows


def codexbar_providers(run=subprocess.run) -> list[dict]:
    binary = shutil.which("codexbar")
    if not binary:
        return []
    try:
        result = run([binary, "config", "providers"], capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return []
    return parse_codexbar_providers(result.stdout or "")


def codexbar_toggle(action: str, provider: str) -> dict:
    if action not in ("enable", "disable") or not NAME_RE.fullmatch(provider or ""):
        return {"ok": False, "error": "invalid"}
    binary = shutil.which("codexbar")
    if not binary:
        return {"ok": False, "error": "codexbar-missing"}
    try:
        result = subprocess.run(
            [binary, "config", action, "--provider", provider],
            capture_output=True, text=True, timeout=30,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {"ok": False, "error": "failed"}
    return {"ok": result.returncode == 0, "action": action, "provider": provider}


def theme_collect_path() -> Path:
    return Path(__file__).resolve().parent.parent / "blitz.theme" / "theme_collect.py"


def theme_passthrough(args: list[str]) -> dict:
    path = theme_collect_path()
    if not path.is_file() or not args:
        return {"ok": False, "error": "blitz.theme-missing"}
    try:
        result = subprocess.run(
            ["python3", str(path), *args],
            capture_output=True, text=True, timeout=180,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {"ok": False, "error": "failed"}
    try:
        payload = json.loads(result.stdout or "")
    except ValueError:
        payload = {"ok": result.returncode == 0}
    return payload if isinstance(payload, dict) else {"ok": result.returncode == 0}


def followcast_cli() -> str:
    for candidate in (HOME / ".local/bin/followcast", Path(shutil.which("followcast") or "")):
        if candidate.is_file():
            return str(candidate)
    return ""


def followcast_status() -> dict | None:
    cli = followcast_cli()
    if not cli:
        return None
    try:
        raw = subprocess.run([cli, "status"], capture_output=True, text=True, timeout=15).stdout
        payload = json.loads(raw)
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return None
    return payload if isinstance(payload, dict) else None


def followcast_set(kind: str, name: str, on: bool) -> dict:
    if kind not in ("monitor", "app") or not name:
        return {"ok": False, "error": "invalid"}
    cli = followcast_cli()
    if not cli:
        return {"ok": False, "error": "followcast-missing"}
    sub = "set-monitor" if kind == "monitor" else "set-app"
    try:
        result = subprocess.run(
            [cli, "policy", sub, name, "on" if on else "off"],
            capture_output=True, text=True, timeout=15,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {"ok": False, "error": "failed"}
    return {"ok": result.returncode == 0}


def ts_services_path() -> Path:
    return Path(__file__).resolve().parent.parent / "blitz.tailscale" / "services.json"


def ts_daemons() -> list[str]:
    """Daemon ids the tailscale chip knows about: default + /run sockets."""
    daemons = ["default"]
    root = Path("/run")
    sockets = list(root.glob("tailscale*.sock")) + (list((root / "tailscale").glob("*.sock")) if (root / "tailscale").is_dir() else [])
    for path in sorted(sockets):
        name = path.name
        ident = name.removeprefix("tailscaled-").removeprefix("tailscale-").removesuffix(".sock")
        if ident and ident not in ("default", "tailscaled") and ident not in daemons:
            daemons.append(ident)
    return daemons


def ts_services(path: Path | None = None) -> dict[str, list[str]]:
    target = path or ts_services_path()
    try:
        raw = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return {str(k): [str(n) for n in v] for k, v in raw.items() if isinstance(v, list)} if isinstance(raw, dict) else {}


def ts_service_mutate(action: str, daemon: str, name: str, path: Path | None = None) -> dict:
    if action not in ("add", "remove") or not NAME_RE.fullmatch(daemon or "") or not NAME_RE.fullmatch(name or ""):
        return {"ok": False, "error": "invalid"}
    target = path or ts_services_path()
    services = ts_services(target)
    names = services.get(daemon, [])
    if action == "add":
        if name in names:
            return {"ok": True, "unchanged": True}
        names.append(name)
    else:
        if name not in names:
            return {"ok": True, "unchanged": True}
        names = [n for n in names if n != name]
    if names:
        services[daemon] = names
    else:
        services.pop(daemon, None)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(services, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return {"ok": True, "action": action, "daemon": daemon, "name": name}


def emit_state() -> dict:
    data = read_shell_json()
    theme_state = theme_passthrough(["state"]) if theme_collect_path().is_file() else {}
    enabled_plugins = [str(p.get("id")) for p in data.get("plugins", []) if isinstance(p, dict)]
    return {
        "ok": True,
        "theme": theme_state if theme_state.get("ok") else None,
        "layouts": layout_snapshot(data),
        "enabledPlugins": enabled_plugins,
        "widgetSettings": {pid: rows for pid, rows in WIDGET_SETTINGS.items() if pid in enabled_plugins},
        "codexbar": {
            "installed": bool(shutil.which("codexbar")),
            "providers": codexbar_providers(),
        },
        "followcast": followcast_status(),
        "tailscale": {"daemons": ts_daemons(), "services": ts_services()},
    }


def restart_shell() -> dict:
    binary = shutil.which("omarchy-restart-shell")
    if not binary:
        return {"ok": False, "error": "missing"}
    subprocess.Popen([binary], start_new_session=True)
    return {"ok": True}


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if not args or args[0] == "state":
        print(json.dumps(emit_state()))
        return 0
    command, rest = args[0], args[1:]
    if command == "theme":
        print(json.dumps(theme_passthrough(rest)))
    elif command == "layout-toggle" and len(rest) == 5 and rest[4] in ("on", "off"):
        print(json.dumps(layout_toggle(rest[0], rest[1], rest[2], rest[3] == "on")))
    elif command == "widget-setting" and len(rest) == 3:
        print(json.dumps(widget_setting(rest[0], rest[1], rest[2])))
    elif command == "codexbar" and len(rest) == 2:
        print(json.dumps(codexbar_toggle(rest[0], rest[1])))
    elif command == "followcast" and len(rest) == 3 and rest[2] in ("on", "off"):
        print(json.dumps(followcast_set(rest[0], rest[1], rest[2] == "on")))
    elif command == "ts-service" and len(rest) == 3:
        print(json.dumps(ts_service_mutate(rest[0], rest[1], rest[2])))
    elif command == "restart-shell" and not rest:
        print(json.dumps(restart_shell()))
    else:
        print(json.dumps({"ok": False, "error": "usage"}))
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
