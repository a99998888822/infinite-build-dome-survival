"""Deepen the grass-tuft stalk colour, keeping every pixel and the exact palette.

The four tuft PNGs were painted relative to the ground tone:
  stalk ("grass_th" outline pixels) = ground * 0.84  -> (37, 56, 28)
  leaf  (highlight pixels)          = ground * 1.20  -> (52, 80, 40)
Only the stalk is deepened here (to ground * 0.75), so each blade reads as a dark
stalk with a light tip like the approved reference, and the leaf keeps its value.
"""
from pathlib import Path
from PIL import Image

BASE = Path(__file__).resolve().parents[2] / "assets/sprites/background/meadow/grass_tufts"

REMAP = {
    (37, 56, 28, 255): (32, 50, 25, 255),   # stalk: ground * 0.84 -> * 0.75
}
GROUND = (43, 66, 33)


def main() -> None:
    for name in ("grass_tuft_a", "grass_tuft_b", "grass_tuft_c", "grass_tuft_d"):
        path = BASE / (name + ".png")
        image = Image.open(path).convert("RGBA")
        pixels = image.load()
        changed = 0
        for y in range(image.height):
            for x in range(image.width):
                pixel = pixels[x, y]
                if pixel in REMAP:
                    pixels[x, y] = REMAP[pixel]
                    changed += 1
                elif pixel[3] != 0 and pixel[:3] != (52, 80, 40):
                    raise SystemExit(f"{name}: unexpected colour {pixel} at {x},{y}")
        image.save(path, optimize=False)
        print(f"{name}: {image.width}x{image.height} stalk pixels {changed}")

    for index, name in enumerate(("grass_tuft_a", "grass_tuft_b", "grass_tuft_c", "grass_tuft_d")):
        image = Image.open(BASE / (name + ".png")).convert("RGBA")
        colours = sorted({p[:3] for p in image.getdata() if p[3] != 0})
        print(name, [(c, round(sum(c) / sum(GROUND), 2)) for c in colours])


if __name__ == "__main__":
    main()
