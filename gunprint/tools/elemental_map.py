"""Draw the Elemental Keys floor plan the probe dumped (map.json) as a PNG.

    PROBE_SHOTS=/tmp/shots godot --path . res://tools/elemental_probe.tscn
    python3 tools/elemental_map.py /tmp/shots/map.json /tmp/shots/map.png
"""
import json
import sys
from PIL import Image, ImageDraw, ImageFont

EL = {"fire": (255, 110, 30), "frost": (120, 210, 255), "storm": (170, 140, 255), "venom": (120, 240, 60)}
KIND = {0: "START", 1: "COMBAT", 2: "BENCH", 3: "SHOP", 4: "TREASURE", 5: "SECRET", 6: "BOSS"}
DIRS = [(0, -1), (1, 0), (0, 1), (-1, 0)]


def font(size):
    for path in ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                 "/usr/share/fonts/dejavu/DejaVuSans-Bold.ttf"]:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            pass
    return ImageFont.load_default()


def main(src, dst):
    plan = json.load(open(src))
    cells = plan["cells"]
    xs = [c["x"] for c in cells]
    ys = [c["y"] for c in cells]
    cs, gap, pad = 120, 34, 60
    w = (max(xs) - min(xs) + 1) * (cs + gap) + pad * 2
    h = (max(ys) - min(ys) + 1) * (cs + gap) + pad * 2 + 120
    img = Image.new("RGB", (max(w, 760), h), (14, 14, 20))
    d = ImageDraw.Draw(img)
    f_big, f_small = font(17), font(13)

    def box(c):
        x = pad + (c["x"] - min(xs)) * (cs + gap)
        y = pad + 70 + (c["y"] - min(ys)) * (cs + gap)
        return x, y

    d.text((pad, 18), "ELEMENTAL KEYS  seed %d  zone %d" % (plan["seed"], plan["zone"]), font=font(22), fill=(235, 235, 245))
    for c in cells:
        x, y = box(c)
        for i in c["doors"]:
            dx, dy = DIRS[i]
            cx, cy = x + cs // 2, y + cs // 2
            d.line([(cx, cy), (cx + dx * (cs // 2 + gap // 2), cy + dy * (cs // 2 + gap // 2))], fill=(90, 90, 110), width=8)
    for c in cells:
        x, y = box(c)
        kind = KIND.get(c["kind"], "?")
        col = (48, 48, 58)
        if c["region"]:
            r, g, b = EL[c["region"]]
            col = (r // 4 + 20, g // 4 + 20, b // 4 + 20)
        outline, width = (110, 110, 130), 3
        if c["vault"]:
            col = tuple(v // 2 for v in EL[c["vault_el"]])
            outline, width = EL[c["vault_el"]], 7
        if kind == "BOSS":
            col, outline, width = (90, 15, 20), (200, 150, 255), 7
        if kind == "START":
            col, outline, width = (40, 60, 70), (240, 240, 240), 6
        d.rounded_rectangle([x, y, x + cs, y + cs], radius=14, fill=col, outline=outline, width=width)
        label = kind
        sub = c["region"].upper() if c["region"] else ""
        if c["vault"]:
            label, sub = "KEY VAULT", c["vault"]
        if kind == "BOSS":
            sub = "SEALED"
        if kind == "START":
            sub = "printer + shop"
        d.text((x + 10, y + 12), label, font=f_big, fill=(240, 240, 240))
        d.text((x + 10, y + 38), sub, font=f_small, fill=(220, 220, 220))
    ly = h - 50
    lx = pad
    for name, rgb in EL.items():
        d.rectangle([lx, ly, lx + 22, ly + 22], fill=tuple(v // 4 + 20 for v in rgb), outline=rgb, width=3)
        d.text((lx + 30, ly + 2), name.upper() + " region", font=f_small, fill=(220, 220, 220))
        lx += 170
    img.save(dst)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
