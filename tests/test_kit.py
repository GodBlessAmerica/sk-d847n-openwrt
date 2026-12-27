# SPDX-License-Identifier: GPL-2.0-only
import importlib.util
import pathlib
import tempfile
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("stage_modules", ROOT / "scripts/stage-modules.py")
stage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage)


class Modules(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.kernel = pathlib.Path(self.temp.name)
        self.dest = self.kernel / "out"
        self.names = ["mt7915e", "mt76-connac-lib", "mt76"]
        (self.kernel / "modules.order").write_text(
            "\n".join(n + ".o" for n in self.names) + "\n")
        (self.kernel / "modules.builtin").write_text("kernel/net/mac80211.ko\n")
        for n in self.names:
            (self.kernel / (n + ".ko")).write_bytes(b"mock")
        self.deps = {"mt7915e": "mt76_connac_lib,mac80211",
                     "mt76-connac-lib": "mt76", "mt76": ""}

    def info(self, path, field):
        return path.stem.replace("-", "_") if field == "name" else self.deps[path.stem]

    def test_order(self):
        with patch.object(stage, "module_info", self.info):
            stage.stage(self.kernel, self.dest)
        self.assertEqual((self.dest / "load-order").read_text(),
                         "mt76\nmt76_connac_lib\nmt7915e\n")
        self.assertTrue((self.dest / "mt76_connac_lib.ko").exists())

    def test_missing_dependency(self):
        self.deps["mt76"] = "nonexistent"
        with patch.object(stage, "module_info", self.info):
            with self.assertRaises(ValueError):
                stage.stage(self.kernel, self.dest)
        self.assertFalse(self.dest.exists())

    def test_cycle(self):
        self.deps["mt76"] = "mt7915e"
        with patch.object(stage, "module_info", self.info):
            with self.assertRaises(ValueError):
                stage.stage(self.kernel, self.dest)


if __name__ == "__main__":
    unittest.main()
