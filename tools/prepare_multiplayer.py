"""Apply only this gameplay build's content-version marker to the pinned upstream server."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "multiplayer-server"
PATCH = ROOT / "patches/gameplay-content-compat.patch"

def git(folder, *args, **kwargs):
    return subprocess.run(["git", "-c", "safe.directory=" + folder.as_posix(), "-C", str(folder), *args], **kwargs)

def main():
    git(ROOT, "submodule", "update", "--init", "--recursive", check=True)
    if git(SERVER, "apply", "--check", str(PATCH), capture_output=True).returncode == 0:
        git(SERVER, "apply", str(PATCH), check=True)
    elif git(SERVER, "apply", "--reverse", "--check", str(PATCH), capture_output=True).returncode != 0:
        raise RuntimeError("Preserve server changes before applying the gameplay compatibility marker.")
    (SERVER / ".gdignore").write_text("# Node service files are not Godot resources.\n", encoding="utf-8")
    print("Upstream server ready for gameplay content island-8; online behavior unchanged.")

if __name__ == "__main__":
    main()
