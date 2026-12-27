"""
Blender 5.3 builder for detailed CS-16 Shop Mod weapons + CT first-person arm viewmodels:
  Weapons (barrel along Blender +Y -> Godot -Z, up +Z -> Godot +Y, grip center at origin):
    - deagle.glb
    - ak47.glb
    - m4a1.glb
    - mp5.glb
    - m3.glb
    - awp.glb
    - knife.glb
  CT Viewmodel Hands (separate LeftArm, RightArm objects wrapping weapons):
    - viewmodel_hands_pistol.glb
    - viewmodel_hands_rifle.glb
    - viewmodel_hands_knife.glb
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Euler, Matrix, Vector
from blender_utils import (
    clear_scene,
    make_pbr_mat,
    finalize_bmesh,
    add_box,
    add_cyl,
    apply_transforms,
    export_glb,
)


def gun_mats():
    return {
        "steel": make_pbr_mat("GunSteel", "gun_steel_albedo.png", "gun_steel_normal.png", "gun_steel_roughness.png", base_color=(0.32, 0.34, 0.36, 1.0), metallic=0.86, roughness=0.35, normal_strength=0.6),
        "chrome": make_pbr_mat("GunChrome", "gun_steel_albedo.png", "gun_steel_normal.png", base_color=(0.66, 0.68, 0.70, 1.0), metallic=0.92, roughness=0.28, normal_strength=0.35),
        "polymer": make_pbr_mat("GunPolymer", base_color=(0.11, 0.12, 0.13, 1.0), metallic=0.05, roughness=0.78),
        "rubber": make_pbr_mat("GunRubber", base_color=(0.08, 0.08, 0.09, 1.0), metallic=0.0, roughness=0.86),
        "wood": make_pbr_mat("GunWood", "wood_ak_albedo.png", "wood_ak_normal.png", metallic=0.0, roughness=0.82, normal_strength=0.9),
        "olive": make_pbr_mat("GunOlive", base_color=(0.11, 0.16, 0.08, 1.0), metallic=0.06, roughness=0.78),
        "blade": make_pbr_mat("KnifeBlade", "gun_steel_albedo.png", "gun_steel_normal.png", base_color=(0.72, 0.74, 0.76, 1.0), metallic=0.94, roughness=0.24, normal_strength=0.3),
        "lens": make_pbr_mat("ScopeLens", base_color=(0.06, 0.18, 0.28, 1.0), metallic=0.90, roughness=0.10),
        "sleeve": make_pbr_mat("CT_Sleeve", "ct_sleeve_albedo.png", "ct_sleeve_normal.png", metallic=0.0, roughness=0.90, normal_strength=1.1),
        "glove": make_pbr_mat("CT_Glove", "ct_glove_albedo.png", "ct_glove_normal.png", metallic=0.0, roughness=0.82, normal_strength=1.2),
        "skin": make_pbr_mat("CT_Skin", base_color=(0.74, 0.56, 0.44, 1.0), metallic=0.0, roughness=0.76),
    }


def _export_weapon(objs, filename: str):
    apply_transforms(objs)
    export_glb(objs, filename)


# ---------------------------------------------------------------------------
# 1. DESERT EAGLE (length ~0.28m)
# ---------------------------------------------------------------------------
def build_deagle():
    clear_scene()
    m = gun_mats()
    objs = []

    # Iconic chunky chrome triangular-top slide & barrel
    bm = bmesh.new()
    add_box(bm, (0.044, 0.046, 0.225), (0.0, 0.070, 0.076), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Wait: use (X width, Y length, Z height) cleanly without rotating!
    bm.clear()
    # Main slide & barrel block
    add_box(bm, (0.040, 0.215, 0.044), (0.0, 0.072, 0.072))
    # Iconic sloped front barrel hood
    add_box(bm, (0.036, 0.095, 0.028), (0.0, 0.132, 0.092))
    # Top sighting rib
    add_box(bm, (0.018, 0.212, 0.008), (0.0, 0.074, 0.098))
    # Slide rear serration ribs
    for k in range(5):
        add_box(bm, (0.044, 0.005, 0.032), (0.0, -0.024 + k * 0.010, 0.072))
    # Side barrel lightening slots / flutes (raised trim)
    add_box(bm, (0.042, 0.068, 0.009), (0.0, 0.145, 0.076))
    # Frame lower rail
    add_box(bm, (0.036, 0.165, 0.024), (0.0, 0.062, 0.042))
    # Trigger guard + trigger
    add_box(bm, (0.018, 0.056, 0.007), (0.0, 0.062, 0.008))
    add_box(bm, (0.018, 0.008, 0.030), (0.0, 0.088, 0.022))
    add_box(bm, (0.012, 0.008, 0.022), (0.0, 0.056, 0.026), rot_euler=(-0.35, 0.0, 0.0))
    # Front & rear combat sights
    add_box(bm, (0.008, 0.014, 0.014), (0.0, 0.172, 0.105))
    add_box(bm, (0.022, 0.014, 0.013), (0.0, -0.026, 0.104))
    # Hammer spur
    add_box(bm, (0.012, 0.022, 0.024), (0.0, -0.042, 0.074), rot_euler=(0.45, 0.0, 0.0))
    # Bore muzzle hole cap
    add_cyl(bm, 0.009, 0.009, 0.010, 12, (0.0, 0.181, 0.076), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("DeagleSteel", bm, m["chrome"], bevel_width=0.0025, uv_scale=3.0))

    # Ergonomic angled black rubber grip + magazine base
    bm_g = bmesh.new()
    add_box(bm_g, (0.038, 0.056, 0.122), (0.0, -0.004, -0.012), rot_euler=(-0.24, 0.0, 0.0))
    add_box(bm_g, (0.042, 0.062, 0.016), (0.0, -0.019, -0.072), rot_euler=(-0.24, 0.0, 0.0))
    objs.append(finalize_bmesh("DeagleGrip", bm_g, m["rubber"], bevel_width=0.004, uv_scale=4.0))

    _export_weapon(objs, "deagle.glb")


# ---------------------------------------------------------------------------
# 2. AK-47 (length ~0.88m)
# ---------------------------------------------------------------------------
def build_ak47():
    clear_scene()
    m = gun_mats()
    objs = []

    # Steel receiver, ribbed dust cover, gas tube, barrel, slant muzzle, sights, curved banana mag
    bm = bmesh.new()
    add_box(bm, (0.044, 0.285, 0.068), (0.0, 0.100, 0.052))            # Receiver
    add_box(bm, (0.040, 0.250, 0.026), (0.0, 0.088, 0.092))            # Dust cover
    add_box(bm, (0.026, 0.012, 0.014), (0.028, 0.125, 0.068))          # Charging handle
    add_cyl(bm, 0.010, 0.009, 0.420, 14, (0.0, 0.445, 0.064), rot_euler=(math.pi * 0.5, 0.0, 0.0))   # Barrel
    add_cyl(bm, 0.011, 0.011, 0.230, 12, (0.0, 0.355, 0.096), rot_euler=(math.pi * 0.5, 0.0, 0.0))   # Gas tube
    add_box(bm, (0.020, 0.032, 0.056), (0.0, 0.460, 0.082))            # Gas block
    add_box(bm, (0.020, 0.026, 0.072), (0.0, 0.595, 0.090))            # Front sight tower
    add_cyl(bm, 0.013, 0.012, 0.040, 12, (0.0, 0.665, 0.064), rot_euler=(math.pi * 0.5, 0.0, 0.0))   # Slant brake
    add_box(bm, (0.028, 0.058, 0.026), (0.0, 0.215, 0.102))            # Rear sight block
    # Trigger guard
    add_box(bm, (0.016, 0.062, 0.006), (0.0, 0.044, 0.006))
    add_box(bm, (0.016, 0.008, 0.026), (0.0, 0.072, 0.016))
    # Iconic smooth curved 30-rd banana magazine (single extruded curved profile!)
    mag_hw = 0.014
    mag_pts_back = [
        (0.118, 0.025), (0.128, -0.025), (0.148, -0.075), (0.178, -0.122), (0.214, -0.165),
    ]
    mag_pts_front = [
        (0.180, 0.025), (0.190, -0.020), (0.208, -0.064), (0.236, -0.106), (0.268, -0.144),
    ]
    for k in range(len(mag_pts_back) - 1):
        b0, b1 = mag_pts_back[k], mag_pts_back[k + 1]
        f0, f1 = mag_pts_front[k], mag_pts_front[k + 1]
        vl = [bm.verts.new((-mag_hw, b0[0], b0[1])), bm.verts.new((-mag_hw, f0[0], f0[1])), bm.verts.new((-mag_hw, f1[0], f1[1])), bm.verts.new((-mag_hw, b1[0], b1[1]))]
        vr = [bm.verts.new((mag_hw, b0[0], b0[1])), bm.verts.new((mag_hw, f0[0], f0[1])), bm.verts.new((mag_hw, f1[0], f1[1])), bm.verts.new((mag_hw, b1[0], b1[1]))]
        bm.faces.new(vl)
        bm.faces.new(list(reversed(vr)))
        bm.faces.new((vl[0], vl[3], vr[3], vr[0]))
        bm.faces.new((vl[1], vr[1], vr[2], vl[2]))
        if k == len(mag_pts_back) - 2:
            bm.faces.new((vl[3], vl[2], vr[2], vr[3]))
    objs.append(finalize_bmesh("AK47Steel", bm, m["steel"], bevel_width=0.002, uv_scale=2.2))

    # Varnished laminate wood: buttstock, lower/upper handguard, pistol grip
    bm_w = bmesh.new()
    # Buttstock angled slightly downward
    add_box(bm_w, (0.038, 0.235, 0.072), (0.0, -0.155, 0.030), rot_euler=(0.14, 0.0, 0.0))
    add_box(bm_w, (0.040, 0.026, 0.108), (0.0, -0.268, 0.010), rot_euler=(0.14, 0.0, 0.0))
    # Lower wooden handguard
    add_box(bm_w, (0.042, 0.175, 0.042), (0.0, 0.320, 0.056))
    # Upper wooden gas tube cover
    add_box(bm_w, (0.036, 0.150, 0.028), (0.0, 0.322, 0.094))
    # Pistol grip centered near (0,0,0)
    add_box(bm_w, (0.030, 0.046, 0.118), (0.0, -0.002, -0.024), rot_euler=(-0.34, 0.0, 0.0))
    objs.append(finalize_bmesh("AK47Wood", bm_w, m["wood"], bevel_width=0.004, uv_scale=2.5))

    _export_weapon(objs, "ak47.glb")


# ---------------------------------------------------------------------------
# 3. M4A1 (length ~0.86m)
# ---------------------------------------------------------------------------
def build_m4a1():
    clear_scene()
    m = gun_mats()
    objs = []

    bm = bmesh.new()
    add_box(bm, (0.044, 0.255, 0.070), (0.0, 0.095, 0.056))            # Receiver
    add_box(bm, (0.028, 0.155, 0.036), (0.0, 0.088, 0.110))            # Carry handle rail
    add_box(bm, (0.030, 0.022, 0.026), (0.0, 0.020, 0.100))            # Handle rear leg
    add_box(bm, (0.030, 0.022, 0.026), (0.0, 0.155, 0.100))            # Handle front leg
    add_cyl(bm, 0.011, 0.010, 0.360, 14, (0.0, 0.390, 0.068), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Barrel
    add_cyl(bm, 0.020, 0.020, 0.165, 16, (0.0, 0.585, 0.068), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Suppressor
    add_box(bm, (0.020, 0.028, 0.070), (0.0, 0.425, 0.096))            # A-frame front sight
    # Buffer tube
    add_cyl(bm, 0.018, 0.018, 0.180, 14, (0.0, -0.110, 0.066), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # STANAG mag
    add_box(bm, (0.026, 0.066, 0.165), (0.0, 0.158, -0.044), rot_euler=(-0.18, 0.0, 0.0))
    objs.append(finalize_bmesh("M4A1Steel", bm, m["steel"], bevel_width=0.002, uv_scale=2.4))

    bm_p = bmesh.new()
    # Ribbed tactical handguard
    add_cyl(bm_p, 0.030, 0.028, 0.185, 12, (0.0, 0.305, 0.068), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Collapsible stock
    add_box(bm_p, (0.040, 0.125, 0.115), (0.0, -0.195, 0.038))
    add_box(bm_p, (0.032, 0.048, 0.118), (0.0, -0.002, -0.022), rot_euler=(-0.32, 0.0, 0.0))
    objs.append(finalize_bmesh("M4A1Polymer", bm_p, m["polymer"], bevel_width=0.0035, uv_scale=3.0))

    _export_weapon(objs, "m4a1.glb")


# ---------------------------------------------------------------------------
# 4. MP5 NAVY (length ~0.64m)
# ---------------------------------------------------------------------------
def build_mp5():
    clear_scene()
    m = gun_mats()
    objs = []

    bm = bmesh.new()
    add_box(bm, (0.042, 0.285, 0.064), (0.0, 0.110, 0.056))
    add_cyl(bm, 0.017, 0.017, 0.200, 14, (0.0, 0.235, 0.092), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Cocking tube
    add_cyl(bm, 0.010, 0.010, 0.155, 12, (0.0, 0.355, 0.062), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Barrel
    add_box(bm, (0.022, 0.022, 0.056), (0.0, 0.335, 0.094))            # Front sight ring
    # Retractable wire stock
    for sx in (-0.022, 0.022):
        add_box(bm, (0.009, 0.205, 0.014), (sx, -0.115, 0.058))
    add_box(bm, (0.044, 0.022, 0.118), (0.0, -0.215, 0.036))
    # Curved 9mm mag
    for k in range(4):
        add_box(bm, (0.022, 0.044, 0.050), (0.0, 0.160 + k * 0.012, 0.002 - k * 0.044), rot_euler=(-0.18 - k * 0.10, 0.0, 0.0))
    objs.append(finalize_bmesh("MP5Steel", bm, m["steel"], bevel_width=0.002, uv_scale=2.6))

    bm_p = bmesh.new()
    add_box(bm_p, (0.046, 0.155, 0.052), (0.0, 0.265, 0.048))
    add_box(bm_p, (0.032, 0.048, 0.112), (0.0, -0.002, -0.020), rot_euler=(-0.30, 0.0, 0.0))
    objs.append(finalize_bmesh("MP5Polymer", bm_p, m["polymer"], bevel_width=0.004, uv_scale=3.0))

    _export_weapon(objs, "mp5.glb")


# ---------------------------------------------------------------------------
# 5. M3 SUPER 90 SHOTGUN (length ~0.96m)
# ---------------------------------------------------------------------------
def build_m3():
    clear_scene()
    m = gun_mats()
    objs = []

    bm = bmesh.new()
    add_box(bm, (0.044, 0.240, 0.068), (0.0, 0.095, 0.056))
    add_cyl(bm, 0.014, 0.013, 0.560, 14, (0.0, 0.450, 0.072), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Barrel
    add_cyl(bm, 0.013, 0.013, 0.500, 14, (0.0, 0.420, 0.040), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Mag tube
    objs.append(finalize_bmesh("M3Steel", bm, m["steel"], bevel_width=0.002, uv_scale=2.2))

    bm_p = bmesh.new()
    # Ribbed pump forend
    add_cyl(bm_p, 0.027, 0.027, 0.175, 14, (0.0, 0.365, 0.038), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Buttstock + pistol grip
    add_box(bm_p, (0.040, 0.280, 0.092), (0.0, -0.155, 0.018), rot_euler=(0.18, 0.0, 0.0))
    add_box(bm_p, (0.034, 0.048, 0.122), (0.0, -0.004, -0.024), rot_euler=(-0.34, 0.0, 0.0))
    objs.append(finalize_bmesh("M3Polymer", bm_p, m["polymer"], bevel_width=0.004, uv_scale=3.0))

    _export_weapon(objs, "m3.glb")


# ---------------------------------------------------------------------------
# 6. AWP SNIPER RIFLE (length ~1.18m)
# ---------------------------------------------------------------------------
def build_awp():
    clear_scene()
    m = gun_mats()
    objs = []

    # Iconic olive-drab Accuracy International thumbhole chassis stock
    bm_o = bmesh.new()
    add_box(bm_o, (0.048, 0.560, 0.068), (0.0, 0.180, 0.044))            # Main chassis
    add_box(bm_o, (0.046, 0.160, 0.105), (0.0, -0.255, 0.032))           # Rear butt block
    add_box(bm_o, (0.044, 0.145, 0.032), (0.0, -0.115, 0.068))           # Top bridge above thumbhole
    add_box(bm_o, (0.044, 0.145, 0.032), (0.0, -0.115, -0.008))          # Lower bridge
    add_box(bm_o, (0.046, 0.088, 0.032), (0.0, -0.220, 0.095))           # Cheek riser
    add_box(bm_o, (0.034, 0.048, 0.112), (0.0, -0.002, -0.014), rot_euler=(-0.28, 0.0, 0.0))
    objs.append(finalize_bmesh("AWPStock", bm_o, m["olive"], bevel_width=0.004, uv_scale=2.2))

    # Long fluted barrel, muzzle brake, bolt, scope body, turrets, folded bipod
    bm_s = bmesh.new()
    add_box(bm_s, (0.042, 0.235, 0.048), (0.0, 0.088, 0.082))            # Receiver
    add_cyl(bm_s, 0.015, 0.012, 0.640, 16, (0.0, 0.515, 0.082), rot_euler=(math.pi * 0.5, 0.0, 0.0))  # Barrel
    add_box(bm_s, (0.032, 0.056, 0.030), (0.0, 0.855, 0.082))            # Rectangular muzzle brake
    add_cyl(bm_s, 0.008, 0.008, 0.048, 10, (0.036, 0.018, 0.072), rot_euler=(0.0, math.pi * 0.5, 0.0)) # Bolt handle
    # Magazine
    add_box(bm_s, (0.030, 0.082, 0.084), (0.0, 0.145, -0.012))
    # Scope tube + twin rings + front/rear bells + turrets
    add_cyl(bm_s, 0.018, 0.018, 0.260, 16, (0.0, 0.115, 0.146), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    add_cyl(bm_s, 0.028, 0.019, 0.075, 18, (0.0, 0.268, 0.146), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    add_cyl(bm_s, 0.019, 0.024, 0.065, 16, (0.0, -0.030, 0.146), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    add_box(bm_s, (0.032, 0.020, 0.040), (0.0, 0.055, 0.116))
    add_box(bm_s, (0.032, 0.020, 0.040), (0.0, 0.175, 0.116))
    add_cyl(bm_s, 0.010, 0.010, 0.026, 12, (0.0, 0.115, 0.172))
    # Folded bipod legs under front chassis
    for sx in (-0.028, 0.028):
        add_cyl(bm_s, 0.008, 0.008, 0.220, 10, (sx, 0.515, 0.014), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("AWPSteel", bm_s, m["steel"], bevel_width=0.002, uv_scale=2.0))

    bm_l = bmesh.new()
    add_cyl(bm_l, 0.024, 0.024, 0.006, 16, (0.0, 0.305, 0.146), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("AWPLens", bm_l, m["lens"], uv_scale=1.0))

    _export_weapon(objs, "awp.glb")


# ---------------------------------------------------------------------------
# 7. TACTICAL CS KNIFE (length ~0.32m)
# ---------------------------------------------------------------------------
def build_knife():
    clear_scene()
    m = gun_mats()
    objs = []

    # Ribbed rubber handle + pommel
    bm_h = bmesh.new()
    add_cyl(bm_h, 0.018, 0.017, 0.125, 14, (0.0, -0.020, 0.0), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    for k in range(5):
        add_cyl(bm_h, 0.020, 0.020, 0.009, 14, (0.0, -0.060 + k * 0.020, 0.0), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    objs.append(finalize_bmesh("KnifeHandle", bm_h, m["rubber"], bevel_width=0.002, uv_scale=4.0))

    # Steel crossguard + pommel cap + clip-point Bowie blade
    bm_b = bmesh.new()
    add_box(bm_b, (0.022, 0.012, 0.072), (0.0, 0.048, 0.0))     # Crossguard
    add_cyl(bm_b, 0.019, 0.016, 0.018, 12, (0.0, -0.088, 0.0), rot_euler=(math.pi * 0.5, 0.0, 0.0))
    # Tapered clip-point blade extruded along Y (0.054 -> 0.245)
    t = 0.0055
    prof = [
        (0.054, -0.018), (0.054, 0.018),
        (0.185, 0.019), (0.245, 0.004),
        (0.195, -0.016),
    ]
    vl = [bm_b.verts.new((-t, y, z)) for (y, z) in prof]
    vr = [bm_b.verts.new((t, y, z)) for (y, z) in prof]
    bm_b.faces.new(vl)
    bm_b.faces.new(list(reversed(vr)))
    n = len(prof)
    for i in range(n):
        j = (i + 1) % n
        bm_b.faces.new((vl[i], vl[j], vr[j], vr[i]))
    objs.append(finalize_bmesh("KnifeBlade", bm_b, m["blade"], bevel_width=0.001, uv_scale=3.0))

    _export_weapon(objs, "knife.glb")


# ---------------------------------------------------------------------------
# CT SPECIAL FORCES FIRST-PERSON ARMS (LeftArm & RightArm)
# ---------------------------------------------------------------------------
def _make_ct_arm(name: str, shoulder_pos: Vector, wrist_pos: Vector, grip_dir: Vector, mats: dict, is_left: bool):
    """Build a single sculpted CT forearm (navy ripstop sleeve + cuff + padded tactical glove + fingers)."""
    vec = wrist_pos - shoulder_pos
    length = vec.length
    z_axis = vec.normalized()
    up_ref = Vector((0, 0, 1)) if abs(z_axis.z) < 0.9 else Vector((1, 0, 0))
    x_axis = up_ref.cross(z_axis).normalized()
    y_axis = z_axis.cross(x_axis).normalized()
    basis = Matrix((x_axis, y_axis, z_axis)).transposed().to_4x4()

    # Forearm sleeve (navy ripstop cloth)
    bm_s = bmesh.new()
    mid = shoulder_pos + z_axis * (length * 0.44)
    xf = Matrix.Translation(mid) @ basis
    bmesh.ops.create_cone(bm_s, cap_ends=True, segments=16, radius1=0.064, radius2=0.050, depth=length * 0.88, matrix=xf)
    # Rolled tactical cuff ring at wrist
    cuff_xf = Matrix.Translation(shoulder_pos + z_axis * (length * 0.86)) @ basis
    bmesh.ops.create_cone(bm_s, cap_ends=True, segments=16, radius1=0.053, radius2=0.053, depth=0.055, matrix=cuff_xf)
    sleeve_obj = finalize_bmesh(f"{name}_Sleeve", bm_s, mats["sleeve"], bevel_width=0.002, uv_scale=3.5, smooth_angle_deg=55.0)

    # Padded charcoal tactical glove palm + knuckle armor + wrapped fingers
    bm_g = bmesh.new()
    palm_xf = Matrix.Translation(wrist_pos) @ basis @ Matrix.Diagonal((0.088, 0.044, 0.095, 1.0))
    bmesh.ops.create_cube(bm_g, size=1.0, matrix=palm_xf)
    # Raised knuckle guard bar
    kn_xf = Matrix.Translation(wrist_pos + y_axis * 0.022 + z_axis * 0.032) @ basis @ Matrix.Diagonal((0.086, 0.016, 0.024, 1.0))
    bmesh.ops.create_cube(bm_g, size=1.0, matrix=kn_xf)
    # 4 curled fingers wrapping inward around weapon grip
    curl_sign = 1.0 if is_left else -1.0
    for fi in range(4):
        fx = -0.030 + fi * 0.020
        f_pos = wrist_pos + x_axis * fx + z_axis * 0.058 + y_axis * 0.004
        f_xf = Matrix.Translation(f_pos) @ basis @ Euler((0.65, 0.0, 0.0), "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((0.017, 0.020, 0.058, 1.0))
        bmesh.ops.create_cube(bm_g, size=1.0, matrix=f_xf)
    # Thumb wrapping opposite side
    th_pos = wrist_pos + x_axis * (curl_sign * 0.046) + z_axis * 0.022 + y_axis * 0.016
    th_xf = Matrix.Translation(th_pos) @ basis @ Euler((0.35, curl_sign * -0.45, 0.0), "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((0.020, 0.020, 0.052, 1.0))
    bmesh.ops.create_cube(bm_g, size=1.0, matrix=th_xf)
    glove_obj = finalize_bmesh(f"{name}_Glove", bm_g, mats["glove"], bevel_width=0.006, bevel_segs=2, uv_scale=4.5, smooth_angle_deg=55.0)

    # Group under named parent empty (LeftArm / RightArm)
    root = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(root)
    sleeve_obj.parent = root
    glove_obj.parent = root
    return [root, sleeve_obj, glove_obj]


def build_viewmodel_hands():
    # 1. Pistol two-handed Weaver grip (wrapping Deagle grip at (0, -0.01, 0), wrists pulled low/wide for crisp FPS silhouette)
    clear_scene()
    m = gun_mats()
    objs = []
    objs += _make_ct_arm("RightArm", Vector((0.26, -0.34, -0.22)), Vector((0.036, -0.025, -0.028)), Vector((0, 1, 0)), m, False)
    objs += _make_ct_arm("LeftArm", Vector((-0.26, -0.32, -0.20)), Vector((-0.038, -0.012, -0.038)), Vector((0, 1, 0)), m, True)
    apply_transforms([o for o in objs if o.type == "MESH"])
    export_glb(objs, "viewmodel_hands_pistol.glb")

    # 2. Rifle grip (Right hand on pistol grip, Left hand cradling handguard forward)
    clear_scene()
    m = gun_mats()
    objs = []
    objs += _make_ct_arm("RightArm", Vector((0.26, -0.32, -0.18)), Vector((0.024, -0.012, -0.020)), Vector((0, 1, 0)), m, False)
    objs += _make_ct_arm("LeftArm", Vector((-0.24, -0.12, -0.14)), Vector((-0.018, 0.255, 0.028)), Vector((0, 1, 0)), m, True)
    apply_transforms([o for o in objs if o.type == "MESH"])
    export_glb(objs, "viewmodel_hands_rifle.glb")

    # 3. Knife grip (Right hand holding handle, Left hand guard)
    clear_scene()
    m = gun_mats()
    objs = []
    objs += _make_ct_arm("RightArm", Vector((0.24, -0.30, -0.18)), Vector((0.020, -0.018, -0.008)), Vector((0, 1, 0)), m, False)
    objs += _make_ct_arm("LeftArm", Vector((-0.30, -0.26, -0.22)), Vector((-0.140, 0.060, -0.060)), Vector((0, 1, 0)), m, True)
    apply_transforms([o for o in objs if o.type == "MESH"])
    export_glb(objs, "viewmodel_hands_knife.glb")


if __name__ == "__main__":
    build_deagle()
    build_ak47()
    build_m4a1()
    build_mp5()
    build_m3()
    build_awp()
    build_knife()
    build_viewmodel_hands()
    print("=== ALL WEAPON & CT HAND GLBS BUILT ===")
