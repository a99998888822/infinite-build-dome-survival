"""Run one Godot scene headless and wait for it, writing every message to a log.

The engine exe is a GUI-subsystem binary, so a bare PowerShell call returns before
the process exits and the scene output is lost. This wrapper waits, mirrors stdout
and stderr into one file, and reports the exit code.

Usage:
    python scripts/tools/run_headless_scene.py --godot <exe> --log <file> \
        --timeout 300 -- --path . --scene res://scenes/tests/foo.tscn
"""
import argparse
import subprocess
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--timeout", type=float, default=300.0)
    parser.add_argument("args", nargs=argparse.REMAINDER)
    parsed = parser.parse_args()
    engine = parsed.godot.resolve()
    if not engine.is_file():
        parser.error(f"Godot executable does not exist: {engine}")
    child_args = parsed.args[1:] if parsed.args[:1] == ["--"] else parsed.args
    if "--headless" not in child_args:
        child_args = ["--headless", *child_args]
    parsed.log.parent.mkdir(parents=True, exist_ok=True)
    with parsed.log.open("w", encoding="utf-8") as output:
        try:
            result = subprocess.run(
                [str(engine), *child_args],
                stdout=output, stderr=subprocess.STDOUT,
                timeout=parsed.timeout, cwd=Path(__file__).resolve().parents[2],
            )
        except subprocess.TimeoutExpired:
            print(f"HEADLESS timeout after {parsed.timeout}s: {parsed.log}", file=sys.stderr)
            return 124
    print(f"HEADLESS exit={result.returncode} log={parsed.log}")
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
