# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Enable this repository's configuration-generation pre-commit hook."""

from pathlib import Path
import stat
import subprocess


def main():
    root = Path(__file__).resolve().parents[1]
    current = subprocess.run(["git", "config", "--get", "core.hooksPath"], cwd=root,
                             capture_output=True, text=True, encoding="utf-8")
    if current.returncode not in (0, 1):
        raise SystemExit("Unable to read core.hooksPath")
    if current.stdout.strip() not in ("", ".githooks"):
        raise SystemExit("Another core.hooksPath is configured; integrate .githooks/pre-commit into that hook first.")
    hook = root / ".githooks/pre-commit"
    hook.chmod(hook.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    subprocess.run(["git", "config", "--local", "core.hooksPath", ".githooks"], cwd=root, check=True)
    print("Enabled .githooks/pre-commit for this repository.")


if __name__ == "__main__":
    main()
