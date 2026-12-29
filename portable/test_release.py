from pathlib import Path
import tempfile
import unittest
from unittest import mock

import build
import publish
import track


def released(version, number, draft=False, prerelease=False):
    return {"tag_name": f"v{version}-centos7-portable.{number}",
            "draft": draft, "prerelease": prerelease}


class TestRelease(unittest.TestCase):
    def test_numeric_and_rc_order(self):
        ordered = ["0.3.0-rc.9", "0.3.0-rc.10", "0.3.0", "0.3.1-rc.1", "0.4.0", "0.10.0", "1.0.0"]
        self.assertEqual(ordered, sorted(reversed(ordered), key=track.key))
        for bad in ["next", "1.0.0-alpha.1", "v0.4.0", "0.4.0-rc.1/xx", "0.4.0\nxx"]:
            with self.assertRaises(ValueError):
                track.key(bad)

    def test_idempotent_and_no_downgrade(self):
        history = [released("0.3.0-rc.4", 7), released("0.3.0-rc.4", 4, prerelease=True),
                   released("0.4.0-rc.1", 8, draft=True)]
        source = {"version": "0.4.0-rc.1", "integrity": "sample"}
        self.assertEqual(track.choose(source, history), dict(source, number=8))
        history[-1]["draft"] = False
        self.assertIsNone(track.choose(source, history))
        self.assertIsNone(track.choose({"version": "0.3.0-rc.4"}, history))
        with self.assertRaises(ValueError):
            track.choose(source, [])

    def test_paths(self):
        for name in ["/etc/n", "../t", "lib/../../foo", "a//b", "a\\b", "b\nc"]:
            with self.assertRaises(ValueError):
                build.safe(name)

    def test_templates(self):
        plan = {"version": "1.2.3-rc.11", "number": 20}
        path = build.HERE / "template"
        text = build.render(build.HERE / "install.sh.in", plan)
        self.assertIn("1.2.3-rc.11-centos7-portable.20", text)
        self.assertIn("dsh-centos7-v20", text)
        self.assertIn("Harness 20", build.render(path / "runtime/shortcuts.cjs", plan))
        self.assertIn("default: standard", build.render(path / "runtime/offline.yml", plan))
        self.assertIn("ma firefox/128.0", build.render(path / "runtime/open-browser.sh", plan))

    def test_release_files(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(
                publish, "Path", side_effect=lambda name: Path(folder) / name):
            out = Path(folder) / "out"
            out.mkdir()
            name = "dsh-centos7-x86_64-v8.run"
            run = out / name
            run.write_bytes(b"test")
            (out / (name + ".sha256")).write_text(build.sha(run) + "  " + name + "\n")
            (out / "DeepSeek-Harness-V8-使用说明.txt").write_bytes(b"manual")
            self.assertEqual(publish.artifacts(8)[0], name)
            run.write_bytes(b"changed")
            with self.assertRaises(ValueError):
                publish.artifacts(8)
            run.write_bytes(b"test")
            (out / "extra").touch()
            with self.assertRaises(ValueError):
                publish.artifacts(8)


if __name__ == "__main__":
    unittest.main()
