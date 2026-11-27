class_name ArenaProps
extends RefCounted
## Procedural park props for the Arena: shared materials and builders for benches, trees,
## floodlights, lamp posts, the fence, the city skyline and the distant forest ring.

const FoliageShader := preload("res://shaders/foliage.gdshader")
const FenceShader := preload("res://shaders/chain_link.gdshader")
const BeamShader := preload("res://shaders/light_cone.gdshader")
const SkylineShader := preload("res://shaders/skyline.gdshader")

var mat_galv: StandardMaterial3D        ## galvanised steel (poles, fence posts)
var mat_dark_metal: StandardMaterial3D  ## black powder-coat (benches, lamp posts)
var mat_wood: StandardMaterial3D
var mat_bark: StandardMaterial3D
var mat_flood_lens: StandardMaterial3D
var mat_lamp_glass: StandardMaterial3D
var mat_concrete: StandardMaterial3D
var mat_fence: ShaderMaterial
var mat_foliage: ShaderMaterial
var mat_conifer: ShaderMaterial
var mat_forest: StandardMaterial3D

var _canopy_meshes: Array[ArrayMesh] = []
var _bench_mesh: ArrayMesh


func _init() -> void:
	mat_galv = _std(Color(0.42, 0.44, 0.46), 0.8, 0.38)
	mat_dark_metal = _std(Color(0.05, 0.055, 0.06), 0.6, 0.45)
	mat_wood = _std(Color(0.42, 0.24, 0.12), 0.0, 0.7)
	mat_bark = _std(Color(0.16, 0.11, 0.08), 0.0, 0.95)
	mat_concrete = _std(Color(0.36, 0.36, 0.37), 0.0, 0.9)

	mat_flood_lens = StandardMaterial3D.new()
	mat_flood_lens.albedo_color = Color(0.9, 0.9, 0.85)
	mat_flood_lens.emission_enabled = true
	mat_flood_lens.emission = Color(1.0, 0.95, 0.85)
	mat_flood_lens.emission_energy_multiplier = 14.0

	mat_lamp_glass = StandardMaterial3D.new()
	mat_lamp_glass.albedo_color = Color(1.0, 0.85, 0.6)
	mat_lamp_glass.emission_enabled = true
	mat_lamp_glass.emission = Color(1.0, 0.72, 0.42)
	mat_lamp_glass.emission_energy_multiplier = 7.0

	mat_fence = ShaderMaterial.new()
	mat_fence.shader = FenceShader

	mat_foliage = ShaderMaterial.new()
	mat_foliage.shader = FoliageShader
	mat_conifer = ShaderMaterial.new()
	mat_conifer.shader = FoliageShader
	mat_conifer.set_shader_parameter("leaf_color", Color(0.05, 0.14, 0.1))
	mat_conifer.set_shader_parameter("leaf_color_tip", Color(0.1, 0.22, 0.14))
	mat_conifer.set_shader_parameter("sway", 0.06)
	mat_conifer.set_shader_parameter("tree_height", 8.0)

	mat_forest = _std(Color(0.025, 0.05, 0.045), 0.0, 1.0)


