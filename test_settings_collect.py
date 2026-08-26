"""blitz.settings collector tests — all fixtures fictional, no host state."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import settings_collect as sc


class LayoutSnapshotTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        sc.SHELL_JSON = Path(self._tmp.name) / "shell.json"
        sc.STATE_FILE = Path(self._tmp.name) / "state.json"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write(self, data):
        sc.SHELL_JSON.write_text(json.dumps(data), encoding="utf-8")

    def test_snapshot_lists_default_and_screen_layouts(self) -> None:
        self._write({
            "bar": {
                "layout": {"left": [{"id": "omarchy.menu"}], "center": [], "right": [{"id": "x.stats", "showNet": False}]},
                "screenLayouts": {"HDMI-A-1": {"layout": {"left": [{"id": "x.media"}], "center": [], "right": []}}},
            }
        })
        snap = sc.layout_snapshot(sc.read_shell_json())
        names = [screen["name"] for screen in snap]
        self.assertEqual(names, ["default", "HDMI-A-1"])
        default = snap[0]
        self.assertEqual(default["sections"]["left"][0]["id"], "omarchy.menu")
        self.assertEqual(default["sections"]["left"][0]["present"], True)
        self.assertEqual(default["sections"]["right"][0]["settings"], {"showNet": False})
        self.assertEqual(snap[1]["sections"]["left"][0]["id"], "x.media")

    def test_removed_widgets_reappear_as_present_false(self) -> None:
        self._write({"bar": {"layout": {"left": [], "center": [], "right": []}}})
        sc.save_state({"removedWidgets": {"default|left|omarchy.menu": {"id": "omarchy.menu"}}})
        snap = sc.layout_snapshot(sc.read_shell_json())
        row = snap[0]["sections"]["left"][0]
        self.assertEqual(row["id"], "omarchy.menu")
        self.assertEqual(row["present"], False)


class LayoutToggleTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        sc.SHELL_JSON = Path(self._tmp.name) / "shell.json"
        sc.STATE_FILE = Path(self._tmp.name) / "state.json"
        sc.write_shell_json({"bar": {"layout": {
            "left": [{"id": "a.one"}, {"id": "a.two", "flag": True}],
            "center": [],
            "right": [],
        }}})

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_remove_then_restore_keeps_settings(self) -> None:
        self.assertTrue(sc.layout_toggle("default", "left", "a.two", False)["ok"])
        data = sc.read_shell_json()
        self.assertEqual([sc.entry_id(e) for e in data["bar"]["layout"]["left"]], ["a.one"])
        self.assertTrue(sc.layout_toggle("default", "left", "a.two", True)["ok"])
        data = sc.read_shell_json()
        restored = data["bar"]["layout"]["left"][1]
        self.assertEqual(restored, {"id": "a.two", "flag": True})

    def test_restore_without_memory_adds_plain_entry(self) -> None:
        self.assertTrue(sc.layout_toggle("default", "center", "fresh.widget", True)["ok"])
        self.assertEqual(sc.read_shell_json()["bar"]["layout"]["center"], [{"id": "fresh.widget"}])

    def test_invalid_names_and_missing_widgets_fail(self) -> None:
        self.assertFalse(sc.layout_toggle("default", "left", "bad id", False)["ok"])
        self.assertFalse(sc.layout_toggle("default", "nope", "a.one", False)["ok"])
        self.assertFalse(sc.layout_toggle("default", "left", "missing", False)["ok"])

    def test_other_keys_survive(self) -> None:
        sc.write_shell_json({"bar": {"layout": {"left": [{"id": "a.one"}], "center": [], "right": []}}, "version": 1})
        sc.layout_toggle("default", "left", "a.one", False)
        self.assertEqual(sc.read_shell_json().get("version"), 1)


class WidgetSettingTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        sc.SHELL_JSON = Path(self._tmp.name) / "shell.json"
        sc.write_shell_json({"bar": {
            "layout": {"left": [], "center": [], "right": [{"id": "x.stats", "showNet": True}]},
            "screenLayouts": {"HDMI-A-1": {"layout": {"left": [], "center": [], "right": [{"id": "x.stats"}]}}},
        }})

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_setting_applies_wherever_the_widget_lives(self) -> None:
        result = sc.widget_setting("x.stats", "showGpu", "false")
        self.assertTrue(result["ok"])
        data = sc.read_shell_json()
        right = data["bar"]["layout"]["right"][0]
        self.assertNotIn("showGpu", right)  # false show* keys drop (absent == default)
        screen_right = data["bar"]["screenLayouts"]["HDMI-A-1"]["layout"]["right"][0]
        self.assertNotIn("showGpu", screen_right)
        self.assertTrue(sc.widget_setting("x.stats", "showNet", "true")["ok"])
        self.assertEqual(sc.read_shell_json()["bar"]["layout"]["right"][0]["showNet"], True)

    def test_string_and_number_values(self) -> None:
        self.assertTrue(sc.widget_setting("x.stats", "refresh", "30")["ok"])
        self.assertEqual(sc.read_shell_json()["bar"]["layout"]["right"][0]["refresh"], 30)
        self.assertTrue(sc.widget_setting("x.stats", "format", "ddd")["ok"])
        self.assertEqual(sc.read_shell_json()["bar"]["layout"]["right"][0]["format"], "ddd")

    def test_unknown_widget_fails(self) -> None:
        self.assertFalse(sc.widget_setting("nope", "showNet", "true")["ok"])


class CodexbarTest(unittest.TestCase):
    def test_parse_provider_lines(self) -> None:
        text = "\n".join([
            "codex: enabled default (Codex)",
            "claude: disabled (Claude)",
            "zai: enabled (z.ai / GLM)",
            "garbage line",
            "azureopenai: disabled (Azure OpenAI)",
        ])
        rows = sc.parse_codexbar_providers(text)
        self.assertEqual(rows[0], {"id": "codex", "enabled": True, "default": True, "label": "Codex"})
        self.assertEqual(rows[1]["enabled"], False)
        self.assertEqual(rows[2]["id"], "zai")
        self.assertEqual(rows[2]["default"], False)
        self.assertEqual(len(rows), 4)

    def test_providers_empty_without_binary(self) -> None:
        with unittest.mock.patch.object(sc.shutil, "which", return_value=""):
            self.assertEqual(sc.codexbar_providers(), [])
        with unittest.mock.patch.object(sc.shutil, "which", return_value="/usr/bin/codexbar"):
            def fake_run(cmd, **_kwargs):
                return subprocess.CompletedProcess(cmd, 0, "", "")
            with unittest.mock.patch.object(sc.subprocess, "run", fake_run):
                rows = sc.codexbar_providers()
        self.assertEqual(rows, [])  # valid binary, empty output

    def test_toggle_validates_and_runs(self) -> None:
        with unittest.mock.patch.object(sc.shutil, "which", return_value="/usr/bin/codexbar"):
            seen = []

            def fake_run(cmd, **_kwargs):
                seen.append(cmd)
                return subprocess.CompletedProcess(cmd, 0, "", "")

            with unittest.mock.patch.object(sc.subprocess, "run", fake_run):
                self.assertTrue(sc.codexbar_toggle("enable", "gemini")["ok"])
            self.assertEqual(seen[0][:4], ["/usr/bin/codexbar", "config", "enable", "--provider"])
            self.assertFalse(sc.codexbar_toggle("explode", "gemini")["ok"])
            self.assertFalse(sc.codexbar_toggle("enable", "bad;name")["ok"])


class TailscaleServicesTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.path = Path(self._tmp.name) / "services.json"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_add_remove_and_idempotence(self) -> None:
        self.assertTrue(sc.ts_service_mutate("add", "default", "ci", self.path)["ok"])
        self.assertTrue(sc.ts_service_mutate("add", "default", "docs", self.path)["ok"])
        self.assertTrue(sc.ts_service_mutate("add", "default", "ci", self.path)["unchanged"])
        self.assertEqual(sc.ts_services(self.path), {"default": ["ci", "docs"]})
        self.assertTrue(sc.ts_service_mutate("remove", "default", "ci", self.path)["ok"])
        self.assertEqual(sc.ts_services(self.path), {"default": ["docs"]})
        self.assertTrue(sc.ts_service_mutate("remove", "default", "docs", self.path)["ok"])
        self.assertEqual(sc.ts_services(self.path), {})

    def test_unsafe_names_rejected(self) -> None:
        self.assertFalse(sc.ts_service_mutate("add", "default", "a b", self.path)["ok"])
        self.assertFalse(sc.ts_service_mutate("add", "de fault", "ci", self.path)["ok"])
        self.assertFalse(sc.ts_service_mutate("nuke", "default", "ci", self.path)["ok"])

    def test_daemon_discovery_includes_run_sockets(self) -> None:
        daemons = sc.ts_daemons()
        self.assertIn("default", daemons)
        self.assertEqual(len(daemons), len(set(daemons)))


class ValueParseTest(unittest.TestCase):
    def test_parse_value(self) -> None:
        self.assertIs(sc.parse_value("true"), True)
        self.assertIs(sc.parse_value("FALSE"), False)
        self.assertEqual(sc.parse_value("42"), 42)
        self.assertEqual(sc.parse_value("3.5"), 3.5)
        self.assertEqual(sc.parse_value("ddd d MMM"), "ddd d MMM")


if __name__ == "__main__":
    unittest.main()
