class_name MannequinKit
## Shared access to the Quaternius "Universal Animation Library" mannequin (CC0, see
## CREDITS.md): a rigged 1.83 m figure with a Rigify skeleton and the animations we use.
## Athletes (PlayerModel) and spectators (Crowd) are instances of it.
##
## instantiate() swaps the imported mesh for a cached copy whose vertex COLOR holds each
## vertex's rest position, and puts the one shared mannequin.gdshader material on it, so
## every person is the same mesh + material and differs only by instance uniforms (dress()).
## The figure faces +Z; callers rotate it.

const SCENE := preload("res://assets/third_party/quaternius_ual/mannequin.glb")
const SHADER := preload("res://shaders/mannequin.gdshader")

static var _mesh: ArrayMesh
static var _material: ShaderMaterial


## A new mannequin (Node3D with Rig/Skeleton3D/Mannequin and an AnimationPlayer).
static func instantiate() -> Node3D:
	var n: Node3D = SCENE.instantiate()
	var mi := mesh_instance(n)
	if mi:
		mi.mesh = _shared_mesh(mi.mesh)
		mi.material_override = shared_material()
	return n


static func skeleton(n: Node) -> Skeleton3D:
	return n.find_child("Skeleton3D", true, false) as Skeleton3D


static func anim_player(n: Node) -> AnimationPlayer:
	return n.find_child("AnimationPlayer", true, false) as AnimationPlayer


static func mesh_instance(n: Node) -> MeshInstance3D:
	return n.find_child("Mannequin", true, false) as MeshInstance3D


static func shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## Sets the clothing colours. Keys (all optional): top, bottom, skin, hair, accent, shoe
## (Color) and long, scarf, visor, glow (float), see mannequin.gdshader.
static func dress(mi: GeometryInstance3D, look: Dictionary) -> void:
	for key: String in look:
		var v: Variant = look[key]
		var pname := ("c_" if v is Color else "f_") + key
		mi.set_instance_shader_parameter(pname, v)


static func _shared_mesh(src: Mesh) -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var im := ImporterMesh.new()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cols := PackedColorArray()
		cols.resize(verts.size())
		var joint := 1.0 if s > 0 else 0.0
		for i in verts.size():
			var p := verts[i]
			cols[i] = Color(clampf(p.x * 0.5 + 0.5, 0.0, 1.0), clampf(p.y * 0.5, 0.0, 1.0),
				clampf(p.z * 2.0 + 0.5, 0.0, 1.0), joint)
		arr[Mesh.ARRAY_COLOR] = cols
		var flags: int = src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, null, "", flags)
	# LODs keep the distant spectators cheap (the importer's LODs are lost with the copy).
	im.generate_lods(25.0, 60.0, [])
	_mesh = im.get_mesh()
	return _mesh
