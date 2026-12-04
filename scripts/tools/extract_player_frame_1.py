"""Extract frame 1 of the supplied grey-haired sheet for the in-scene 2x preview.

The attachment is a 360x72 webp holding five 72x72 frames of the approved character
scale, so nothing is resampled: frame 1 is copied out at its native 72x72 and the
alpha bounds are recorded for the review.
"""

import json
import shutil
from pathlib import Path

from PIL import Image

SRC = Path(r"C:\Users\octopus\.dsh\attachments\v1\objects\f1"
           r"\f1295b728c3fc58417d610fc390ec0a2fb909299627a382cc63c85374f866b12")
OUT = Path(r"E:\project\godot-project\infinite-build-dome-survival\artifacts\previews"
           r"\player_frame_swap\r01")


def main():
    frames_dir = OUT / "frames"
    frames_dir.mkdir(parents=True, exist_ok=True)
    sheet = Image.open(SRC).convert("RGBA")
    info = {"sheet": list(sheet.size), "frame": [72, 72], "frames": []}
    for i in range(sheet.width // 72):
        frame = sheet.crop((i * 72, 0, (i + 1) * 72, 72))
        frame.save(frames_dir / f"frame_{i + 1}.png")
        used = frame.getchannel("A").getbbox()
        colors = len({c for _, c in (frame.getcolors(8192) or []) if c[3] > 0})
        info["frames"].append({"index": i + 1, "used": list(used) if used else None,
                               "art_size": [used[2] - used[0], used[3] - used[1]] if used else None,
                               "colors": colors})
    first = Image.open(frames_dir / "frame_1.png").convert("RGBA")
    used = first.getchannel("A").getbbox()
    info["display_2x"] = [(used[2] - used[0]) * 2, (used[3] - used[1]) * 2] if used else None
    (OUT / "frame-info.json").write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(info, indent=2))


if __name__ == "__main__":
    main()
