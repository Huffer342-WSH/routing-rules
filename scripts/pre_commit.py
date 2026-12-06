# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Rebuild and stage configuration artifacts from the Git index."""

from pathlib import Path
import subprocess
import tempfile

SOURCES = (
    "scripts/build_configs.py",
    "templates/common.yaml",
    "templates/provider.yaml",
    "templates/override.js.tpl",
)
OUTPUTS = ("override.js", "mihomo-provider-template.yaml")


def main():
    root = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True, encoding="utf-8").strip())
    with tempfile.TemporaryDirectory(prefix="clash-config-commit-") as directory:
        staging = Path(directory)
        # Git's index may differ from the working tree during a partial commit.
        subprocess.run([
            "git", "checkout-index", f"--prefix={staging.as_posix()}/", "--", *SOURCES,
        ], cwd=root, check=True)
        output = staging / "generated"
        subprocess.run([
            "uv", "run", "--no-project", str(staging / "scripts/build_configs.py"),
            "--output-dir", str(output),
        ], cwd=root, check=True)
        for name in OUTPUTS:
            (root / name).write_bytes((output / name).read_bytes())
        subprocess.run(["git", "add", "--", *OUTPUTS], cwd=root, check=True)


if __name__ == "__main__":
    main()
