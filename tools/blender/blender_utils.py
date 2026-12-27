"""Shared Blender 5.3 helpers for CS-16 Shop Mod asset generation."""
import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Matrix, Vector

MOD_DIR = Path(__file__).resolve().parents[2]
TEX_DIR = MOD_DIR / "assets" / "textures"
OUT_DIR = MOD_DIR / "assets" / "models"


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_mat(
    name: str,
    albedo_file: str = "",
    normal_file: str = "",
    roughness_file: str = "",
    base_color=(0.5, 0.5, 0.5, 1.0),
    metallic: float = 0.0,
    roughness: float = 0.85,
    normal_strength: float = 1.0,
    emission_color=None,
    emission_strength: float = 0.0,
    alpha: float = 1.0,
):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (600, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (200, 0)
    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if alpha < 0.999 and "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
    if emission_color is not None and "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    if albedo_file:
        p = TEX_DIR / albedo_file
        if p.exists():
            img = bpy.data.images.load(str(p), check_existing=True)
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            tex.location = (-350, 260)
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

    if roughness_file:
        p = TEX_DIR / roughness_file
        if p.exists():
            img = bpy.data.images.load(str(p), check_existing=True)
            img.colorspace_settings.name = "Non-Color"
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            tex.location = (-350, -10)
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Roughness"])

    if normal_file:
        p = TEX_DIR / normal_file
        if p.exists():
            img = bpy.data.images.load(str(p), check_existing=True)
            img.colorspace_settings.name = "Non-Color"
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            tex.location = (-450, -320)
            nmap = nt.nodes.new("ShaderNodeNormalMap")
            nmap.location = (-120, -320)
            nmap.inputs["Strength"].default_value = normal_strength
            nt.links.new(tex.outputs["Color"], nmap.inputs["Color"])
            nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def box_project_uv(bm: bmesh.types.BMesh, uv_scale: float = 1.0):
    """World/local-space triplanar box UV projection so textures never stretch."""
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * uv_scale, co.y * uv_scale
            elif ax >= ay:
                u, v = co.y * uv_scale, co.z * uv_scale
            else:
                u, v = co.x * uv_scale, co.z * uv_scale
            loop[uv_layer].uv = (u, v)


def finalize_bmesh(name: str, bm: bmesh.types.BMesh, mat=None, bevel_width: float = 0.0, bevel_segs: int = 1, uv_scale: float = 1.0, auto_uv: bool = True, smooth_angle_deg: float = 35.0):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel_width > 0.0 and len(bm.edges) > 0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_width,
            segments=bevel_segs,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if auto_uv:
        box_project_uv(bm, uv_scale)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    # Angle-based smooth shading
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(smooth_angle_deg))
    except Exception:
        for poly in mesh.polygons:
            poly.use_smooth = True
    return obj


def add_box(bm: bmesh.types.BMesh, size, center=(0, 0, 0), rot_euler=None):
    sx, sy, sz = size
    mat = Matrix.Translation(Vector(center))
    if rot_euler is not None:
        from mathutils import Euler
        mat = mat @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat = mat @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_cyl(bm: bmesh.types.BMesh, r1: float, r2: float, depth: float, segs: int = 20, center=(0, 0, 0), rot_euler=None):
    mat = Matrix.Translation(Vector(center))
    if rot_euler is not None:
        from mathutils import Euler
        mat = mat @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=depth, matrix=mat)


def make_sign_plate(name: str, width: float, height: float, mat, center=(0, 0, 0), facing_neg_y: bool = True):
    """Flat quad facing Blender -Y (Godot +Z) with exact planar [0..1] UVs."""
    bm = bmesh.new()
    hw, hh = width * 0.5, height * 0.5
    cx, cy, cz = center
    if facing_neg_y:
        v0 = bm.verts.new((cx - hw, cy, cz - hh))
        v1 = bm.verts.new((cx + hw, cy, cz - hh))
        v2 = bm.verts.new((cx + hw, cy, cz + hh))
        v3 = bm.verts.new((cx - hw, cy, cz + hh))
    else:
        v0 = bm.verts.new((cx + hw, cy, cz - hh))
        v1 = bm.verts.new((cx - hw, cy, cz - hh))
        v2 = bm.verts.new((cx - hw, cy, cz + hh))
        v3 = bm.verts.new((cx + hw, cy, cz + hh))
    f = bm.faces.new((v0, v1, v2, v3))
    uv = bm.loops.layers.uv.verify()
    coords = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    for loop, c in zip(f.loops, coords):
        loop[uv].uv = c
    return finalize_bmesh(name, bm, mat=mat, auto_uv=False, smooth_angle_deg=10.0)


def apply_transforms(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)


def export_glb(objs, filename: str):
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]
    out_path = OUT_DIR / filename
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_image_format="AUTO",
    )
    print(f"[EXPORT GLB] {out_path.name} ({out_path.stat().st_size} bytes, {len(objs)} objs)")
