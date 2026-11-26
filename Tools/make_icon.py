"""Draws the DuoChess icon: an open chessboard folded along its centre, on a night-sky ground.

Writes AppIcon.png at 1024 x 1024 with no transparency, as App Store Connect requires.
"""
import math
import sys

from PIL import Image, ImageDraw, ImageFilter

S = 4  # supersampling factor for smooth edges
N = 1024 * S


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def background():
    top, bottom = (24, 30, 52), (6, 8, 16)
    image = Image.new("RGB", (N, N))
    draw = ImageDraw.Draw(image)
    for y in range(N):
        draw.line([(0, y), (N, y)], fill=lerp(top, bottom, y / N))
    # Soft light behind the board.
    glow = Image.new("L", (N, N), 0)
    ImageDraw.Draw(glow).ellipse([N * 0.18, N * 0.22, N * 0.82, N * 0.86], fill=120)
    glow = glow.filter(ImageFilter.GaussianBlur(N * 0.09))
    warm = Image.new("RGB", (N, N), (90, 70, 52))
    return Image.composite(warm, image, glow)


def project(u, v, side):
    """Maps a board point to the image. u runs 0..1 across one half, v runs 0..1 down.

    Each half is tilted toward the viewer like the pages of an open book.
    """
    cx, top, bottom = N * 0.5, N * 0.27, N * 0.80
    half_width = N * 0.33
    lift = N * 0.07  # outer edges rise, so the fold reads as a valley
    x = cx + side * u * half_width
    y_top = top - lift * u
    y_bottom = bottom - lift * u * 0.35
    y = y_top + (y_bottom - y_top) * v
    return (x, y)


def quad(side, u0, u1, v0, v1):
    return [project(u0, v0, side), project(u1, v0, side), project(u1, v1, side), project(u0, v1, side)]


def draw_half(draw, side):
    light, dark = (226, 196, 150), (92, 58, 36)
    shade = 0.92 if side < 0 else 1.0
    for file in range(4):
        for rank in range(8):
            colour_index = (file + rank + (0 if side > 0 else 1)) % 2
            colour = light if colour_index == 0 else dark
            colour = tuple(int(c * shade) for c in colour)
            draw.polygon(quad(side, file / 4, (file + 1) / 4, rank / 8, (rank + 1) / 8), fill=colour)


def main(path):
    image = background()
    draw = ImageDraw.Draw(image)

    # Shadow under the board.
    shadow = Image.new("L", (N, N), 0)
    ImageDraw.Draw(shadow).polygon(
        [project(1, 1, -1), project(0, 1.06, 1), project(1, 1, 1), project(0.6, 1.12, 1), project(0.6, 1.12, -1)],
        fill=150)
    shadow = shadow.filter(ImageFilter.GaussianBlur(N * 0.03))
    image = Image.composite(Image.new("RGB", (N, N), (0, 0, 0)), image, shadow)
    draw = ImageDraw.Draw(image)

    for side in (-1, 1):
        draw_half(draw, side)

    # Titanium frame around each half.
    frame = (190, 196, 206)
    width = int(N * 0.008)
    for side in (-1, 1):
        draw.line(quad(side, 0, 1, 0, 1) + [project(0, 0, side)], fill=frame, width=width, joint="curve")

    # Brushed metal hinge along the fold.
    for i in range(int(N * 0.012)):
        t = i / (N * 0.012)
        colour = lerp((250, 250, 255), (150, 156, 168), abs(t - 0.5) * 2)
        offset = (t - 0.5) * N * 0.012
        draw.line([(N * 0.5 + offset, project(0, 0, 1)[1]), (N * 0.5 + offset, project(0, 1, 1)[1])], fill=colour)

    image = image.resize((1024, 1024), Image.LANCZOS).convert("RGB")
    image.save(path, "PNG")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "AppIcon.png")
