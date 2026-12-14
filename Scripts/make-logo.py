#!/usr/bin/env python3
"""Draw the Chirp logo: a device dot with sound arcs on a teal gradient.

Renders Resources/Branding/logo.png (1024x1024) using Pillow, then
Scripts/make-icon.py packages it as Resources/AppIcon.icns.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def vertical_gradient(size, top, bottom):
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        color = lerp(top, bottom, y / (size - 1))
        for x in range(size):
            px[x, y] = color
    return img


def rounded_mask(size, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return mask


def main():
    root = Path(__file__).resolve().parent.parent
    output = root / "Resources" / "Branding" / "logo.png"

    # Deep teal gradient background.
    img = vertical_gradient(SIZE, (8, 62, 66), (5, 32, 46)).convert("RGBA")
    draw = ImageDraw.Draw(img)

    # Soft glow behind the motif.
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    glow_draw.ellipse([330, 242, 870, 782], fill=(45, 212, 191, 26))
    img = Image.alpha_composite(img, glow)
    draw = ImageDraw.Draw(img)

    center_x, center_y = 430, SIZE // 2

    # Three sound arcs radiating right, like a chirp, with round caps.
    arcs = [
        (240, 66, (94, 234, 212)),
        (350, 84, (153, 246, 228)),
        (440, 100, (255, 255, 255)),
    ]
    for radius, width, color in arcs:
        box = [
            center_x - radius, center_y - radius,
            center_x + radius, center_y + radius,
        ]
        draw.arc(box, start=-54, end=54, fill=(*color, 235), width=width)
        cap_r = width // 2
        for sign in (-1, 1):
            angle = math.radians(54 * sign)
            ex = center_x + radius * math.cos(angle)
            ey = center_y + radius * math.sin(angle)
            draw.ellipse(
                [ex - cap_r, ey - cap_r, ex + cap_r, ey + cap_r],
                fill=(*color, 235),
            )

    # The "device": a filled dot the sound radiates from.
    dot_r = 60
    draw.ellipse(
        [center_x - dot_r, center_y - dot_r,
         center_x + dot_r, center_y + dot_r],
        fill=(255, 255, 255, 255),
    )
    # Inner teal core so the dot reads as a speaker/phone, not a bullet.
    core_r = 32
    draw.ellipse(
        [center_x - core_r, center_y - core_r,
         center_x + core_r, center_y + core_r],
        fill=(13, 148, 136, 255),
    )

    # Rounded-corner app-icon mask.
    img.putalpha(rounded_mask(SIZE, 220))
    output.parent.mkdir(parents=True, exist_ok=True)
    img.save(output)
    print(f"Wrote {output.relative_to(root)}")


if __name__ == "__main__":
    main()
