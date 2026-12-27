#!/usr/bin/env python3
"""
Generate power-of-2 PBR texture sets (Albedo + Sobel Normal + Roughness)
and crisp distressed signage + 6-band slot reel strip for CS-16 Shop Mod.

Combines real CS 1.6 WAD3 extractions with procedural detail & weathering
using Pillow + numpy. Zero odds/percentage text on any sign or reel.
"""

import math
import random
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[4]  # The Long Drive/
CS_CSTRIKE = ROOT / "CS 1.6 GoldClient" / "cstrike"
MOD_DIR = Path(__file__).resolve().parents[1]
TEX_DIR = MOD_DIR / "assets" / "textures"
FONT_DIR = Path(r"C:\Windows\Fonts")


def get_font(names, size):
    for n in names:
        p = FONT_DIR / n
        if p.exists():
            return ImageFont.truetype(str(p), size)
    return ImageFont.load_default()


# ---------------------------------------------------------------------------
# WAD3 reader (real CS 1.6 textures)
# ---------------------------------------------------------------------------
def read_wad_lump(wad_name: str, lump_names):
    return None, None
def _unused_read_wad_lump(wad_name: str, lump_names):
    wad_path = CS_CSTRIKE / wad_name
    if not wad_path.exists():
        return None, None
    data = wad_path.read_bytes()
    magic, numlumps, diroff = struct.unpack_from("<4sii", data, 0)
    if magic != b"WAD3":
        return None, None
    lumps = {}
    for i in range(numlumps):
        off = diroff + i * 32
        fpos, _ds, _sz, ltype, comp, _pad, lname = struct.unpack_from("<iiiBBH16s", data, off)
        if ltype == 0x43 and comp == 0:
            lumps[lname.split(b"\x00")[0].decode("latin1", "replace")] = fpos
    for ln in lump_names:
        match = ln if ln in lumps else next((k for k in lumps if k.lower() == ln.lower()), None)
        if match:
            fpos = lumps[match]
            _n, w, h, off0, _o1, _o2, off3 = struct.unpack_from("<16s6I", data, fpos)
            px = data[fpos + off0 : fpos + off0 + w * h]
            pal_off = fpos + off3 + max(1, w // 8) * max(1, h // 8) + 2
            pal = data[pal_off : pal_off + 768]
            if len(px) == w * h and len(pal) == 768:
                rgb = np.empty((h, w, 3), dtype=np.uint8)
                idx = np.frombuffer(px, dtype=np.uint8).reshape((h, w))
                pal_arr = np.frombuffer(pal, dtype=np.uint8).reshape((256, 3))
                rgb = pal_arr[idx]
                return Image.fromarray(rgb, mode="RGB"), f"{wad_name}:{match}"
    return None, None


# ---------------------------------------------------------------------------
# Seamless tiling & PBR map helpers
# ---------------------------------------------------------------------------
def make_tileable(arr: np.ndarray, blend_frac: float = 0.14) -> np.ndarray:
    """Wrap-blend edges softly to eliminate visible tiling seams."""
    h, w = arr.shape[:2]
    shifted = np.roll(np.roll(arr, h // 2, axis=0), w // 2, axis=1)
    by = max(4, int(h * blend_frac))
    bx = max(4, int(w * blend_frac))
    yy = np.linspace(0, 1, h, endpoint=False)
    xx = np.linspace(0, 1, w, endpoint=False)
    # 1 near center, 0 near border
    wy = np.minimum(yy / (by / h), (1.0 - yy) / (by / h))
    wx = np.minimum(xx / (bx / w), (1.0 - xx) / (bx / w))
    w2 = np.clip(np.outer(np.minimum(wy, 1.0), np.minimum(wx, 1.0)), 0.0, 1.0)
    w2 = w2 * w2 * (3.0 - 2.0 * w2)
    if arr.ndim == 3:
        w2 = w2[:, :, None]
    out = arr * w2 + shifted * (1.0 - w2)
    return out


def periodic_noise(h: int, w: int, grid_y: int, grid_x: int, seed: int) -> np.ndarray:
    """Smooth tileable bilinear value noise."""
    rng = np.random.default_rng(seed)
    base = rng.random((grid_y, grid_x), dtype=np.float32)
    img = Image.fromarray((base * 255).astype(np.uint8), mode="L")
    img = img.resize((w, h), Image.Resampling.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def fbm_tileable(h: int, w: int, seed: int, octaves=4, base_grid=8) -> np.ndarray:
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 1.0
    total = 0.0
    for i in range(octaves):
        g = base_grid * (2 ** i)
        acc += periodic_noise(h, w, min(h, g), min(w, g), seed + i * 31) * amp
        total += amp
        amp *= 0.5
    return acc / total


def sobel_normal(height: np.ndarray, strength: float = 2.4) -> Image.Image:
    """Build OpenGL tangent-space normal map from tiling heightfield [0..1]."""
    h = height.astype(np.float32)
    dx = (
        np.roll(h, -1, axis=1) * 2.0 + np.roll(np.roll(h, -1, axis=1), -1, axis=0) + np.roll(np.roll(h, -1, axis=1), 1, axis=0)
        - np.roll(h, 1, axis=1) * 2.0 - np.roll(np.roll(h, 1, axis=1), -1, axis=0) - np.roll(np.roll(h, 1, axis=1), 1, axis=0)
    ) * 0.25
    dy = (
        np.roll(h, -1, axis=0) * 2.0 + np.roll(np.roll(h, -1, axis=0), -1, axis=1) + np.roll(np.roll(h, -1, axis=0), 1, axis=1)
        - np.roll(h, 1, axis=0) * 2.0 - np.roll(np.roll(h, 1, axis=0), -1, axis=1) - np.roll(np.roll(h, 1, axis=0), 1, axis=1)
    ) * 0.25
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(h)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        (nx * inv_len * 0.5 + 0.5) * 255.0,
        (ny * inv_len * 0.5 + 0.5) * 255.0,
        (nz * inv_len * 0.5 + 0.5) * 255.0,
    ], axis=-1)
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), mode="RGB")


