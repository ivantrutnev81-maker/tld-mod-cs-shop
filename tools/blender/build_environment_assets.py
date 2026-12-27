"""
Blender 5.3 builder for CS-16 Shop Mod environment assets:
  - cs_shop_building.glb   (kiosk + extended foundation + corrugated roof + lamps + counter + pegboard + sign + crates)
  - cs_road_sign.glb       (twin-post weathered roadside sign)
  - cs_vacuum_station.glb  (platform + hazard border + H-beam gantry + turbine motor + conduit + control box)
  - cs_vacuum_nozzle.glb   (corrugated accordion duct + flared suction funnel + cross screen + glow ring)
  - cs_slot_machine.glb    (retro casino cabinet + 3 rotating 3D drum reels Reel0/1/2 + LeverPivot + glass)
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Matrix, Vector
from blender_utils import (
    clear_scene,
    make_pbr_mat,
    finalize_bmesh,
    add_box,
    add_cyl,
    make_sign_plate,
    apply_transforms,
    export_glb,
)


def env_materials():
    return {
        "stone": make_pbr_mat("Mat_WallStone", "wall_stone_albedo.png", "wall_stone_normal.png", "wall_stone_roughness.png", metallic=0.0, roughness=0.90, normal_strength=1.25),
        "concrete": make_pbr_mat("Mat_Concrete", "concrete_albedo.png", "concrete_normal.png", "concrete_roughness.png", metallic=0.0, roughness=0.89, normal_strength=1.1),
        "crate": make_pbr_mat("Mat_CrateWood", "crate_wood_albedo.png", "crate_wood_normal.png", "crate_wood_roughness.png", metallic=0.0, roughness=0.87, normal_strength=1.15),
        "metal": make_pbr_mat("Mat_MetalRust", "metal_rust_albedo.png", "metal_rust_normal.png", "metal_rust_roughness.png", metallic=0.72, roughness=0.56, normal_strength=1.0),
        "dark_steel": make_pbr_mat("Mat_DarkSteel", "gun_steel_albedo.png", "gun_steel_normal.png", "gun_steel_roughness.png", base_color=(0.24, 0.25, 0.27, 1.0), metallic=0.80, roughness=0.45, normal_strength=0.6),
        "chrome": make_pbr_mat("Mat_Chrome", base_color=(0.82, 0.84, 0.86, 1.0), metallic=0.94, roughness=0.22),
        "roof": make_pbr_mat("Mat_RoofCorrugated", "roof_corrugated_albedo.png", "roof_corrugated_normal.png", "roof_corrugated_roughness.png", metallic=0.68, roughness=0.58, normal_strength=1.2),
        "pegboard": make_pbr_mat("Mat_Pegboard", "pegboard_albedo.png", "pegboard_normal.png", metallic=0.45, roughness=0.62, normal_strength=1.2),
        "hazard": make_pbr_mat("Mat_Hazard", "hazard_stripe.png", metallic=0.15, roughness=0.68),
        "sign_armory": make_pbr_mat("Mat_SignArmory", "sign_armory.png", metallic=0.12, roughness=0.58),
        "sign_road": make_pbr_mat("Mat_SignRoad", "sign_road_shop.png", metallic=0.15, roughness=0.60),
        "sign_lucky": make_pbr_mat("Mat_SignLucky", "sign_lucky777.png", metallic=0.05, roughness=0.35, emission_color=(0.95, 0.72, 0.28), emission_strength=0.35),
        "reel_strip": make_pbr_mat("Mat_ReelStrip", "slot_reel_strip.png", metallic=0.0, roughness=0.45),
        "casino_red": make_pbr_mat("Mat_CasinoRed", "metal_rust_albedo.png", "metal_rust_normal.png", "metal_rust_roughness.png", base_color=(0.56, 0.12, 0.10, 1.0), metallic=0.55, roughness=0.46, normal_strength=0.5),
        "casino_red_plain": make_pbr_mat("Mat_CasinoRedSolid", base_color=(0.50, 0.10, 0.09, 1.0), metallic=0.62, roughness=0.44),
        "wood_trim": make_pbr_mat("Mat_WoodTrim", "wood_ak_albedo.png", "wood_ak_normal.png", metallic=0.0, roughness=0.84, normal_strength=0.9),
        "lamp_glow": make_pbr_mat("LampGlowMat", base_color=(1.0, 0.92, 0.68, 1.0), metallic=0.0, roughness=0.25, emission_color=(1.0, 0.85, 0.45), emission_strength=4.5),
        "nozzle_ring": make_pbr_mat("NozzleRingMat", base_color=(0.25, 0.95, 0.35, 1.0), metallic=0.2, roughness=0.3, emission_color=(0.20, 0.92, 0.32), emission_strength=2.5),
        "btn_green": make_pbr_mat("Mat_BtnGreen", base_color=(0.14, 0.78, 0.24, 1.0), metallic=0.1, roughness=0.35, emission_color=(0.14, 0.75, 0.24), emission_strength=0.8),
        "btn_amber": make_pbr_mat("Mat_BtnAmber", base_color=(0.94, 0.66, 0.12, 1.0), metallic=0.1, roughness=0.35, emission_color=(0.92, 0.62, 0.12), emission_strength=0.7),
        "btn_red": make_pbr_mat("Mat_BtnRed", base_color=(0.86, 0.14, 0.12, 1.0), metallic=0.15, roughness=0.25),
        "ammo_olive": make_pbr_mat("Mat_AmmoOlive", base_color=(0.26, 0.30, 0.19, 1.0), metallic=0.45, roughness=0.58),
    }


def build_shop_building():
    """
    Blender frame: Front faces -Y (Godot +Z). Z=0 is ground, slab top is Z=0.18.
    Main kiosk centered at X=0, Y=0.20 (depth 3.8m, width 6.6m).
    Left slab wing X in [-5.6..-3.3] holds slot machine cleanly at X=-4.45.
    Right slab wing X in [+3.3..+5.9] holds vacuum station cleanly at X=+4.60.
    """
    clear_scene()
    m = env_materials()
    objs = []

    # 1. Extended concrete foundation slab + underground skirt + front ramp
    bm = bmesh.new()
    add_box(bm, (13.4, 5.8, 0.20), (0.45, -0.10, 0.08))        # Main deck top at Z=0.18 (room for casino left + vacuum right!)
    add_box(bm, (13.2, 5.6, 2.20), (0.45, -0.10, -1.10))       # Deep underground skirt
    # Front sloped access curb/ramp along front edge (Y=-3.0 to -3.6)
    ramp_v = [
        bm.verts.new((-3.4, -3.00, 0.00)),
        bm.verts.new((3.4, -3.00, 0.00)),
        bm.verts.new((3.4, -3.00, 0.18)),
        bm.verts.new((-3.4, -3.00, 0.18)),
        bm.verts.new((-3.4, -3.55, 0.00)),
        bm.verts.new((3.4, -3.55, 0.00)),
    ]
    bm.faces.new((ramp_v[0], ramp_v[1], ramp_v[2], ramp_v[3]))
    bm.faces.new((ramp_v[3], ramp_v[2], ramp_v[5], ramp_v[4]))
    bm.faces.new((ramp_v[0], ramp_v[4], ramp_v[5], ramp_v[1]))
    bm.faces.new((ramp_v[0], ramp_v[3], ramp_v[4]))
    bm.faces.new((ramp_v[1], ramp_v[5], ramp_v[2]))
    objs.append(finalize_bmesh("ShopFoundation", bm, m["concrete"], bevel_width=0.025, bevel_segs=1, uv_scale=0.38))

    # 2. Thick desert cinderblock walls (floor Z=0.18, roof line Z=3.05..3.45)
    bm = bmesh.new()
    # Back wall
    add_box(bm, (6.60, 0.34, 3.00), (0.0, 1.85, 1.68))
    # Left wall with framed recessed window cutout (built from 4 sections)
    add_box(bm, (0.34, 3.80, 1.35), (-3.13, 0.12, 0.855))      # Lower
    add_box(bm, (0.34, 3.80, 0.72), (-3.13, 0.12, 2.82))       # Upper
    add_box(bm, (0.34, 1.15, 0.96), (-3.13, 1.445, 2.01))      # Rear pier
    add_box(bm, (0.34, 1.45, 0.96), (-3.13, -1.055, 2.01))     # Front pier
    # Right wall with open side doorway bay
    add_box(bm, (0.34, 1.25, 3.00), (3.13, 1.395, 1.68))       # Rear section
    add_box(bm, (0.34, 1.45, 3.00), (3.13, -1.055, 1.68))      # Front section
    add_box(bm, (0.34, 1.10, 0.82), (3.13, 0.22, 2.77))        # Lintel
    # Front low knee wall under service bay + flank pilasters
    add_box(bm, (1.15, 0.34, 3.22), (-2.72, -1.62, 1.79))      # Left front pier
    add_box(bm, (1.15, 0.34, 3.22), (2.72, -1.62, 1.79))       # Right front pier
    add_box(bm, (4.30, 0.34, 0.96), (0.0, -1.62, 0.66))        # Knee wall under counter
    add_box(bm, (4.30, 0.34, 0.42), (0.0, -1.62, 3.19))        # Top lintel beam
    objs.append(finalize_bmesh("ShopWalls", bm, m["stone"], bevel_width=0.015, bevel_segs=1, uv_scale=0.52))

    # 3. Structural steel H-beams, window louvers, door frame, base plinth trim
    bm = bmesh.new()
    for px in (-3.22, 3.22):
        for py in (-1.70, 1.92):
            add_box(bm, (0.20, 0.20, 3.22), (px, py, 1.79))
            add_box(bm, (0.34, 0.34, 0.06), (px, py, 0.21))
    # Front counter opening side frames & sill beam
    add_box(bm, (0.14, 0.40, 2.02), (-2.14, -1.62, 1.98))
    add_box(bm, (0.14, 0.40, 2.02), (2.14, -1.62, 1.98))
    # Left window frame + louver slats
    add_box(bm, (0.42, 1.24, 0.08), (-3.13, 0.27, 1.54))
    add_box(bm, (0.42, 1.24, 0.08), (-3.13, 0.27, 2.48))
    for k in range(4):
        add_box(bm, (0.14, 1.18, 0.04), (-3.13, 0.27, 1.72 + k * 0.19), rot_euler=(0.0, 0.45, 0.0))
    # Side doorway frame
    add_box(bm, (0.42, 0.08, 2.18), (3.13, -0.32, 1.27))
    add_box(bm, (0.42, 0.08, 2.18), (3.13, 0.76, 1.27))
    # Rain gutter along rear eave
    add_box(bm, (7.30, 0.16, 0.12), (0.0, 2.66, 2.98))
    # Front overhang eave fascia beam
    add_box(bm, (7.35, 0.12, 0.18), (0.0, -2.55, 3.44))
    objs.append(finalize_bmesh("ShopSteelFrame", bm, m["metal"], bevel_width=0.01, bevel_segs=1, uv_scale=0.6))

    # 4. Exposed wooden rafters under the corrugated roof overhang
    bm = bmesh.new()
    slope_ang = -math.atan2(0.54, 5.20)  # Higher in front (-Y), slopes down toward back (+Y)
    for rx in (-3.25, -2.16, -1.08, 0.0, 1.08, 2.16, 3.25):
        add_box(bm, (0.11, 5.45, 0.15), (rx, 0.05, 3.24), rot_euler=(slope_ang, 0.0, 0.0))
    # Horizontal purlins
    for py in (-2.25, -0.75, 0.75, 2.25):
        pz = 3.31 - (py + 2.25) * (0.54 / 5.20)
        add_box(bm, (7.28, 0.09, 0.09), (0.0, py, pz))
    objs.append(finalize_bmesh("ShopRafters", bm, m["wood_trim"], bevel_width=0.008, uv_scale=0.8))

    # 5. Real corrugated wave-profile rusted sheet metal roof (28 ribs!)
    bm = bmesh.new()
    n_ribs = 28
    x0, x1 = -3.72, 3.72
    y0, y1 = -2.68, 2.68
    z_front, z_back = 3.60, 3.04
    segs_x = n_ribs * 2
    thick = 0.035
    top_f, top_b, bot_f, bot_b = [], [], [], []
    for i in range(segs_x + 1):
        t = i / segs_x
        x = x0 + (x1 - x0) * t
        wave = math.sin(t * n_ribs * math.tau) * 0.045
        top_f.append(bm.verts.new((x, y0, z_front + wave + thick)))
        top_b.append(bm.verts.new((x, y1, z_back + wave + thick)))
        bot_f.append(bm.verts.new((x, y0, z_front + wave)))
        bot_b.append(bm.verts.new((x, y1, z_back + wave)))
    for i in range(segs_x):
        bm.faces.new((top_f[i], top_f[i + 1], top_b[i + 1], top_b[i]))
        bm.faces.new((bot_b[i], bot_b[i + 1], bot_f[i + 1], bot_f[i]))
        bm.faces.new((bot_f[i], bot_f[i + 1], top_f[i + 1], top_f[i]))
        bm.faces.new((top_b[i], top_b[i + 1], bot_b[i + 1], bot_b[i]))
    bm.faces.new((bot_f[0], top_f[0], top_b[0], bot_b[0]))
    bm.faces.new((top_f[-1], bot_f[-1], bot_b[-1], top_b[-1]))
    objs.append(finalize_bmesh("ShopRoofCorrugated", bm, m["roof"], uv_scale=0.55, smooth_angle_deg=45.0))

    # 6. Overhead 3D framed CS-16 ARMORY lightbox sign on twin steel brackets
    bm = bmesh.new()
    # Twin roof struts
    for sx in (-1.45, 1.45):
        add_box(bm, (0.10, 0.10, 0.56), (sx, -2.02, 3.74))
        add_box(bm, (0.10, 0.55, 0.08), (sx, -1.78, 3.56), rot_euler=(-0.38, 0.0, 0.0))
    # Sign cabinet frame (4.0m x 0.96m x 0.18m)
    add_box(bm, (4.06, 0.18, 0.98), (0.0, -2.06, 4.30))
    # Outer bezel trim bars
    add_box(bm, (4.16, 0.22, 0.08), (0.0, -2.08, 4.78))
    add_box(bm, (4.16, 0.22, 0.08), (0.0, -2.08, 3.82))
    add_box(bm, (0.08, 0.22, 1.02), (-2.04, -2.08, 4.30))
    add_box(bm, (0.08, 0.22, 1.02), (2.04, -2.08, 4.30))
    objs.append(finalize_bmesh("ShopSignFrame", bm, m["metal"], bevel_width=0.01, uv_scale=0.7))
    objs.append(make_sign_plate("ShopSignFace", 3.92, 0.86, m["sign_armory"], center=(0.0, -2.165, 4.30), facing_neg_y=True))

    # 7. Two hanging industrial shade lamps under the front overhang
    bm_shade = bmesh.new()
    bm_bulb = bmesh.new()
    for lx in (-1.55, 1.55):
        add_cyl(bm_shade, 0.025, 0.025, 0.34, 12, (lx, -2.15, 3.26))
        add_cyl(bm_shade, 0.24, 0.06, 0.16, 18, (lx, -2.15, 3.04))
        add_cyl(bm_bulb, 0.06, 0.06, 0.08, 14, (lx, -2.15, 2.95))
    objs.append(finalize_bmesh("ShopLampsShade", bm_shade, m["dark_steel"], uv_scale=1.0))
    objs.append(finalize_bmesh("ShopLampsGlow", bm_bulb, m["lamp_glow"], uv_scale=1.0))

    # 8. Detailed riveted sales counter (metal body + wood/steel countertop + rear shelf + ammo box + register)
    bm_cnt = bmesh.new()
    # Base body & recessed front panels
    add_box(bm_cnt, (4.34, 0.84, 0.90), (0.0, -1.62, 0.63))
    for rx in (-2.05, -0.70, 0.70, 2.05):
        add_box(bm_cnt, (0.08, 0.90, 0.92), (rx, -1.62, 0.64))
    # Rear interior storage shelf
    add_box(bm_cnt, (4.10, 0.56, 0.05), (0.0, -1.32, 0.52))
    objs.append(finalize_bmesh("ShopCounterBody", bm_cnt, m["metal"], bevel_width=0.012, uv_scale=0.65))

    bm_top = bmesh.new()
    add_box(bm_top, (4.54, 1.06, 0.09), (0.0, -1.62, 1.13))
    objs.append(finalize_bmesh("ShopCounterTop", bm_top, m["dark_steel"], bevel_width=0.016, bevel_segs=2, uv_scale=0.6))

    # Olive metal ammo refill crate sitting cleanly on right end of counter (X=+1.78)
    bm_ammo = bmesh.new()
    add_box(bm_ammo, (0.44, 0.28, 0.26), (1.78, -1.62, 1.305))
    add_box(bm_ammo, (0.47, 0.30, 0.05), (1.78, -1.62, 1.44))
    add_box(bm_ammo, (0.14, 0.04, 0.04), (1.78, -1.62, 1.48))
    objs.append(finalize_bmesh("ShopAmmoCrate", bm_ammo, m["ammo_olive"], bevel_width=0.01, uv_scale=1.5))

    # Small retro cash register on counter (X=+1.12, Y=-1.52)
    bm_reg = bmesh.new()
    add_box(bm_reg, (0.38, 0.34, 0.14), (1.12, -1.52, 1.245))
    add_box(bm_reg, (0.34, 0.22, 0.20), (1.12, -1.46, 1.40), rot_euler=(-0.35, 0.0, 0.0))
    add_box(bm_reg, (0.22, 0.10, 0.09), (1.12, -1.40, 1.54))
    objs.append(finalize_bmesh("ShopCashRegister", bm_reg, m["dark_steel"], bevel_width=0.008, uv_scale=1.5))

    # 9. Back wall perforated pegboard weapon display panel + steel frame + hooks
    bm_peg = bmesh.new()
    add_box(bm_peg, (5.70, 0.05, 1.52), (0.0, 1.65, 2.02))
    objs.append(finalize_bmesh("ShopPegboard", bm_peg, m["pegboard"], bevel_width=0.005, uv_scale=1.35))

    bm_pf = bmesh.new()
    add_box(bm_pf, (5.82, 0.10, 0.08), (0.0, 1.63, 2.80))
    add_box(bm_pf, (5.82, 0.10, 0.08), (0.0, 1.63, 1.24))
    add_box(bm_pf, (0.08, 0.10, 1.62), (-2.88, 1.63, 2.02))
    add_box(bm_pf, (0.08, 0.10, 1.62), (2.88, 1.63, 2.02))
    # 7 pairs of steel weapon rack hooks
    for i in range(7):
        hx = -2.40 + i * 0.80
        for dx in (-0.18, 0.18):
            add_box(bm_pf, (0.025, 0.18, 0.025), (hx + dx, 1.56, 1.98))
            add_box(bm_pf, (0.025, 0.025, 0.07), (hx + dx, 1.48, 2.01))
    objs.append(finalize_bmesh("ShopPegboardFrame", bm_pf, m["dark_steel"], bevel_width=0.004, uv_scale=1.0))

    # 10. Beveled wooden military supply crates stacked neatly on corners (clear of casino/vacuum!)
    bm_cr = bmesh.new()
    def make_crate(cx, cy, cz, sz, rot_z=0.0):
        add_box(bm_cr, (sz, sz, sz), (cx, cy, cz), rot_euler=(0, 0, rot_z))
        # Outer raised trim slats
        t = sz * 0.10
        off = sz * 0.50
        for s in (-off + t * 0.5, off - t * 0.5):
            add_box(bm_cr, (sz + 0.03, sz + 0.03, t), (cx, cy, cz + s), rot_euler=(0, 0, rot_z))
    make_crate(-3.72, 1.25, 0.56, 0.76, 0.12)
    make_crate(-3.74, 1.24, 1.22, 0.56, -0.20)
    make_crate(3.55, 1.95, 0.52, 0.68, -0.15)
    objs.append(finalize_bmesh("ShopCrates", bm_cr, m["crate"], bevel_width=0.012, uv_scale=0.9))

    apply_transforms(objs)
    export_glb(objs, "cs_shop_building.glb")


def build_road_sign():
    clear_scene()
    m = env_materials()
    objs = []

    bm_base = bmesh.new()
    add_box(bm_base, (0.48, 0.48, 0.90), (-0.52, 0.0, 0.10))
    add_box(bm_base, (0.48, 0.48, 0.90), (0.52, 0.0, 0.10))
    objs.append(finalize_bmesh("SignFootings", bm_base, m["concrete"], bevel_width=0.02, uv_scale=0.8))

    bm_st = bmesh.new()
    for sx in (-0.52, 0.52):
        add_box(bm_st, (0.11, 0.11, 3.35), (sx, 0.0, 1.88))
    add_box(bm_st, (1.28, 0.08, 0.08), (0.0, 0.0, 2.38))
    add_box(bm_st, (1.28, 0.08, 0.08), (0.0, 0.0, 3.45))
    # Framed billboard cabinet
    add_box(bm_st, (1.58, 0.16, 1.58), (0.0, 0.0, 2.96))
    objs.append(finalize_bmesh("SignFrame", bm_st, m["metal"], bevel_width=0.012, uv_scale=0.8))

    # Double-sided sign faces
    objs.append(make_sign_plate("SignFront", 1.44, 1.44, m["sign_road"], center=(0.0, -0.088, 2.96), facing_neg_y=True))
    objs.append(make_sign_plate("SignBack", 1.44, 1.44, m["sign_road"], center=(0.0, 0.088, 2.96), facing_neg_y=False))

    apply_transforms(objs)
    export_glb(objs, "cs_road_sign.glb")


def build_vacuum_station():
    """Static gantry + hazard receiving pad + turbine motor + conduit + control box."""
    clear_scene()
    m = env_materials()
    objs = []

    # Hazard striped beveled border frame (1.76m x 1.76m)
    bm_h = bmesh.new()
    add_box(bm_h, (1.78, 0.18, 0.12), (0.0, -0.80, 0.06))
    add_box(bm_h, (1.78, 0.18, 0.12), (0.0, 0.80, 0.06))
    add_box(bm_h, (0.18, 1.44, 0.12), (-0.80, 0.0, 0.06))
    add_box(bm_h, (0.18, 1.44, 0.12), (0.80, 0.0, 0.06))
    objs.append(finalize_bmesh("VacuumPadHazard", bm_h, m["hazard"], bevel_width=0.015, uv_scale=0.9))

    # Inner recessed scale plate & slatted grate
    bm_p = bmesh.new()
    add_box(bm_p, (1.42, 1.42, 0.07), (0.0, 0.0, 0.035))
    for k in range(-4, 5):
        add_box(bm_p, (1.36, 0.05, 0.025), (0.0, k * 0.15, 0.08))
    objs.append(finalize_bmesh("VacuumPadGrate", bm_p, m["dark_steel"], bevel_width=0.005, uv_scale=0.8))

    # Heavy bolted steel portal gantry (H-beams + gussets)
    bm_g = bmesh.new()
    for sx in (-1.02, 1.02):
        add_box(bm_g, (0.18, 0.18, 3.12), (sx, 0.0, 1.56))
        add_box(bm_g, (0.36, 0.42, 0.07), (sx, 0.0, 0.035))
        # Gusset diagonal braces (connecting vertical leg inward up to top crossbeam)
        ang = 0.78 if sx < 0 else -0.78
        add_box(bm_g, (0.11, 0.11, 0.78), (sx * 0.76, 0.0, 2.80), rot_euler=(0.0, ang, 0.0))
    # Top portal crossbeam
    add_box(bm_g, (2.36, 0.28, 0.22), (0.0, 0.0, 3.08))
    # Side power conduit pipe running down right leg to control box
    add_cyl(bm_g, 0.032, 0.032, 1.85, 12, (1.18, 0.08, 2.28))
    add_cyl(bm_g, 0.032, 0.032, 0.85, 12, (0.76, 0.08, 3.28), rot_euler=(0.0, math.pi * 0.5, 0.0))
    objs.append(finalize_bmesh("VacuumGantry", bm_g, m["metal"], bevel_width=0.012, uv_scale=0.65))

    # Top cylindrical industrial turbine motor with cooling fins & mounting feet
    bm_m = bmesh.new()
    add_cyl(bm_m, 0.30, 0.30, 0.92, 24, (0.0, 0.0, 3.48), rot_euler=(0.0, math.pi * 0.5, 0.0))
    for i in range(-4, 5):
        add_cyl(bm_m, 0.335, 0.335, 0.03, 24, (i * 0.09, 0.0, 3.48), rot_euler=(0.0, math.pi * 0.5, 0.0))
    add_box(bm_m, (0.76, 0.42, 0.12), (0.0, 0.0, 3.24))
    # Center collar descending under beam
    add_cyl(bm_m, 0.27, 0.27, 0.42, 20, (0.0, 0.0, 2.86))
    objs.append(finalize_bmesh("VacuumTurbine", bm_m, m["dark_steel"], bevel_width=0.008, uv_scale=0.8))

    # Industrial control box on right leg + 3D buttons
    bm_c = bmesh.new()
    add_box(bm_c, (0.38, 0.28, 0.62), (1.18, -0.14, 1.32))
    add_box(bm_c, (0.40, 0.04, 0.64), (1.18, -0.28, 1.32))
    objs.append(finalize_bmesh("VacuumControlBox", bm_c, m["metal"], bevel_width=0.01, uv_scale=1.0))

    bm_bg = bmesh.new()
    add_cyl(bm_bg, 0.048, 0.048, 0.05, 16, (1.18, -0.32, 1.44), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("VacuumBtnGreen", bm_bg, m["btn_green"], uv_scale=1.0))

    bm_br = bmesh.new()
    add_cyl(bm_br, 0.036, 0.036, 0.04, 16, (1.18, -0.31, 1.24), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("VacuumBtnRed", bm_br, m["btn_red"], uv_scale=1.0))

    apply_transforms(objs)
    export_glb(objs, "cs_vacuum_station.glb")


def build_vacuum_nozzle():
    """Movable accordion duct + flared steel suction bell + glowing ring (origin at nozzle mouth Z=0)."""
    clear_scene()
    m = env_materials()
    objs = []

    # Accordion corrugated flexible duct hose (Z=0.35..1.55)
    bm_d = bmesh.new()
    rings = 14
    for i in range(rings):
        z0 = 0.36 + i * 0.085
        r_lo = 0.22 if i % 2 == 0 else 0.26
        r_hi = 0.26 if i % 2 == 0 else 0.22
        add_cyl(bm_d, r_lo, r_hi, 0.09, 22, (0.0, 0.0, z0))
    objs.append(finalize_bmesh("VacuumAccordion", bm_d, m["dark_steel"], uv_scale=1.2, smooth_angle_deg=45.0))

    # Flared rusted metal suction funnel bell
    bm_f = bmesh.new()
    add_cyl(bm_f, 0.56, 0.27, 0.34, 28, (0.0, 0.0, 0.17))
    # Protective cross-wire grate inside mouth
    add_box(bm_f, (0.98, 0.03, 0.03), (0.0, 0.0, 0.06))
    add_box(bm_f, (0.03, 0.98, 0.03), (0.0, 0.0, 0.06))
    objs.append(finalize_bmesh("VacuumFunnel", bm_f, m["metal"], bevel_width=0.008, uv_scale=0.9))

    # Glowing ring around nozzle collar (named NozzleRingMat for Godot glow switching)
    bm_r = bmesh.new()
    add_cyl(bm_r, 0.30, 0.30, 0.055, 28, (0.0, 0.0, 0.345))
    objs.append(finalize_bmesh("VacuumGlowRing", bm_r, m["nozzle_ring"], uv_scale=1.0))

    apply_transforms(objs)
    export_glb(objs, "cs_vacuum_nozzle.glb")


def build_slot_machine():
    """
    Retro casino slot cabinet (0.86m W x 0.76m D x 1.88m H), front faces Blender -Y (Godot +Z).
    Includes separate named child meshes for animation:
      - Reel0, Reel1, Reel2 (3D drum cylinders mapped to 6-band slot_reel_strip.png)
      - LeverPivot (chrome pull arm + red ball knob pivoted at shoulder axle)
    """
    clear_scene()
    m = env_materials()
    objs = []

    # Underground plinth skirt for standalone roadside placement on desert slopes
    bm_sk = bmesh.new()
    add_box(bm_sk, (0.98, 0.88, 1.80), (0.0, 0.0, -0.90))
    objs.append(finalize_bmesh("SlotSkirt", bm_sk, m["concrete"], bevel_width=0.02, uv_scale=0.8))

    # Main painted red steel cabinet body
    bm_cab = bmesh.new()
    add_box(bm_cab, (0.84, 0.72, 1.56), (0.0, 0.04, 0.82))      # Core body
    add_box(bm_cab, (0.86, 0.56, 0.38), (0.0, 0.08, 1.72))      # Upper marquee housing
    # Protruding angled button console shelf
    add_box(bm_cab, (0.82, 0.30, 0.14), (0.0, -0.34, 0.88), rot_euler=(0.30, 0.0, 0.0))
    # Lower coin tray recess frame
    add_box(bm_cab, (0.58, 0.18, 0.12), (0.0, -0.36, 0.24))
    objs.append(finalize_bmesh("SlotCabinet", bm_cab, m["casino_red_plain"], bevel_width=0.018, bevel_segs=2, uv_scale=0.85))

    # Brushed chrome side trim rails, base plinth, window bezel, coin tray lip
    bm_ch = bmesh.new()
    for sx in (-0.435, 0.435):
        add_box(bm_ch, (0.045, 0.75, 1.58), (sx, 0.04, 0.83))
        add_box(bm_ch, (0.05, 0.58, 0.39), (sx, 0.08, 1.72))
    # Top & bottom chrome caps
    add_box(bm_ch, (0.90, 0.60, 0.05), (0.0, 0.08, 1.92))
    add_box(bm_ch, (0.90, 0.78, 0.08), (0.0, 0.03, 0.04))
    # Reel window bezel frame (surrounding Y=-0.32, Z=1.24)
    add_box(bm_ch, (0.76, 0.08, 0.05), (0.0, -0.34, 1.44))
    add_box(bm_ch, (0.76, 0.08, 0.05), (0.0, -0.34, 1.04))
    add_box(bm_ch, (0.05, 0.08, 0.44), (-0.36, -0.34, 1.24))
    add_box(bm_ch, (0.05, 0.08, 0.44), (0.36, -0.34, 1.24))
    # Vertical chrome reel dividers
    add_box(bm_ch, (0.025, 0.08, 0.38), (-0.115, -0.33, 1.24))
    add_box(bm_ch, (0.025, 0.08, 0.38), (0.115, -0.33, 1.24))
    # Coin tray metal cup
    add_box(bm_ch, (0.52, 0.20, 0.03), (0.0, -0.38, 0.19))
    add_box(bm_ch, (0.52, 0.03, 0.10), (0.0, -0.47, 0.23))
    # Lever mounting hub on right side
    add_cyl(bm_ch, 0.095, 0.085, 0.09, 20, (0.48, 0.02, 1.06), rot_euler=(0.0, math.pi * 0.5, 0.0))
    objs.append(finalize_bmesh("SlotChromeTrim", bm_ch, m["chrome"], bevel_width=0.008, bevel_segs=2, uv_scale=1.0))

    # Top glowing marquee face: LUCKY 777 (no odds/percentages)
    objs.append(make_sign_plate("SlotMarqueeFace", 0.78, 0.31, m["sign_lucky"], center=(0.0, -0.206, 1.72), facing_neg_y=True))

    # Console 3D beveled buttons (Amber Bet button left, Green Spin button right)
    bm_bet = bmesh.new()
    add_box(bm_bet, (0.16, 0.12, 0.06), (-0.21, -0.36, 0.96), rot_euler=(0.30, 0.0, 0.0))
    objs.append(finalize_bmesh("SlotBtnBet", bm_bet, m["btn_amber"], bevel_width=0.01, uv_scale=1.0))

    bm_spin = bmesh.new()
    add_box(bm_spin, (0.20, 0.12, 0.06), (0.19, -0.36, 0.96), rot_euler=(0.30, 0.0, 0.0))
    objs.append(finalize_bmesh("SlotBtnSpin", bm_spin, m["btn_green"], bevel_width=0.01, uv_scale=1.0))

    # 3 real 3D cylindrical reel drums (centered at X = -0.23, 0.0, +0.23, Y = -0.18, Z = 1.24)
    # Exact cylindrical UVs wrapping 6 equal bands around X-axis so band 0 ('7') faces -Y at rot_x=0!
    segs = 24
    radius = 0.175
    drum_w = 0.19
    for idx, rx in enumerate((-0.23, 0.0, 0.23)):
        bm_r = bmesh.new()
        uv = bm_r.loops.layers.uv.verify()
        ring_l, ring_r = [], []
        for s in range(segs + 1):
            ang = (s / segs) * math.tau
            # Band 0 center faces -Y at angle 0: y = -cos(ang)*r, z = sin(ang)*r
            yy = -math.cos(ang) * radius
            zz = math.sin(ang) * radius
            ring_l.append(bm_r.verts.new((-drum_w * 0.5, yy, zz)))
            ring_r.append(bm_r.verts.new((drum_w * 0.5, yy, zz)))
        for s in range(segs):
            f = bm_r.faces.new((ring_l[s], ring_r[s], ring_r[s + 1], ring_l[s + 1]))
            # Map v so band 0 ('7') is centered at s=0 (front -Y) and reads right-side-up as Z increases!
            v0 = ((s / segs) - (0.5 / 6.0))
            v1 = (((s + 1) / segs) - (0.5 / 6.0))
            # Band 0 is at TOP of image (v=0.833..1.0); at s=0 (front), higher Z (+s) should go UP toward v=1.0
            coords = [(0.0, 1.0 - (v0 % 1.0)), (1.0, 1.0 - (v0 % 1.0)), (1.0, 1.0 - (v1 % 1.0)), (0.0, 1.0 - (v1 % 1.0))]
            # Keep strip continuous across wrap boundary (avoid UV seam jump)
            if v0 < 0.0 and v1 > 0.0:
                coords = [(0.0, 1.0 - v0), (1.0, 1.0 - v0), (1.0, 1.0 - v1), (0.0, 1.0 - v1)]
            else:
                coords = [(0.0, 1.0 + v0 - (1.0 / 6.0)), (1.0, 1.0 + v0 - (1.0 / 6.0)), (1.0, 1.0 + v1 - (1.0 / 6.0)), (0.0, 1.0 + v1 - (1.0 / 6.0))]
            for loop, c in zip(f.loops, coords):
                loop[uv].uv = c
        reel_obj = finalize_bmesh(f"Reel{idx}", bm_r, m["reel_strip"], auto_uv=False, smooth_angle_deg=60.0)
        reel_obj.location = (rx, -0.18, 1.24)
        objs.append(reel_obj)

    # Parent lever parts under LeverPivot empty at exact shoulder axle (local offset 0,0,0!)
    pivot = bpy.data.objects.new("LeverPivot", None)
    pivot.location = (0.52, 0.02, 1.06)
    bpy.context.collection.objects.link(pivot)

    bm_la = bmesh.new()
    add_cyl(bm_la, 0.022, 0.018, 0.56, 16, (0.0, -0.02, 0.28), rot_euler=(-0.10, 0.0, 0.0))
    lever_arm = finalize_bmesh("LeverArm", bm_la, m["chrome"], uv_scale=1.0)
    lever_arm.location = (0.0, 0.0, 0.0)
    lever_arm.parent = pivot

    bm_lb = bmesh.new()
    bmesh.ops.create_uvsphere(bm_lb, u_segments=20, v_segments=12, radius=0.068, matrix=Matrix.Translation((0.0, -0.048, 0.56)))
    lever_ball = finalize_bmesh("LeverBall", bm_lb, m["btn_red"], uv_scale=1.0, smooth_angle_deg=65.0)
    lever_ball.location = (0.0, 0.0, 0.0)
    lever_ball.parent = pivot

    apply_transforms(objs + [lever_arm, lever_ball])
    export_glb(objs + [pivot, lever_arm, lever_ball], "cs_slot_machine.glb")


if __name__ == "__main__":
    build_shop_building()
    build_road_sign()
    build_vacuum_station()
    build_vacuum_nozzle()
    build_slot_machine()
    print("=== ALL ENVIRONMENT GLBS BUILT ===")
