# /// script
# requires-python = ">=3.10"
# dependencies = ["ruamel.yaml==0.18.16"]
# ///
"""Exercise the real hook in an isolated Git repository, including partial staging."""

from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PreCommitTest(unittest.TestCase):
    def test_commit_uses_index_and_rejects_invalid_staged_template(self):
        with tempfile.TemporaryDirectory(prefix="clash-hook-test-") as directory:
            root = Path(directory)

            def run(*args, check=True):
                return subprocess.run(args, cwd=root, capture_output=True, text=True,
                                      encoding="utf-8", errors="replace", check=check)

            def git(*args, check=True):
                return run("git", *args, check=check)

            for name in ("scripts/build_configs.py", "scripts/pre_commit.py", "scripts/install_hooks.py",
                         "templates/common.yaml", "templates/provider.yaml", "templates/override.js.tpl",
                         ".githooks/pre-commit", ".gitattributes"):
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / name, path)
            git("init")
            git("config", "user.name", "Hook Test")
            git("config", "user.email", "test@example.com")
            run("uv", "run", "--no-project", "scripts/install_hooks.py")
            git("add", ".")
            git("-c", "commit.gpgsign=false", "commit", "-m", "Initial templates")
            self.assertIn('"mixed-port": 7890', git("show", "HEAD:override.js").stdout)

            common = root / "templates/common.yaml"
            common.write_text(common.read_text(encoding="utf-8").replace("mixed-port: 7890", "mixed-port: 8123"), encoding="utf-8")
            git("add", "templates/common.yaml")
            common.write_text(common.read_text(encoding="utf-8").replace("mixed-port: 8123", "mixed-port: 9999"), encoding="utf-8")
            git("-c", "commit.gpgsign=false", "commit", "-m", "Partially staged template")
            self.assertIn('"mixed-port": 8123', git("show", "HEAD:override.js").stdout)
            self.assertIn("mixed-port: 8123", git("show", "HEAD:mihomo-provider-template.yaml").stdout)
            self.assertIn("mixed-port: 9999", common.read_text(encoding="utf-8"))

            head = git("rev-parse", "HEAD").stdout
            common.write_text("config: [invalid", encoding="utf-8")
            git("add", "templates/common.yaml")
            failed = git("-c", "commit.gpgsign=false", "commit", "-m", "Must fail", check=False)
            self.assertNotEqual(0, failed.returncode)
            self.assertEqual(head, git("rev-parse", "HEAD").stdout)


if __name__ == "__main__":
    unittest.main()