def save_rgb(arr: np.ndarray, name: str):
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB").save(TEX_DIR / name)


def save_gray(arr: np.ndarray, name: str):
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="L").save(TEX_DIR / name)


def gray_of(rgb: np.ndarray) -> np.ndarray:
    return (0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]) / 255.0


def build_pbr_suite():
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    sources = {}
    S = 512

    # 1. Desert stone / cinderblock wall (from cs_dust.wad)
    wad_img, src = read_wad_lump("cs_dust.wad", ["-0csSandWall", "SandWllWndw"])
    sources["wall_stone"] = src or "procedural"
    if wad_img is not None:
        base = np.asarray(wad_img.resize((S, S), Image.Resampling.LANCZOS), dtype=np.float32)
        base = make_tileable(base, 0.12)
    else:
        base = np.full((S, S, 3), [182, 160, 125], dtype=np.float32)
    n1 = fbm_tileable(S, S, 101, 4, 8)
    # Subtle cinderblock mortar grid
    yy, xx = np.mgrid[0:S, 0:S]
    row = yy // 64
    mortar_h = (yy % 64) < 3
    x_off = (row % 2) * 64
    mortar_v = ((xx + x_off) % 128) < 3
    mortar = (mortar_h | mortar_v).astype(np.float32)
    block_var = (np.sin(row * 12.7 + ((xx + x_off) // 128) * 37.3) * 0.5 + 0.5) * 18.0 - 9.0
    # Warm desert tint & balance contrast
    albedo = base * 0.62 + np.array([186.0, 164.0, 128.0], dtype=np.float32) * 0.38
    albedo += (n1[:, :, None] - 0.5) * 26.0 + block_var[:, :, None]
    albedo = albedo * (1.0 - mortar[:, :, None] * 0.34)
    # Dust darkening near bottom edge
    dust = np.linspace(0.0, 0.12, S, dtype=np.float32)[:, None, None]
    albedo = albedo * (1.0 - dust) + np.array([175.0, 145.0, 105.0]) * dust
    save_rgb(albedo, "wall_stone_albedo.png")
    h_wall = gray_of(np.clip(albedo, 0, 255)) * 0.55 + (1.0 - mortar) * 0.35 + n1 * 0.10
    sobel_normal(h_wall, 3.2).save(TEX_DIR / "wall_stone_normal.png")
    rough = (0.85 + 0.10 * (1.0 - n1) + mortar * 0.04) * 255.0
    save_gray(rough, "wall_stone_roughness.png")

    # 2. Concrete slab (from cs_dust.wad SandCCrete)
    wad_img, src = read_wad_lump("cs_dust.wad", ["SandCCrete"])
    sources["concrete"] = src or "procedural"
    if wad_img is not None:
        base = make_tileable(np.asarray(wad_img.resize((S, S), Image.Resampling.LANCZOS), dtype=np.float32), 0.15)
    else:
        base = np.full((S, S, 3), [145, 138, 124], dtype=np.float32)
    n2 = fbm_tileable(S, S, 202, 5, 8)
    n2_hi = fbm_tileable(S, S, 209, 3, 32)
    conc = base * 0.55 + np.array([150.0, 144.0, 132.0], dtype=np.float32) * 0.45
    conc += (n2[:, :, None] - 0.5) * 32.0 + (n2_hi[:, :, None] - 0.5) * 14.0
    # Subtle expansion joints
    joint = ((yy % 256) < 2) | ((xx % 256) < 2)
    conc[joint] *= 0.68
    # Draw hairline crack
    conc_img = Image.fromarray(np.clip(conc, 0, 255).astype(np.uint8))
    cd = ImageDraw.Draw(conc_img)
    pts = [(90, 20)]
    cx, cy = 90, 20
    rng_c = random.Random(42)
    for _ in range(18):
        cx += rng_c.randint(-14, 18)
        cy += rng_c.randint(14, 28)
        pts.append((cx, cy))
    cd.line(pts, fill=(78, 74, 68), width=2)
    conc = np.asarray(conc_img, dtype=np.float32)
    save_rgb(conc, "concrete_albedo.png")
    h_conc = n2 * 0.6 + n2_hi * 0.25 + (~joint).astype(np.float32) * 0.15
    sobel_normal(h_conc, 2.5).save(TEX_DIR / "concrete_normal.png")
    save_gray((0.84 + 0.11 * (1.0 - n2)) * 255.0, "concrete_roughness.png")

    # 3. Military crate wood (from cs_dust.wad SandCrtLrgSd)
    wad_img, src = read_wad_lump("cs_dust.wad", ["SandCrtLrgSd", "SandCrtSmSd"])
    sources["crate_wood"] = src or "procedural"
    if wad_img is not None:
        base = np.asarray(wad_img.resize((S, S), Image.Resampling.LANCZOS), dtype=np.float32)
    else:
        base = np.full((S, S, 3), [132, 108, 74], dtype=np.float32)
    n3 = fbm_tileable(S, S, 303, 4, 8)
    wood = base * 0.72 + np.array([118.0, 96.0, 62.0], dtype=np.float32) * 0.28 + (n3[:, :, None] - 0.5) * 20.0
    save_rgb(wood, "crate_wood_albedo.png")
    sobel_normal(gray_of(np.clip(wood, 0, 255)), 2.8).save(TEX_DIR / "crate_wood_normal.png")
    save_gray((0.82 + 0.12 * n3) * 255.0, "crate_wood_roughness.png")

    # 4. Weathered rusted painted metal (from cstrike.wad)
    wad_img, src = read_wad_lump("cstrike.wad", ["-0CSTRIKE_ME1PL", "-0CSTRIKE_ME2RI", "-0CSTRIKE_MJ2SG"])
    sources["metal_rust"] = src or "procedural"
    n4 = fbm_tileable(S, S, 404, 5, 6)
    n4_streak = fbm_tileable(S, S, 419, 3, 16)
    streaks = np.asarray(
        Image.fromarray((n4_streak * 255).astype(np.uint8)).resize((S, S // 6)).resize((S, S), Image.Resampling.BICUBIC),
        dtype=np.float32,
    ) / 255.0
    if wad_img is not None:
        base_m = make_tileable(np.asarray(wad_img.resize((S, S), Image.Resampling.LANCZOS), dtype=np.float32), 0.14)
        metal = base_m * 0.45 + np.array([94.0, 104.0, 108.0], dtype=np.float32) * 0.55
    else:
        metal = np.full((S, S, 3), [92, 100, 104], dtype=np.float32)
    rust_mask = np.clip((n4 * 0.65 + streaks * 0.35 - 0.48) * 3.4, 0.0, 1.0)
    rust_col = np.array([128.0, 68.0, 36.0], dtype=np.float32) + (n4[:, :, None] - 0.5) * 30.0
    metal = metal * (1.0 - rust_mask[:, :, None] * 0.78) + rust_col * (rust_mask[:, :, None] * 0.78)
    metal += (n4_streak[:, :, None] - 0.5) * 18.0
    save_rgb(metal, "metal_rust_albedo.png")
    sobel_normal(n4 * 0.55 + rust_mask * 0.45, 2.2).save(TEX_DIR / "metal_rust_normal.png")
    save_gray((0.46 + 0.32 * rust_mask + 0.08 * n4) * 255.0, "metal_rust_roughness.png")

    # 5. Corrugated rusted roof sheet
    n5 = fbm_tileable(S, S, 505, 4, 8)
    rib = (np.sin(xx * (TAU := math.pi * 2.0) * 16.0 / S) * 0.5 + 0.5)
    roof_base = np.array([106.0, 110.0, 112.0], dtype=np.float32)[None, None, :] * (0.78 + 0.34 * rib[:, :, None])
    rm = np.clip((n5 - 0.44) * 3.0, 0.0, 1.0)
    roof = roof_base * (1.0 - rm[:, :, None] * 0.72) + np.array([134.0, 66.0, 34.0]) * (rm[:, :, None] * 0.72)
    save_rgb(roof, "roof_corrugated_albedo.png")
    sobel_normal(rib * 0.72 + n5 * 0.28, 3.8).save(TEX_DIR / "roof_corrugated_normal.png")
    save_gray((0.48 + 0.30 * rm + 0.06 * n5) * 255.0, "roof_corrugated_roughness.png")
    sources["roof_corrugated"] = "procedural_pbr"

    # 6. Pegboard (dark industrial perforated panel)
    peg_col = np.full((S, S, 3), [44.0, 48.0, 50.0], dtype=np.float32) + (n4[:, :, None] - 0.5) * 14.0
    peg_h = np.ones((S, S), dtype=np.float32)
    gy = (yy % 24) - 12
    gx = (xx % 24) - 12
    holes = (gx * gx + gy * gy) < 18
    peg_col[holes] = [14.0, 15.0, 16.0]
    peg_h[holes] = 0.0
    save_rgb(peg_col, "pegboard_albedo.png")
    sobel_normal(peg_h, 4.0).save(TEX_DIR / "pegboard_normal.png")
    sources["pegboard"] = "procedural_pbr"

    # 7. Hazard yellow/black stripes (vacuum pad border)
    stripe = (((xx + yy) // 36) % 2) == 0
    haz = np.where(stripe[:, :, None], np.array([224.0, 174.0, 28.0]), np.array([34.0, 34.0, 32.0])).astype(np.float32)
    wear = np.clip((n4 - 0.52) * 2.4, 0.0, 0.55)
    haz = haz * (1.0 - wear[:, :, None]) + np.array([92.0, 82.0, 68.0]) * wear[:, :, None]
    save_rgb(haz, "hazard_stripe.png")

    # 8. Brushed gun steel
    n8 = fbm_tileable(S, S, 808, 4, 12)
    brush = periodic_noise(S, S, 16, S // 2, 811)
    gsteel = np.array([86.0, 90.0, 96.0], dtype=np.float32)[None, None, :] + (brush[:, :, None] - 0.5) * 26.0 + (n8[:, :, None] - 0.5) * 16.0
    save_rgb(gsteel, "gun_steel_albedo.png")
    sobel_normal(brush * 0.65 + n8 * 0.35, 1.4).save(TEX_DIR / "gun_steel_normal.png")
    save_gray((0.28 + 0.16 * n8) * 255.0, "gun_steel_roughness.png")

    # 9. AK-47 laminate wood
    grain = np.sin((yy * 0.18 + n3 * 9.0) * 1.4) * 0.5 + 0.5
    wak = np.array([128.0, 66.0, 30.0])[None, None, :] * (0.72 + 0.42 * grain[:, :, None]) + (n3[:, :, None] - 0.5) * 18.0
    save_rgb(wak, "wood_ak_albedo.png")
    sobel_normal(grain * 0.75 + n3 * 0.25, 2.0).save(TEX_DIR / "wood_ak_normal.png")

    # 10. CT tactical ripstop sleeve (dark navy-slate)
    rip_x = ((xx % 16) == 0).astype(np.float32)
    rip_y = ((yy % 16) == 0).astype(np.float32)
    rip = np.maximum(rip_x, rip_y)
    weave = ((xx + yy) % 4 < 2).astype(np.float32) * 0.5 + ((xx - yy) % 4 < 2).astype(np.float32) * 0.5
    n10 = fbm_tileable(S, S, 1010, 4, 8)
    sleeve = np.array([48.0, 58.0, 76.0])[None, None, :] * (0.85 + 0.24 * n10[:, :, None]) + (rip[:, :, None] * 10.0) + (weave[:, :, None] - 0.5) * 8.0
    save_rgb(sleeve, "ct_sleeve_albedo.png")
    sobel_normal(rip * 0.5 + weave * 0.3 + n10 * 0.2, 1.8).save(TEX_DIR / "ct_sleeve_normal.png")

    # 11. CT tactical glove (charcoal padded leather/kevlar)
    n11 = fbm_tileable(S, S, 1111, 4, 16)
    gtex = np.array([42.0, 44.0, 46.0])[None, None, :] + (n11[:, :, None] - 0.5) * 20.0 + (weave[:, :, None] - 0.5) * 10.0
    save_rgb(gtex, "ct_glove_albedo.png")
    sobel_normal(n11 * 0.65 + weave * 0.35, 2.2).save(TEX_DIR / "ct_glove_normal.png")

    # 12. Signage: CS-16 ARMORY (1024x256)
    _make_sign_armory()
    # 13. Signage: CS-16 SHOP roadside sign (512x512)
    _make_sign_road()
    # 14. Signage: LUCKY 777 marquee (512x256, strictly NO odds/percentages)
    _make_sign_lucky777()
    # 15. Slot reel strip (512x1024, 6 equal bands matching CS SYMBOLS)
    _make_slot_reel_strip()

    print("Generated PBR texture suite & signs in", TEX_DIR)
    for k, v in sources.items():
        print(f"  source[{k}] = {v}")


def _add_distress(img: Image.Image, strength: float = 0.22, seed: int = 77) -> Image.Image:
    w, h = img.size
    arr = np.asarray(img, dtype=np.float32)
    n = fbm_tileable(h, w, seed, 4, 8)
    yy, xx = np.mgrid[0:h, 0:w]
    edge = np.maximum(
        np.maximum(1.0 - xx / (w * 0.14), (xx - w * 0.86) / (w * 0.14)),
        np.maximum(1.0 - yy / (h * 0.18), (yy - h * 0.82) / (h * 0.18)),
    )
    edge = np.clip(edge, 0.0, 1.0)
    rust = np.clip(edge * 0.75 + (n - 0.55) * 1.6, 0.0, 1.0) * strength
    arr = arr * (1.0 - rust[:, :, None]) + np.array([112.0, 62.0, 32.0]) * rust[:, :, None]
    arr += (n[:, :, None] - 0.5) * 16.0
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB")


def _make_sign_armory():
    w, h = 1024, 256
    img = Image.new("RGB", (w, h), (222, 208, 174))
    d = ImageDraw.Draw(img)
    # Dark outer weathered frame
    d.rectangle([0, 0, w - 1, h - 1], outline=(58, 48, 38), width=16)
    d.rectangle([20, 20, w - 21, h - 21], outline=(104, 62, 34), width=5)
    # Corner rivets
    for rx, ry in [(36, 36), (w - 36, 36), (36, h - 36), (w - 36, h - 36)]:
        d.ellipse([rx - 7, ry - 7, rx + 7, ry + 7], fill=(70, 66, 62), outline=(36, 32, 28), width=2)
    f_big = get_font(["impact.ttf", "arialbd.ttf"], 112)
    f_sub = get_font(["bahnschrift.ttf", "arialbd.ttf"], 38)
    title = "CS-16 ARMORY"
    tb = d.textbbox((0, 0), title, font=f_big)
    tx = (w - (tb[2] - tb[0])) // 2
    d.text((tx + 4, 34), title, font=f_big, fill=(138, 118, 92))
    d.text((tx, 30), title, font=f_big, fill=(44, 38, 34))
    sub = "WEAPONS  *  AMMO  *  BUYBACK"
    sb = d.textbbox((0, 0), sub, font=f_sub)
    sx = (w - (sb[2] - sb[0])) // 2
    d.text((sx, 168), sub, font=f_sub, fill=(128, 44, 26))
    img = _add_distress(img, 0.28, 123)
    img.save(TEX_DIR / "sign_armory.png")


def _make_sign_road():
    w, h = 512, 512
    img = Image.new("RGB", (w, h), (220, 206, 172))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, h - 1], outline=(98, 42, 28), width=22)
    d.rectangle([28, 28, w - 29, h - 29], outline=(52, 46, 40), width=6)
    f1 = get_font(["impact.ttf", "arialbd.ttf"], 150)
    f2 = get_font(["impact.ttf", "arialbd.ttf"], 140)
    t1 = "CS-16"
    t2 = "SHOP"
    b1 = d.textbbox((0, 0), t1, font=f1)
    b2 = d.textbbox((0, 0), t2, font=f2)
    d.text(((w - (b1[2] - b1[0])) // 2, 74), t1, font=f1, fill=(140, 34, 24))
    d.text(((w - (b2[2] - b2[0])) // 2, 246), t2, font=f2, fill=(40, 36, 32))
    img = _add_distress(img, 0.30, 321)
    img.save(TEX_DIR / "sign_road_shop.png")


def _make_sign_lucky777():
    w, h = 512, 256
    img = Image.new("RGB", (w, h), (146, 26, 22))
    d = ImageDraw.Draw(img)
    d.rectangle([8, 8, w - 9, h - 9], fill=(236, 212, 148), outline=(196, 142, 34), width=12)
    d.rectangle([26, 26, w - 27, h - 27], fill=(138, 24, 20), outline=(242, 204, 88), width=5)
    # Decorative side stars (no odds/percentages)
    f_star = get_font(["arialbd.ttf"], 54)
    d.text((48, h // 2), "*", font=f_star, fill=(252, 214, 78), anchor="mm")
    d.text((w - 48, h // 2), "*", font=f_star, fill=(252, 214, 78), anchor="mm")
    f_big = get_font(["impact.ttf", "arialbd.ttf"], 82)
    txt = "LUCKY 777"
    d.text((w // 2 + 4, h // 2 + 4), txt, font=f_big, fill=(52, 10, 10), anchor="mm")
    d.text((w // 2, h // 2), txt, font=f_big, fill=(255, 220, 86), anchor="mm")
    img = _add_distress(img, 0.14, 777)
    img.save(TEX_DIR / "sign_lucky777.png")


def _make_slot_reel_strip():
    """6 vertical bands (top->bottom): 7, BAR, star, diamond, clover, cherry.
    Image is 256x1024 wrapped onto a ~0.19m wide x 0.183m-per-band drum (aspect ~1:1 per band),
    so horizontal pixel scale is 256/(1024/6) = 1.5x wider -> draw symbols 1.5x wider to appear crisp & square!
    """
    w, h = 256, 1024
    band_h = h / 6.0
    img = Image.new("RGB", (w, h), (242, 232, 204))
    d = ImageDraw.Draw(img)

    # Draw each symbol onto a square 256x256 canvas first, then resize cleanly into the band (corrects UV aspect 1:1!)
    f_7 = get_font(["impact.ttf", "arialbd.ttf"], 188)
    f_bar = get_font(["impact.ttf", "arialbd.ttf"], 108)

    for i in range(6):
        sq = Image.new("RGB", (256, 256), (242, 232, 204))
        sd = ImageDraw.Draw(sq)
        cx, cy = 128, 128
        sd.line([(0, 4), (256, 4)], fill=(120, 104, 78), width=6)
        sd.line([(0, 251), (256, 251)], fill=(120, 104, 78), width=6)

        if i == 0:  # Red 7
            sd.text((cx + 6, cy + 6), "7", font=f_7, fill=(60, 10, 10), anchor="mm")
            sd.text((cx, cy), "7", font=f_7, fill=(214, 28, 24), anchor="mm")
        elif i == 1:  # BAR
            sd.rounded_rectangle([24, cy - 68, 232, cy + 68], radius=16, fill=(28, 24, 22), outline=(204, 160, 42), width=8)
            sd.text((cx, cy), "BAR", font=f_bar, fill=(246, 206, 72), anchor="mm")
        elif i == 2:  # Amber 5-point Star
            pts = []
            for k in range(10):
                ang = -math.pi / 2 + k * math.pi / 5
                rad = 88 if k % 2 == 0 else 38
                pts.append((cx + math.cos(ang) * rad, cy + math.sin(ang) * rad))
            sd.polygon(pts, fill=(244, 168, 24), outline=(128, 72, 12))
        elif i == 3:  # Cyan Diamond
            pts = [(cx, cy - 86), (cx + 76, cy), (cx, cy + 86), (cx - 76, cy)]
            sd.polygon(pts, fill=(44, 184, 228), outline=(18, 72, 104))
            sd.polygon([(cx, cy - 48), (cx + 38, cy), (cx, cy + 48), (cx - 38, cy)], fill=(120, 226, 252))
        elif i == 4:  # Green Clover
            r = 34
            for ox, oy in [(0, -34), (-34, 10), (34, 10)]:
                sd.ellipse([cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r], fill=(38, 168, 66), outline=(18, 86, 30), width=5)
            sd.line([(cx, cy + 16), (cx + 10, cy + 84)], fill=(24, 118, 38), width=14)
        elif i == 5:  # Cherries
            sd.line([(cx - 42, cy + 26), (cx, cy - 68), (cx + 42, cy + 26)], fill=(42, 122, 34), width=11)
            sd.ellipse([cx - 82, cy - 10, cx - 2, cy + 68], fill=(208, 28, 42), outline=(92, 10, 18), width=5)
            sd.ellipse([cx + 2, cy - 10, cx + 82, cy + 68], fill=(208, 28, 42), outline=(92, 10, 18), width=5)
            sd.ellipse([cx - 62, cy + 6, cx - 40, cy + 28], fill=(255, 196, 196))
            sd.ellipse([cx + 22, cy + 6, cx + 44, cy + 28], fill=(255, 196, 196))

        y0 = int(round(i * band_h))
        y1 = int(round((i + 1) * band_h))
        band_img = sq.resize((w, max(1, y1 - y0)), Image.Resampling.LANCZOS)
        img.paste(band_img, (0, y0))

    img.save(TEX_DIR / "slot_reel_strip.png")


if __name__ == "__main__":
    build_pbr_suite()
