#!/usr/bin/env python3
"""Record the handbook topics with Godot Movie Maker on a desktop display."""

import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SCENARIOS = ROOT / "tools/handbook_scenarios"
CLIPS = ROOT / "art/handbook"
LOCK = Path("/tmp/hold-til-dawn-handbook.lock")
TOPIC_ID = re.compile(r"[a-z_]+")


def check_picture(movie, seconds):
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
         "stream=codec_name,width,height,r_frame_rate,duration", "-of", "json", str(movie)],
        capture_output=True, text=True, check=True, timeout=30,
    )
    streams = json.loads(probe.stdout)["streams"]
    if not streams:
        raise ValueError("Movie Maker produced no video stream")
    video = streams[0]
    if (video["codec_name"], video["width"], video["height"], video["r_frame_rate"]) != ("theora", 960, 540, "30/1"):
        raise ValueError(f"Expected a 960 × 540 Theora stream at 30 fps, got {video}")
    if abs(float(video.get("duration", 0)) - seconds) > 1 / 30 + 0.000001:
        raise ValueError(f"Expected {seconds}s of video, got {video.get('duration', 'no duration')}")
    # The game can stand still during a hold, but its progress indicators keep drawing.
    frames = subprocess.run(
        ["ffmpeg", "-nostdin", "-hide_banner", "-xerror", "-i", str(movie), "-map", "0:v:0",
         "-vf", "freezedetect=n=0.0002:d=1.25", "-f", "null", "-"],
        capture_output=True, text=True, check=True, timeout=30,
    )
    freeze = re.search(r"freeze_start: ([\d.]+)", frames.stderr)
    if freeze is not None:
        raise ValueError(f"The capture picture stopped updating at {freeze[1]}s")


def record(godot, topic, environment):
    with tempfile.TemporaryDirectory(prefix=".recording-", dir=CLIPS) as directory:
        movie = Path(directory) / f"{topic}.ogv"
        result = subprocess.run(
            [godot, "--path", str(ROOT), "--resolution", "960x540", "--fixed-fps", "30",
             "--log-file", str(movie.with_suffix(".log")), "--write-movie", str(movie),
             "res://tools/HandbookClips.tscn", "--", f"--topic={topic}"],
            env=environment, capture_output=True, text=True, timeout=180,
        )
        output = result.stdout + result.stderr
        success = re.search(rf"^HANDBOOK CLIP OK: {topic} (\d+(?:\.\d+)?)s$", output, re.MULTILINE)
        if result.returncode != 0 or success is None or "SCRIPT ERROR" in output:
            raise ValueError(f"Godot did not complete the recording (exit {result.returncode})\n{output.strip()}")
        check_picture(movie, float(success[1]))
        size = movie.stat().st_size
        movie.replace(CLIPS / movie.name)
    print(success[0], flush=True)
    print(f"{topic}.ogv: {size} bytes", flush=True)
    return size


def main(topics):
    topics = topics or sorted(path.stem for path in SCENARIOS.glob("*.gd") if path.is_file())
    if not topics:
        raise ValueError("No handbook scenarios found")
    for topic in topics:
        if TOPIC_ID.fullmatch(topic) is None or not (SCENARIOS / f"{topic}.gd").is_file():
            raise ValueError(f"Unknown or invalid topic id: {topic!r}")
    godot = os.environ.get("GODOT_BIN") or shutil.which("godot") or "/Applications/Godot.app/Contents/MacOS/Godot"
    environment = {name: value for name, value in os.environ.items()
                   if not name.startswith("HTD_BOT_") and name != "OPENROUTER_API_KEY"}

    total = 0
    failed = False
    with LOCK.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        CLIPS.mkdir(parents=True, exist_ok=True)
        awake = subprocess.Popen(["caffeinate", "-d", "-w", str(os.getpid())]) if sys.platform == "darwin" else None
        try:
            for topic in topics:
                try:
                    total += record(godot, topic, environment)
                except subprocess.CalledProcessError as error:
                    print(f"{topic}: {error}\n{error.stderr.strip()}", file=sys.stderr)
                    failed = True
                except (OSError, ValueError, subprocess.TimeoutExpired) as error:
                    print(f"{topic}: {error}", file=sys.stderr)
                    failed = True
        finally:
            if awake is not None:
                awake.terminate()
                awake.wait(timeout=5)
    print(f"Total: {total} bytes")
    return int(failed)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError) as error:
        sys.exit(str(error))
