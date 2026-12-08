#!/usr/bin/env python3
"""Side-by-side comparisons of the macOS app and the Windows 11 / GNOME builds of the same state.

    tools/preview/compare.py [--in /tmp/overlay-preview] [--out docs/screenshots]

Reads <in>/{mac,windows,linux}/<state>-<scheme>.png (2x renders of the 520x560 stage from mac.sh and render.sh) and
writes <out>/compare-<state>.png: columns macOS | Windows 11 | GNOME, rows light | dark. The orb states go into one
compare-orb.png, zoomed in on the orb. `--mac-selector` is a helper for mac.sh (crops a full-screen capture).
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

COLS = [("mac", "macOS"), ("windows", "Windows 11"), ("linux", "GNOME")]
PANEL = ["expanded", "thumb", "reply", "working-reply", "note", "setup", "setup-new", "selector", "selector-hint"]
ORB = ["icon", "hover", "working", "unread"]
# region of interest per state, in stage points (x0, y0, x1, y1)
ROI = {
    "expanded": (40, 400, 500, 530), "thumb": (40, 400, 500, 530), "note": (40, 300, 500, 530),
    "setup": (60, 20, 460, 420), "setup-new": (60, 20, 460, 420),
}
FULL = (0, 0, 520, 560)


def font(size, bold=False):
    for p in ["/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc",
              "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]:
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def load(src, side, state, scheme, roi, scale):
    p = os.path.join(src, side, f"{state}-{scheme}.png")
    if not os.path.exists(p):
        return None
    im = Image.open(p).convert("RGB")
    k = im.width / 520
    im = im.crop(tuple(round(v * k) for v in roi))
    return im.resize((round(im.width / k * scale), round(im.height / k * scale)), Image.LANCZOS)


def grid(cells, labels, rows_label, title):
    """cells[r][c] images (same size per cell)."""
    w = max(im.width for row in cells for im in row if im)
    h = max(im.height for row in cells for im in row if im)
    pad, top, left = 16, 64, 70
    W = left + len(labels) * (w + pad) + pad
    H = top + len(cells) * (h + pad) + pad
    out = Image.new("RGB", (W, H), (246, 246, 248))
    d = ImageDraw.Draw(out)
    d.text((pad, 14), title, fill=(30, 30, 30), font=font(22, True))
    for c, lab in enumerate(labels):
        d.text((left + pad + c * (w + pad), 40), lab, fill=(60, 60, 60), font=font(16))
    for r, row in enumerate(cells):
        d.text((pad, top + r * (h + pad) + h // 2 - 8), rows_label[r], fill=(90, 90, 90), font=font(14))
        for c, im in enumerate(row):
            x, y = left + pad + c * (w + pad), top + r * (h + pad)
            if im:
                out.paste(im, (x, y))
            else:
                d.rectangle([x, y, x + w, y + h], outline=(200, 200, 200))
                d.text((x + 10, y + 10), "n/a", fill=(150, 150, 150), font=font(14))
    return out


def mac_selector(full, x, y, w, h, dst, scale=2.0):
    """Crop the stage out of a full-screen capture of the mac selector. The hint state draws only a 36% dim and the
    hint capsule (64..96pt from the top of the screen, centered), so it is rebuilt from the macOS app's idle stage
    (icon-<scheme>.png, rendered first) dimmed, with the capsule cut from the capture seated 24pt from the top."""
    im = Image.open(full).convert("RGB")
    x, y, w, h = (float(v) for v in (x, y, w, h))
    if "hint" not in os.path.basename(dst):
        im.crop(tuple(round(v * scale) for v in (x, y, x + w, y + h))).save(dst)
        return
    scheme = "dark" if dst.endswith("-dark.png") else "light"
    stage = Image.open(os.path.join(os.path.dirname(dst), f"icon-{scheme}.png")).convert("RGB")
    stage = Image.blend(stage, Image.new("RGB", stage.size, (0, 0, 0)), 0.36)
    cx = im.width // 2
    band = im.crop((0, round(64 * scale), im.width, round(96 * scale)))
    px = band.load()
    mid = range(band.height // 2 - 5, band.height // 2 + 5)
    bright = {i for i in range(band.width) if any(sum(px[i, j]) > 3 * 185 for j in mid)}
    # the capsule's text runs outward from the center: grow while there's more text within 24pt
    gap = round(24 * scale)
    x0 = x1 = cx
    while any(c in bright for c in range(x0 - gap, x0)):
        x0 -= 1
    while any(c in bright for c in range(x1, x1 + gap)):
        x1 += 1
    lo = min((c for c in bright if x0 <= c <= x1), default=cx)
    hi = max((c for c in bright if x0 <= c <= x1), default=cx)
    pill = band.crop((lo - round(16 * scale), 0, hi + round(14 * scale) + 1, band.height))
    mask = Image.new("L", pill.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, pill.width - 1, pill.height - 1], radius=pill.height // 2, fill=255)
    stage.paste(pill, (round((stage.width - pill.width) / 2), round(24 * scale)), mask)
    stage.save(dst)


def main(argv):
    if argv and argv[0] == "--mac-selector":
        return mac_selector(*argv[1:7])
    src, out = "/tmp/overlay-preview", "docs/screenshots"
    if "--in" in argv:
        src = argv[argv.index("--in") + 1]
    if "--out" in argv:
        out = argv[argv.index("--out") + 1]
    labels = [l for _, l in COLS]
    for st in PANEL:
        roi = ROI.get(st, FULL)
        scale = 1.0 if roi == FULL else 1.5
        cells = [[load(src, side, st, sc, roi, scale) for side, _ in COLS] for sc in ("light", "dark")]
        if not any(c for row in cells for c in row):
            continue
        grid(cells, labels, ["light", "dark"], f"{st}: same app, each OS's theme").save(os.path.join(out, f"compare-{st}.png"), optimize=True)
        print("wrote", f"compare-{st}.png")
    cells, rows = [], []
    for st in ORB:
        for sc in ("light", "dark"):
            cells.append([load(src, side, st, sc, (396, 436, 476, 516), 2.0) for side, _ in COLS])
            rows.append(f"{st}\n{sc}")
    grid(cells, labels, rows, "orb: idle, hover, working, unread").save(os.path.join(out, "compare-orb.png"), optimize=True)
    print("wrote compare-orb.png")


if __name__ == "__main__":
    main(sys.argv[1:])
