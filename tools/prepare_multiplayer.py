"""Initialize the pinned multiplayer server for this gameplay build."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "multiplayer-server"

def git(folder, *args, **kwargs):
    return subprocess.run(["git", "-c", "safe.directory=" + folder.as_posix(), "-C", str(folder), *args], **kwargs)

def main():
    git(ROOT, "submodule", "update", "--init", "--recursive", check=True)
    (SERVER / ".gdignore").write_text("# Node service files are not Godot resources.\n", encoding="utf-8")
    print("Upstream server ready for gameplay content island-8; online behavior unchanged.")

if __name__ == "__main__":
    main()
