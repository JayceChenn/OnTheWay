"""Offline Blender production script. Original model is never overwritten.

blender -b --python skins/tools/render_milkfrog.py -- --source MODEL.blend --output DIR
Use --preview for four representative frames before the full 24-frame export.
"""
import argparse
import math
from pathlib import Path
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def separate_arms(body):
    """Free the sculpt's welded belly-contact surfaces in the working copy."""
    body.shape_key_clear()
    group = body.vertex_groups['ArmSurface'].index
    selected = {v.index for v in body.data.vertices
                if any(g.group == group and g.weight > .55 for g in v.groups)
                and v.co.z < 3.65}
    arm_faces = {p.index for p in body.data.polygons
                 if sum(v in selected for v in p.vertices) >= len(p.vertices) * .6}
    arms = body.copy()
    arms.data = body.data.copy()
    arms.name = 'Naiwa freed arms'
    bpy.context.scene.collection.objects.link(arms)
    for ob, keep_arms in [(body, False), (arms, True)]:
        mesh = bmesh.new(); mesh.from_mesh(ob.data)
        mesh.faces.ensure_lookup_table()
        remove = [f for f in mesh.faces if (f.index in arm_faces) != keep_arms]
        bmesh.ops.delete(mesh, geom=remove, context='FACES')
        boundary = [e for e in mesh.edges if e.is_boundary]
        filled = bmesh.ops.holes_fill(mesh, edges=boundary, sides=0)['faces']
        if not filled:
            pending = set(boundary)
            colors = mesh.verts.layers.float_color.get('SkinColor')
            while pending:
                seed = pending.pop()
                component = [seed]
                points = set(seed.verts)
                todo = list(points)
                while todo:
                    v = todo.pop()
                    for e in v.link_edges:
                        if e in pending:
                            pending.remove(e); component.append(e)
                            for other in e.verts:
                                if other not in points:
                                    points.add(other); todo.append(other)
                center = mesh.verts.new(sum((v.co for v in points), Vector()) / len(points))
                if colors:
                    center[colors] = (.95, .65, .055, 1)
                for e in component:
                    filled.append(mesh.faces.new((e.verts[0], e.verts[1], center)))
        for f in filled:
            f.material_index = 0
        if not keep_arms:
            # The hidden torso surface is rebuilt as a softly curved patch.
            patch_vertices = {v for f in filled for v in f.verts}
            tris = bmesh.ops.triangulate(mesh, faces=filled)['faces']
            patch_edges = list({e for f in tris for e in f.edges})
            result = bmesh.ops.subdivide_edges(mesh, edges=patch_edges, cuts=3, use_grid_fill=True)
            new_vertices = [v for v in patch_vertices | {v for v in result['geom_inner'] if isinstance(v, bmesh.types.BMVert)} if v.is_valid]
            for v in new_vertices:
                x,y,z = v.co
                # Elliptical sections of the supplied pear-shaped torso.
                radius = 1.34 - .34 * smooth(2.65, 3.65, z)
                depth = 1.24 - .52 * smooth(2.65, 3.65, z)
                ellipse = math.sqrt((x/radius)**2 + (y/depth)**2)
                if ellipse > .01:
                    v.co.x = x / ellipse
                    v.co.y = y / ellipse
                colors = mesh.verts.layers.float_color.get('SkinColor')
                if colors:
                    cream = smooth(-.45, -.95, v.co.y) * (1 - smooth(3.03, 3.40, z))
                    v[colors] = (.95 + .02 * cream, .65 + .22 * cream, .055 + .60 * cream, 1)
            bmesh.ops.smooth_vert(mesh, verts=new_vertices, factor=.55, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        for f in mesh.faces:
            f.smooth = True
        bmesh.ops.recalc_face_normals(mesh, faces=list(mesh.faces))
        mesh.to_mesh(ob.data); mesh.free()
        if not keep_arms:
            bpy.context.view_layer.objects.active = ob
            ob.data.remesh_voxel_size = .045
            ob.data.use_remesh_preserve_attributes = True
            bpy.ops.object.voxel_remesh()
            smooth_modifier = ob.modifiers.new('Relax repaired surface', 'SMOOTH')
            smooth_modifier.factor = 1
            smooth_modifier.iterations = 18
            bpy.ops.object.modifier_apply(modifier=smooth_modifier.name)
            for polygon in ob.data.polygons:
                polygon.use_smooth = True
    return arms


def build(source):
    bpy.ops.wm.open_mainfile(filepath=str(source))
    scene = bpy.context.scene
    body = bpy.data.objects['Naiwa_Body']
    idle = body.copy(); idle.data = body.data.copy()
    idle.name = 'Naiwa original idle'
    scene.collection.objects.link(idle)
    idle.hide_render = True
    arms = separate_arms(body)
    root = bpy.data.objects['Static_Model']
    root.rotation_euler.z = 0.88  # right-facing three-quarter camera
    bpy.data.objects['Studio floor'].hide_render = True
    rigdata = bpy.data.armatures.new('Naiwa motion rig')
    rig = bpy.data.objects.new('Naiwa motion rig', rigdata)
    scene.collection.objects.link(rig)
    rig.parent = root
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    joints = {'torso': ((0, 0, 1.8), (0, 0, 3.6), None)}
    for side, sign in [('L', 1), ('R', -1)]:
        shoulder = (sign * .97, -.02, 3.52)
        elbow = (sign * 1.25, -.64, 2.86)
        hand = (sign * .66, -1.23, 2.76)
        hip = (sign * .66, .06, 1.72)
        knee = (sign * .65, .04, .84)
        ankle = (sign * .65, -.12, .20)
        joints.update({f'arm.{side}': (shoulder, elbow, 'torso'),
                       f'forearm.{side}': (elbow, hand, f'arm.{side}'),
                       f'thigh.{side}': (hip, knee, 'torso'),
                       f'shin.{side}': (knee, ankle, f'thigh.{side}')})
    for name, (head, tail, parent) in joints.items():
        bone = rigdata.edit_bones.new(name)
        bone.head, bone.tail = head, tail
        if parent:
            bone.parent = rigdata.edit_bones[parent]
    bpy.ops.object.mode_set(mode='OBJECT')
    # Bind the torso/legs and freed arms separately; fingers no longer drag belly.
    for ob in [body, arms]:
        bind(ob, rig, joints, ob == arms)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    # Do not embed the local Blender project path in exported PNG metadata.
    scene.render.use_stamp_filename = False
    scene.render.film_transparent = True
    scene.render.fps = 30
    scene.frame_start, scene.frame_end = 1, 24
    scene.camera.data.type = 'ORTHO'
    scene.camera.data.ortho_scale = 6.15
    scene.camera.location = (0, -13.3, 3.25)
    target = Vector((0, 0, 2.58))
    scene.camera.rotation_euler = (target - scene.camera.location).to_track_quat('-Z', 'Y').to_euler()
    scene.world.color = (.30, .30, .30)
    return scene, root, rig, joints


def bind(body, rig, joints, is_arm):
    groups = {name: body.vertex_groups.new(name=name) for name in joints}
    names = list(joints)
    weights_array = np.zeros((len(body.data.vertices), len(names)))
    for v in body.data.vertices:
        x, y, z = v.co
        side = 'L' if x >= 0 else 'R'
        arm = float(is_arm)
        leg = (1 - smooth(1.32, 2.02, z)) * (1 - arm)
        elbow_blend = smooth(-.50, -1.04, y)
        knee_blend = 1 - smooth(.66, 1.03, z)
        weights = {'torso': 1 - arm - leg,
                   f'arm.{side}': arm * (1 - elbow_blend),
                   f'forearm.{side}': arm * elbow_blend,
                   f'thigh.{side}': leg * (1 - knee_blend),
                   f'shin.{side}': leg * knee_blend}
        for name, weight in weights.items():
            weights_array[v.index, names.index(name)] = weight
    # The supplied sculpt is welded. Smooth weights across the attachment
    # boundaries so large poses cannot tear individual surface triangles.
    edges = np.array([tuple(e.vertices) for e in body.data.edges])
    src = np.concatenate((edges[:, 0], edges[:, 1]))
    dst = np.concatenate((edges[:, 1], edges[:, 0]))
    degree = np.bincount(src, minlength=len(weights_array))[:, None]
    for _ in range(45):
        neighbours = np.zeros_like(weights_array)
        np.add.at(neighbours, src, weights_array[dst])
        weights_array = .5 * weights_array + .5 * neighbours / np.maximum(1, degree)
    for index, row in enumerate(weights_array):
        for name, weight in zip(names, row):
            if weight > .00001:
                groups[name].add([index], float(weight), 'REPLACE')
    modifier = body.modifiers.new('Naiwa skinning', 'ARMATURE')
    modifier.object = rig
    modifier.use_deform_preserve_volume = True
    corrective = body.modifiers.new('Soften skin folds', 'CORRECTIVE_SMOOTH')
    corrective.factor = .6
    corrective.iterations = 12


def point_bone(rig, name, head, direction):
    bone = rig.data.bones[name]
    rest = bone.tail_local - bone.head_local
    rotation = rest.rotation_difference(direction)
    basis = rotation.to_matrix() @ bone.matrix_local.to_3x3()
    matrix = basis.to_4x4()
    matrix.translation = head
    rig.pose.bones[name].matrix = matrix
    bpy.context.view_layer.update()
    return Vector(head) + direction.normalized() * rest.length


def pose(root, rig, joints, phase=None):
    for bone in rig.pose.bones:
        bone.matrix_basis.identity()
    root.location.z = 0
    root.rotation_euler = (0, 0, .88)
    if phase is None:
        bpy.context.view_layer.update()
        return
    t = phase * math.tau
    for side, offset in [('L', 0), ('R', math.pi)]:
        swing = math.sin(t + offset)
        # Large high-knee stride with a folded recovery leg.
        hip_angle = -.90 * swing
        knee_angle = .20 + 1.10 * max(0, swing)
        hip = Vector(joints[f'thigh.{side}'][0])
        upper = Matrix.Rotation(hip_angle, 3, 'X') @ Vector((0, -.02, -.88))
        knee = point_bone(rig, f'thigh.{side}', hip, upper)
        lower = Matrix.Rotation(hip_angle + knee_angle, 3, 'X') @ Vector((0, -.16, -.64))
        point_bone(rig, f'shin.{side}', knee, lower)
        sign = 1 if side == 'L' else -1
        shoulder = Vector(joints[f'arm.{side}'][0])
        # Open the belly-holding rest pose into opposing shoulder/elbow swings.
        arm_angle = .82 * swing
        upper = Matrix.Rotation(arm_angle, 3, 'X') @ Vector((sign * .24, .02, -.88))
        elbow = point_bone(rig, f'arm.{side}', shoulder, upper)
        lower = Matrix.Rotation(arm_angle - 1.05, 3, 'X') @ Vector((0, 0, -.84))
        point_bone(rig, f'forearm.{side}', elbow, lower)
    root.location.z = -.10 + .15 * (1 - math.cos(2 * t))
    root.rotation_euler.x = -.035
    root.rotation_euler.y = .035 * math.sin(t)
    bpy.context.view_layer.update()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--preview', action='store_true')
    parser.add_argument('--blend-output', type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    args.output.mkdir(parents=True, exist_ok=True)
    scene, root, rig, joints = build(args.source)
    pose(root, rig, joints)
    bpy.data.objects['Naiwa original idle'].hide_render = False
    for name in ['Naiwa_Body', 'Naiwa freed arms']:
        bpy.data.objects[name].hide_render = True
    scene.render.filepath = str(args.output / 'idle.png')
    bpy.ops.render.render(write_still=True)
    bpy.data.objects['Naiwa original idle'].hide_render = True
    for name in ['Naiwa_Body', 'Naiwa freed arms']:
        bpy.data.objects[name].hide_render = False
    frames = [0, 6, 12, 18] if args.preview else range(24)
    for frame in frames:
        scene.frame_set(frame + 1)
        pose(root, rig, joints, frame / 24)
        for bone in rig.pose.bones:
            bone.rotation_mode = 'QUATERNION'
            for path in ['location', 'rotation_quaternion', 'scale']:
                bone.keyframe_insert(data_path=path, frame=frame + 1)
        root.keyframe_insert(data_path='location', frame=frame + 1)
        root.keyframe_insert(data_path='rotation_euler', frame=frame + 1)
        scene.render.filepath = str(args.output / f'run-{frame:02d}.png')
        bpy.ops.render.render(write_still=True)
    if not args.preview and args.blend_output:
        args.blend_output.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend_output))


if __name__ == '__main__':
    main()