static func _std(c: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = roughness
	return m


static func _mi(mesh: Mesh, node_name: String, shadows: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _x(pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> Transform3D:
	return ArenaMeshKit.xf(pos, rot_deg, scl)


# --------------------------------------------------------------------------- benches

## Park bench, 1.8 m long along local x, seat facing local +z.
func bench_mesh() -> ArrayMesh:
	if _bench_mesh:
		return _bench_mesh
	var kit := ArenaMeshKit.new()
	for sx: float in [-0.78, 0.78]:
		kit.box(Vector3(0.05, 0.45, 0.05), _x(Vector3(sx, 0.225, 0.2)), mat_dark_metal)
		kit.box(Vector3(0.05, 0.92, 0.05), _x(Vector3(sx, 0.44, -0.2), Vector3(-8, 0, 0)), mat_dark_metal)
		kit.box(Vector3(0.05, 0.05, 0.5), _x(Vector3(sx, 0.42, 0.0)), mat_dark_metal)
		kit.box(Vector3(0.05, 0.04, 0.46), _x(Vector3(sx, 0.66, 0.02)), mat_dark_metal)
	for i in 4:
		kit.box(Vector3(1.8, 0.035, 0.095), _x(Vector3(0, 0.46, -0.16 + i * 0.11)), mat_wood)
	for i in 3:
		var y := 0.6 + i * 0.12
		kit.box(Vector3(1.8, 0.095, 0.03), _x(Vector3(0, y, -0.22 - (y - 0.6) * 0.14), Vector3(-8, 0, 0)), mat_wood)
	_bench_mesh = kit.build()
	return _bench_mesh


func bench(pos: Vector3, yaw_deg: float) -> MeshInstance3D:
	var mi := _mi(bench_mesh(), "Bench")
	mi.position = pos
	mi.rotation_degrees.y = yaw_deg
	return mi


# --------------------------------------------------------------------------- trees

func _canopy_variant(index: int) -> ArrayMesh:
	while _canopy_meshes.size() <= index:
		_canopy_meshes.append(_build_canopy(_canopy_meshes.size()))
	return _canopy_meshes[index]


func _build_canopy(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337 + variant * 101
	var kit := ArenaMeshKit.new()
	if variant == 2:
		# Conifer: stacked low-poly cones.
		kit.cylinder(0.14, 0.2, 2.0, _x(Vector3(0, 1.0, 0)), mat_bark, 6)
		var y := 1.4
		var r := 1.9
		for i in 4:
			var hh := 2.6 - i * 0.35
			kit.cylinder(0.0, r, hh, _x(Vector3(0, y + hh * 0.5, 0), Vector3(0, rng.randf() * 60.0, 0)), mat_conifer, 7)
			y += hh * 0.55
			r *= 0.74
		return kit.build()
	var trunk_h := 2.6 if variant == 0 else 2.2
	kit.cylinder(0.12, 0.2, trunk_h + 0.6, _x(Vector3(0, (trunk_h + 0.6) * 0.5, 0)), mat_bark, 7)
	kit.cylinder(0.05, 0.09, 1.3, _x(Vector3(0.35, trunk_h + 0.2, 0.1), Vector3(0, 0, -38)), mat_bark, 5)
	kit.cylinder(0.05, 0.09, 1.2, _x(Vector3(-0.3, trunk_h + 0.1, -0.15), Vector3(25, 0, 35)), mat_bark, 5)
	var blobs := 6 if variant == 0 else 5
	for i in blobs:
		var a := TAU * float(i) / float(blobs) + rng.randf() * 0.6
		var rad := rng.randf_range(0.6, 1.2)
		var c := Vector3(cos(a) * rad, trunk_h + 1.1 + rng.randf_range(-0.4, 1.0), sin(a) * rad)
		var s := rng.randf_range(1.0, 1.5)
		kit.sphere(s, s * 1.7, _x(c, Vector3(rng.randf() * 40.0, rng.randf() * 360.0, 0)), mat_foliage, 7, 4)
	kit.sphere(1.5, 2.4, _x(Vector3(0, trunk_h + 2.2, 0)), mat_foliage, 8, 4)
	return kit.build()


func tree(pos: Vector3, rng: RandomNumberGenerator) -> MeshInstance3D:
	var variant := rng.randi_range(0, 2)
	var mi := _mi(_canopy_variant(variant), "Tree", false)
	mi.position = pos
	mi.rotation.y = rng.randf() * TAU
	var s := rng.randf_range(0.85, 1.35)
	mi.scale = Vector3(s, s * rng.randf_range(0.9, 1.15), s)
	mi.set_instance_shader_parameter("seed", rng.randf())
	var t := rng.randf_range(0.8, 1.2)
	mi.set_instance_shader_parameter("tint", Color(t * rng.randf_range(0.9, 1.1), t, t * rng.randf_range(0.85, 1.0)))
	return mi


# --------------------------------------------------------------------------- floodlights

## Floodlight pole at [param base] aiming at [param aim]. Returns the root node.
func floodlight(base: Vector3, height: float, aim: Vector3, shadows: bool, energy: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Floodlight"
	root.position = base
	var kit := ArenaMeshKit.new()
	kit.cylinder(0.11, 0.2, height, _x(Vector3(0, height * 0.5, 0)), mat_galv, 10)
	kit.cylinder(0.32, 0.36, 0.5, _x(Vector3(0, 0.25, 0)), mat_concrete, 8)
	kit.box(Vector3(0.04, height * 0.8, 0.04), _x(Vector3(0.18, height * 0.45, 0)), mat_galv)
	root.add_child(_mi(kit.build(), "Pole"))

	var head := Node3D.new()
	head.name = "Head"
	root.add_child(head)
	head.position = Vector3(0, height, 0)
	var aim_dir := (aim - (base + head.position)).normalized()
	head.basis = Basis.looking_at(aim_dir, Vector3.UP)

	var hk := ArenaMeshKit.new()
	# Frame, lamp housings in a 3 x 2 grid, glowing lenses on the -Z (front) face.
	hk.box(Vector3(1.9, 0.08, 0.08), _x(Vector3(0, 0.42, 0.18)), mat_galv)
	hk.box(Vector3(1.9, 0.08, 0.08), _x(Vector3(0, -0.42, 0.18)), mat_galv)
	hk.box(Vector3(0.08, 0.9, 0.08), _x(Vector3(0, 0, 0.2)), mat_galv)
	for ix in 3:
		for iy in 2:
			var p := Vector3((ix - 1) * 0.6, (iy - 0.5) * 0.48, 0)
			hk.box(Vector3(0.54, 0.42, 0.22), _x(p), mat_dark_metal)
			hk.box(Vector3(0.46, 0.34, 0.02), _x(p + Vector3(0, 0, -0.115)), mat_flood_lens)
	head.add_child(_mi(hk.build(), "Lamps"))

	var spot := SpotLight3D.new()
	spot.name = "Spot"
	spot.position = Vector3(0, 0, -0.3)
	spot.light_color = Color(1.0, 0.95, 0.88)
	spot.light_energy = energy
	spot.spot_range = 34.0
	spot.spot_angle = 44.0
	spot.spot_angle_attenuation = 0.6
	spot.spot_attenuation = 1.0
	spot.light_specular = 0.6
	spot.shadow_enabled = shadows
	spot.shadow_bias = 0.04
	spot.shadow_normal_bias = 1.2
	spot.shadow_blur = 1.5
	spot.light_volumetric_fog_energy = 0.0
	head.add_child(spot)

	# Fake volumetric beam.
	var beam_len := (aim - (base + head.position)).length() * 1.05
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = beam_len * tan(deg_to_rad(30.0))
	cyl.height = beam_len
	cyl.radial_segments = 24
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var bm := ShaderMaterial.new()
	bm.shader = BeamShader
	bm.set_shader_parameter("length_m", beam_len)
	bm.set_shader_parameter("intensity", 0.1)
	cyl.material = bm
	var beam := _mi(cyl, "Beam", false)
	beam.rotation_degrees = Vector3(90, 0, 0)
	beam.position = Vector3(0, 0, -beam_len * 0.5 - 0.1)
	beam.extra_cull_margin = 4.0
	head.add_child(beam)
	return root


# --------------------------------------------------------------------------- lamp posts

func lamp_post(pos: Vector3, with_light: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "LampPost"
	root.position = pos
	var kit := ArenaMeshKit.new()
	kit.cylinder(0.045, 0.07, 3.4, _x(Vector3(0, 1.7, 0)), mat_dark_metal, 8)
	kit.cylinder(0.12, 0.14, 0.3, _x(Vector3(0, 0.15, 0)), mat_dark_metal, 8)
	kit.cylinder(0.02, 0.2, 0.16, _x(Vector3(0, 3.82, 0)), mat_dark_metal, 8)
	kit.cylinder(0.12, 0.08, 0.32, _x(Vector3(0, 3.58, 0)), mat_lamp_glass, 8)
	kit.cylinder(0.08, 0.08, 0.04, _x(Vector3(0, 3.41, 0)), mat_dark_metal, 8)
	root.add_child(_mi(kit.build(), "Post"))
	if with_light:
		var omni := OmniLight3D.new()
		omni.position = Vector3(0, 3.5, 0)
		omni.light_color = Color(1.0, 0.7, 0.42)
		omni.light_energy = 2.2
		omni.omni_range = 8.0
		omni.omni_attenuation = 1.4
		omni.shadow_enabled = false
		omni.light_volumetric_fog_energy = 0.0
		root.add_child(omni)
	return root


# --------------------------------------------------------------------------- fence

## Chain-link fence around a rectangle (half extents hx, hz). The side fences step down to
## near_height toward the +z end, which is in front of the broadcast camera.
func fence(hx: float, hz: float, height: float, near_height: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Fence"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector3] = [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	var posts := ArenaMeshKit.new()
	for e in 4:
		var a := corners[e]
		var b := corners[(e + 1) % 4]
		var along := 0.0
		var seg := a.distance_to(b)
		var steps := maxi(1, int(ceil(seg)))
		for i in steps:
			var p0 := a.lerp(b, float(i) / float(steps))
			var p1 := a.lerp(b, float(i + 1) / float(steps))
			var l := p0.distance_to(p1)
			var h0 := _fence_height_at(p0, hz, height, near_height)
			var h1 := _fence_height_at(p1, hz, height, near_height)
			var v: Array[Vector3] = [p0, p1, p1 + Vector3(0, h1, 0), p0 + Vector3(0, h0, 0)]
			var uv: Array[Vector2] = [Vector2(along, 0), Vector2(along + l, 0), Vector2(along + l, h1), Vector2(along, h0)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv(uv[k])
				st.add_vertex(v[k])
			along += l
		var n := int(ceil(seg / 3.0))
		var prev_top := Vector3.ZERO
		for i in n + 1:
			var p := a.lerp(b, float(i) / float(n))
			var hp := _fence_height_at(p, hz, height, near_height)
			posts.cylinder(0.035, 0.035, hp + 0.05, _x(Vector3(p.x, (hp + 0.05) * 0.5, p.z)), mat_galv, 8)
			var top := Vector3(p.x, hp, p.z)
			if i > 0:
				_rail(posts, prev_top, top)
				_rail(posts, Vector3(prev_top.x, 0.08, prev_top.z), Vector3(top.x, 0.08, top.z))
			prev_top = top
	st.generate_normals()
	var wall := _mi(st.commit(), "ChainLink", false)
	wall.material_override = mat_fence
	root.add_child(wall)
	root.add_child(_mi(posts.build(), "Posts"))
	return root


static func _fence_height_at(p: Vector3, hz: float, height: float, near_height: float) -> float:
	var t := clampf((p.z - (hz - 4.0)) / 3.0, 0.0, 1.0)
	return lerpf(height, near_height, t)


func _rail(kit: ArenaMeshKit, p0: Vector3, p1: Vector3) -> void:
	var y := (p1 - p0).normalized()
	var x := y.cross(Vector3.UP)
	if x.length_squared() < 1e-4:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y)
	kit.cylinder(0.022, 0.022, p0.distance_to(p1), Transform3D(Basis(x, y, z), (p0 + p1) * 0.5), mat_galv, 6)


# --------------------------------------------------------------------------- skyline

## Distant city blocks around the horizon as one mesh (one draw call).
## Denser and taller behind the far end of the court (what the broadcast camera sees).
func skyline(rng: RandomNumberGenerator) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for _i in 150:
		var ang := rng.randf_range(-1.2, 1.2) if rng.randf() < 0.55 else rng.randf() * TAU
		var behind := maxf(0.0, cos(ang))
		var dist := rng.randf_range(240.0, 380.0)
		var c := Vector3(sin(ang) * dist, 0, -cos(ang) * dist)
		var w := rng.randf_range(14.0, 34.0)
		var d := rng.randf_range(14.0, 30.0)
		var h := rng.randf_range(10.0, 30.0) + behind * behind * rng.randf_range(0.0, 26.0)
		if rng.randf() < 0.06:
			h += 50.0
		var col := Color(rng.randf(), rng.randf_range(0.03, 0.22), 1.0)
		_building(st, c - Vector3(0, 2.0, 0), w, d, h + 2.0, rng.randf() * TAU, col)
	var mat := ShaderMaterial.new()
	mat.shader = SkylineShader
	var mi := _mi(st.commit(), "Skyline", false)
	mi.material_override = mat
	return mi


func _building(st: SurfaceTool, c: Vector3, w: float, d: float, h: float, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hx := w * 0.5
	var hz := d * 0.5
	var corners: Array[Vector3] = [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	var wc: Array[Vector3] = []
	for k in 4:
		wc.append(c + b * corners[k])
	for e in 4:
		var a := wc[e]
		var bb := wc[(e + 1) % 4]
		var l := a.distance_to(bb)
		var n := (bb - a).cross(Vector3.UP).normalized()
		var v: Array[Vector3] = [a, bb, bb + Vector3(0, h, 0), a + Vector3(0, h, 0)]
		var uv: Array[Vector2] = [Vector2(0, 0), Vector2(l, 0), Vector2(l, h), Vector2(0, h)]
		for k: int in [0, 2, 1, 0, 3, 2]:
			st.set_color(col)
			st.set_normal(n)
			st.set_uv(uv[k])
			st.add_vertex(v[k])
	var roof_col := Color(col.r, col.g, 0.0)
	for k: int in [0, 2, 1, 0, 3, 2]:
		st.set_color(roof_col)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2.ZERO)
		st.add_vertex(wc[k] + Vector3(0, h, 0))


# --------------------------------------------------------------------------- forest ring

## Dark low-poly conifer silhouettes between the park and the city.
func forest_ring(rng: RandomNumberGenerator, count: int) -> MeshInstance3D:
	var kit := ArenaMeshKit.new()
	for _i in count:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(55.0, 110.0)
		var p := Vector3(sin(ang) * dist, 0, cos(ang) * dist)
		var h := rng.randf_range(7.0, 15.0) * (0.7 + dist / 110.0 * 0.5)
		var r := h * rng.randf_range(0.22, 0.32)
		kit.cylinder(0.0, r, h, _x(p + Vector3(0, h * 0.5, 0), Vector3(0, rng.randf() * 60.0, 0)), mat_forest, 6)
		if rng.randf() < 0.5:
			var r2 := rng.randf_range(2.5, 4.5)
			kit.sphere(r2, r2 * 1.6, _x(p + Vector3(rng.randf_range(-3, 3), r2 * 0.9, rng.randf_range(-3, 3))), mat_forest, 7, 4)
	return _mi(kit.build(), "Forest", false)
