from PIL import Image, ImageDraw
from pathlib import Path

SIZE = 1024
OUT = Path(__file__).resolve().parents[1] / "assets" / "branding" / "slider_icon.png"
OUT.parent.mkdir(parents=True, exist_ok=True)

im = Image.new("RGBA", (SIZE, SIZE), (5, 7, 8, 255))
d = ImageDraw.Draw(im)

# Deep black rounded-square canvas with a subtle inset edge.
d.rounded_rectangle((36, 36, 988, 988), radius=220, fill="#050708", outline="#202820", width=8)

# A bold, continuous lime road shaped like an S.
road = [
    (710, 245), (640, 205), (520, 195), (405, 225),
    (325, 300), (300, 390), (325, 465), (405, 510),
    (560, 535), (690, 585), (735, 665), (720, 755),
    (655, 815), (550, 845), (420, 830), (335, 785)
]
d.line(road, fill="#CCFF00", width=118, joint="curve")

# White centre dashes, placed along the winding road.
for i in range(len(road) - 1):
    x1, y1 = road[i]
    x2, y2 = road[i + 1]
    for t in (0.28, 0.72):
        x = int(x1 + (x2 - x1) * t)
        y = int(y1 + (y2 - y1) * t)
        d.rounded_rectangle((x - 10, y - 24, x + 10, y + 24), radius=10, fill="#FFFFFF")

# Location marker integrated into the upper-right corner.
d.ellipse((700, 90, 900, 290), fill="#CCFF00")
d.ellipse((760, 150, 840, 230), fill="#050708")
d.polygon([(730, 245), (870, 245), (800, 390)], fill="#CCFF00")

im.convert("RGB").save(OUT, "PNG", optimize=True)
print(f"Created {OUT}")
