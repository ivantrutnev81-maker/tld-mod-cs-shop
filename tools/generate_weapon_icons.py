"""Generate crisp 128x128 transparent RGBA 2D weapon icons for TLD HUD inventory slots."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = Path(__file__).resolve().parents[1] / "assets" / "textures"
SIZE = 512  # 4x supersample -> downsampled to 128x128
FINAL = 128

# CS-inspired dark gunmetal + tactical accent palettes per weapon
METAL_DARK = (38, 42, 46, 255)
METAL_MID = (64, 70, 76, 255)
METAL_LIGHT = (128, 136, 145, 255)
SILVER_HI = (205, 212, 220, 255)
SILVER_MID = (150, 158, 168, 255)
WOOD_BASE = (146, 86, 42, 255)
WOOD_DARK = (102, 56, 26, 255)
OLIVE_BASE = (86, 98, 62, 255)
OLIVE_DARK = (58, 68, 42, 255)
BLACK_GRIP = (28, 30, 34, 255)
OUTLINE = (14, 16, 18, 255)


def poly(d: ImageDraw.ImageDraw, pts, fill, outline=OUTLINE, width=6):
    d.polygon(pts, fill=fill)
    if outline:
        d.line(list(pts) + [pts[0]], fill=outline, width=width, joint="curve")


def draw_knife(d: ImageDraw.ImageDraw):
    # Tactical CS 1.6 knife angled cleanly across the frame
    # Handle
    poly(d, [(78, 340), (196, 254), (228, 294), (112, 384)], BLACK_GRIP)
    for k in range(4):
        x0 = 104 + k * 24
        y0 = 330 - k * 18
        d.line([(x0, y0), (x0 + 20, y0 + 26)], fill=METAL_MID, width=5)
    # Guard
    poly(d, [(188, 240), (218, 220), (254, 286), (224, 308)], METAL_DARK)
    # Blade spine + curved belly
    poly(d, [
        (220, 242), (346, 152), (438, 134),
        (398, 206), (318, 262), (242, 280)
    ], SILVER_MID)
    # Upper highlight bevel
    poly(d, [
        (228, 244), (344, 160), (424, 144),
        (350, 198), (244, 260)
    ], SILVER_HI, outline=None)
    # Fuller groove
    d.line([(258, 242), (336, 186)], fill=METAL_DARK, width=8)


def draw_deagle(d: ImageDraw.ImageDraw):
    # Iconic massive brushed-chrome Desert Eagle
    # Grip
    poly(d, [(126, 246), (196, 246), (170, 398), (94, 386)], BLACK_GRIP)
    # Frame / trigger guard
    poly(d, [(140, 226), (346, 226), (332, 256), (196, 256)], SILVER_MID)
    poly(d, [(200, 256), (264, 256), (258, 306), (190, 306)], OUTLINE, outline=OUTLINE, width=2)
    poly(d, [(212, 260), (250, 260), (245, 294), (206, 294)], (0, 0, 0, 0), outline=None)
    d.line([(228, 260), (222, 284)], fill=METAL_LIGHT, width=7)
    # Heavy triangular slide
    poly(d, [(128, 168), (416, 168), (424, 212), (402, 232), (132, 232)], SILVER_HI)
    # Barrel / top rib shadow
    poly(d, [(254, 174), (412, 174), (416, 206), (254, 206)], SILVER_MID, outline=OUTLINE, width=4)
    # Ejection port & serrations
    poly(d, [(190, 172), (246, 172), (246, 202), (190, 202)], METAL_DARK, outline=None)
    for k in range(5):
        x = 142 + k * 9
        d.line([(x, 176), (x, 224)], fill=METAL_DARK, width=4)
    # Sights & hammer
    poly(d, [(134, 152), (154, 152), (158, 168), (134, 168)], METAL_DARK)
    poly(d, [(392, 154), (406, 154), (408, 168), (392, 168)], METAL_DARK)
    poly(d, [(112, 198), (132, 184), (132, 214)], METAL_DARK)


def draw_ak47(d: ImageDraw.ImageDraw):
    # Classic wooden-furniture AK-47 with curved magazine
    # Wood stock
    poly(d, [(32, 232), (152, 212), (152, 264), (36, 304)], WOOD_BASE)
    poly(d, [(42, 268), (146, 240), (146, 258), (44, 294)], WOOD_DARK, outline=None)
    # Pistol grip
    poly(d, [(158, 256), (194, 256), (174, 344), (136, 336)], WOOD_DARK)
    # Curved magazine
    poly(d, [(244, 256), (288, 256), (308, 324), (294, 386), (246, 376), (254, 316)], METAL_DARK)
    d.line([(264, 266), (282, 322), (272, 372)], fill=METAL_LIGHT, width=5)
    # Receiver
    poly(d, [(150, 200), (318, 200), (318, 258), (150, 258)], METAL_MID)
    poly(d, [(158, 194), (296, 194), (312, 204), (152, 204)], METAL_LIGHT, outline=None)
    # Wooden handguard + gas tube
    poly(d, [(316, 198), (400, 198), (400, 244), (316, 244)], WOOD_BASE)
    poly(d, [(322, 224), (394, 224), (394, 238), (322, 238)], WOOD_DARK, outline=None)
    # Gas tube + barrel + front sight
    poly(d, [(318, 178), (414, 178), (414, 198), (318, 198)], METAL_DARK)
    poly(d, [(400, 206), (484, 206), (484, 222), (400, 222)], METAL_DARK)
    # Iconic front sight tower
    poly(d, [(444, 166), (464, 166), (468, 208), (440, 208)], METAL_DARK)
    # Trigger guard
    d.line([(194, 258), (206, 290), (244, 290), (244, 258)], fill=METAL_DARK, width=7)


def draw_m4a1(d: ImageDraw.ImageDraw):
    # Tactical M4A1 carbine with carry handle & suppressor tip
    # Collapsible stock
    poly(d, [(28, 208), (108, 208), (108, 242), (76, 268), (28, 276)], METAL_DARK)
    poly(d, [(108, 208), (160, 208), (160, 230), (108, 230)], METAL_MID)
    # Receiver
    poly(d, [(154, 198), (298, 198), (298, 254), (154, 254)], METAL_MID)
    # Carry handle
    poly(d, [(176, 162), (274, 162), (284, 198), (166, 198)], METAL_DARK)
    poly(d, [(188, 176), (262, 176), (266, 194), (184, 194)], (0, 0, 0, 0), outline=None)
    # Pistol grip
    poly(d, [(158, 252), (190, 252), (170, 336), (138, 328)], BLACK_GRIP)
    # Slightly curved STANAG mag
    poly(d, [(248, 254), (284, 254), (298, 344), (260, 352)], METAL_DARK)
    # Ribbed handguard
    poly(d, [(298, 196), (390, 196), (390, 236), (298, 236)], BLACK_GRIP)
    for k in range(5):
        x = 308 + k * 16
        d.line([(x, 200), (x, 232)], fill=METAL_LIGHT, width=4)
    # Barrel + front sight + compact suppressor
    poly(d, [(390, 206), (484, 206), (484, 224), (390, 224)], METAL_DARK)
    poly(d, [(410, 164), (426, 164), (432, 206), (404, 206)], METAL_DARK)
    poly(d, [(438, 200), (486, 200), (486, 230), (438, 230)], BLACK_GRIP)


def draw_awp(d: ImageDraw.ImageDraw):
    # Olive-drab AWP sniper rifle with big scope & long barrel
    # Olive chassis stock
    poly(d, [
        (26, 222), (182, 222), (336, 222),
        (336, 254), (218, 260), (198, 306), (168, 306),
        (166, 268), (118, 268), (94, 306), (30, 298)
    ], OLIVE_BASE)
    # Thumbhole cutout & cheek pad
    poly(d, [(112, 238), (156, 238), (156, 266), (112, 266)], (0, 0, 0, 0), outline=OUTLINE, width=4)
    poly(d, [(44, 214), (108, 214), (108, 228), (44, 228)], BLACK_GRIP)
    # Scope rings & big sniper optic
    poly(d, [(190, 198), (206, 198), (206, 222), (190, 222)], METAL_DARK)
    poly(d, [(254, 198), (270, 198), (270, 222), (254, 222)], METAL_DARK)
    poly(d, [(144, 164), (176, 174), (288, 174), (324, 158), (324, 204), (288, 194), (176, 194), (144, 202)], BLACK_GRIP)
    d.line([(178, 178), (290, 178)], fill=METAL_LIGHT, width=5)
    # Box magazine
    poly(d, [(228, 256), (268, 256), (268, 296), (228, 296)], METAL_DARK)
    # Long fluted barrel + muzzle brake
    poly(d, [(334, 222), (470, 222), (470, 238), (334, 238)], METAL_DARK)
    poly(d, [(464, 216), (488, 216), (488, 244), (464, 244)], METAL_MID)
    # Folded bipod legs
    d.line([(332, 250), (398, 276)], fill=METAL_DARK, width=10)
    d.ellipse([392, 270, 412, 290], fill=BLACK_GRIP)


def draw_mp5(d: ImageDraw.ImageDraw):
    # Compact MP5 Navy SMG with curved mag & retracting stock
    # Retracted stock rails
    poly(d, [(64, 210), (154, 210), (154, 226), (64, 226)], METAL_DARK)
    poly(d, [(58, 198), (82, 198), (82, 286), (58, 286)], BLACK_GRIP)
    # Receiver
    poly(d, [(146, 196), (318, 196), (318, 254), (146, 254)], METAL_MID)
    poly(d, [(154, 188), (308, 188), (318, 200), (146, 200)], METAL_DARK, outline=None)
    # Grip
    poly(d, [(154, 252), (192, 252), (174, 336), (138, 328)], BLACK_GRIP)
    # Curved MP5 magazine
    poly(d, [(254, 254), (288, 254), (304, 326), (294, 378), (258, 370), (264, 322)], METAL_DARK)
    # Chunky forearm handguard
    poly(d, [(316, 198), (394, 198), (394, 246), (316, 246)], BLACK_GRIP)
    # Barrel + ring front sight
    poly(d, [(394, 206), (446, 206), (446, 228), (394, 228)], METAL_DARK)
    poly(d, [(398, 178), (416, 178), (418, 208), (396, 208)], METAL_DARK)
    # Trigger guard
    d.line([(190, 256), (206, 288), (242, 288), (242, 256)], fill=METAL_DARK, width=7)


def draw_m3(d: ImageDraw.ImageDraw):
    # M3 Super 90 pump/tactical shotgun
    # Buttstock
    poly(d, [(30, 242), (168, 214), (176, 260), (42, 314)], BLACK_GRIP)
    # Receiver
    poly(d, [(168, 198), (304, 198), (304, 250), (168, 250)], METAL_MID)
    poly(d, [(224, 208), (274, 208), (274, 228), (224, 228)], METAL_LIGHT, outline=None)
    # Pistol grip
    poly(d, [(166, 248), (196, 248), (180, 318), (148, 310)], BLACK_GRIP)
    # Long barrel + mag tube
    poly(d, [(304, 202), (484, 202), (484, 220), (304, 220)], METAL_DARK)
    poly(d, [(304, 226), (456, 226), (456, 242), (304, 242)], METAL_MID)
    # Ribbed pump forend
    poly(d, [(312, 222), (396, 222), (396, 256), (312, 256)], BLACK_GRIP)
    for k in range(5):
        x = 322 + k * 14
        d.line([(x, 226), (x, 252)], fill=METAL_LIGHT, width=4)
    # Front bead sight
    d.ellipse([468, 190, 482, 204], fill=SILVER_HI, outline=OUTLINE, width=3)


DRAWERS = {
    "knife": draw_knife,
    "deagle": draw_deagle,
    "ak47": draw_ak47,
    "m4a1": draw_m4a1,
    "awp": draw_awp,
    "mp5": draw_mp5,
    "m3": draw_m3,
}


def make_icon(wid: str, drawer) -> None:
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    drawer(draw)

    # Soft dark drop shadow for instant readability on light or dark HUD slots
    alpha = img.getchannel("A")
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(radius=9)))
    out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    out.alpha_composite(shadow, dest=(0, 8))
    out.alpha_composite(img)

    # Center-crop tight bounds with padding inside 128x128 square
    bbox = out.getbbox()
    if bbox:
        crop = out.crop(bbox)
        w, h = crop.size
        target = FINAL - 16
        scale = min(target / max(1, w), target / max(1, h))
        nw, nh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
        resized = crop.resize((nw, nh), Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (FINAL, FINAL), (0, 0, 0, 0))
        canvas.alpha_composite(resized, dest=((FINAL - nw) // 2, (FINAL - nh) // 2))
    else:
        canvas = out.resize((FINAL, FINAL), Image.Resampling.LANCZOS)

    dest = OUT_DIR / f"icon_{wid}.png"
    canvas.save(dest, "PNG")
    print(f"Wrote {dest} ({canvas.size})")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for wid, fn in DRAWERS.items():
        make_icon(wid, fn)


if __name__ == "__main__":
    main()
