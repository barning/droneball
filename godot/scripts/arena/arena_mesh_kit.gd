class_name ArenaMeshKit
extends RefCounted
## Merges many primitive meshes into one ArrayMesh with one surface per material,
## so static props cost a handful of draw calls instead of hundreds.

var _tools: Dictionary = {}          ## Material -> SurfaceTool
var _order: Array[Material] = []


func add(mesh: Mesh, xform: Transform3D, mat: Material) -> void:
	var st: SurfaceTool = _tools.get(mat) as SurfaceTool
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[mat] = st
		_order.append(mat)
	for s in mesh.get_surface_count():
		st.append_from(mesh, s, xform)


func box(size: Vector3, xform: Transform3D, mat: Material) -> void:
	var m := BoxMesh.new()
	m.size = size
	add(m, xform, mat)


func cylinder(radius_top: float, radius_bottom: float, height: float, xform: Transform3D,
		mat: Material, segments: int = 12) -> void:
	var m := CylinderMesh.new()
	m.top_radius = radius_top
	m.bottom_radius = radius_bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	m.cap_top = radius_top > 0.0
	add(m, xform, mat)


func sphere(radius: float, height: float, xform: Transform3D, mat: Material,
		segments: int = 12, rings: int = 6) -> void:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = segments
	m.rings = rings
	add(m, xform, mat)


func is_empty() -> bool:
	return _order.is_empty()


func build() -> ArrayMesh:
	var am := ArrayMesh.new()
	for mat in _order:
		var st: SurfaceTool = _tools[mat]
		am = st.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	return am


## Transform helper: translation + Euler rotation (degrees) + uniform/non-uniform scale.
static func xf(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	b = b * Basis.from_scale(scl)
	return Transform3D(b, pos)
