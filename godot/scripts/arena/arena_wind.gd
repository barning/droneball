class_name ArenaWind
extends Node3D
## Everything in the park that shows the wind (reads the Wind autoload every frame):
##   • windsocks on the far floodlight poles and three flags behind the far fence
##     (vertex-shader cloth, yawed downwind, drooping when calm)
##   • tree sway / lean (foliage material uniforms)
##   • a few leaves drifting across the court, more in gusts (one GPUParticles3D)

const ClothShader := preload("res://shaders/wind_cloth.gdshader")
const FULL_WIND := 5.5            ## m/s that counts as "fully streaming" for the cloth

var foliage_materials: Array[ShaderMaterial] = []

var _cloth_mat: ShaderMaterial
var _cloth_nodes: Array[Node3D] = []
var _cloth_yaw := 0.0
var _leaves: GPUParticles3D
var _leaf_pm: ParticleProcessMaterial
var _t := 0.0


func build(props: ArenaProps, fence_hx: float, fence_hz: float, far_flood_z: float, far_flood_h: float) -> void:
	foliage_materials = [props.mat_foliage, props.mat_conifer]
	_cloth_mat = ShaderMaterial.new()
	_cloth_mat.shader = ClothShader

	# Windsocks on the far floodlight poles, on a short arm pointing away from the court.
	for sx: float in [-1.0, 1.0]:
		var pole := Vector3(sx * (fence_hx + 0.9), 0, far_flood_z)
		var kit := ArenaMeshKit.new()
		var arm_len := 0.55
		kit.cylinder(0.018, 0.018, arm_len, ArenaMeshKit.xf(Vector3(sx * (0.12 + arm_len * 0.5), far_flood_h - 1.4, 0), Vector3(0, 0, 90)), props.mat_galv, 6)
		kit.cylinder(0.02, 0.02, 0.36, ArenaMeshKit.xf(Vector3(sx * (0.12 + arm_len), far_flood_h - 1.4, 0)), props.mat_galv, 6)
		var bracket := MeshInstance3D.new()
		bracket.name = "WindsockArm"
		bracket.mesh = kit.build()
		bracket.position = pole
		add_child(bracket)
		var sock := _cloth(_windsock_mesh(1.15, 0.17, 0.09), 1.15, Color(1.0, 0.42, 0.12), Color(0.95, 0.95, 0.92), 5.0)
		sock.name = "Windsock"
		sock.position = pole + Vector3(sx * (0.12 + arm_len), far_flood_h - 1.4 + 0.08, 0)
		add_child(sock)

	# Three flags behind the far fence, right of the scoreboard.
	var flags: Array = [
		[Vector3(0.0, 0, -(fence_hz + 1.3)), 6.6, Color(0.95, 0.95, 0.93), Color(0.12, 0.45, 0.3)],
		[Vector3(-1.1, 0, -(fence_hz + 1.3)), 6.0, Court.COLOR_SIDE_POS, Color(0.05, 0.1, 0.2)],
		[Vector3(1.1, 0, -(fence_hz + 1.3)), 6.0, Court.COLOR_SIDE_NEG, Color(0.18, 0.06, 0.03)],
	]
	var pole_kit := ArenaMeshKit.new()
	for f: Array in flags:
		var base: Vector3 = f[0]
		var h: float = f[1]
		pole_kit.cylinder(0.035, 0.05, h, ArenaMeshKit.xf(base + Vector3(0, h * 0.5, 0)), props.mat_galv, 8)
		pole_kit.sphere(0.06, 0.12, ArenaMeshKit.xf(base + Vector3(0, h + 0.04, 0)), props.mat_galv, 8, 4)
		var flag := _cloth(_flag_mesh(1.3, 0.82), 1.3, f[2], f[3], 0.0)
		flag.name = "Flag"
		flag.position = base + Vector3(0, h - 0.5, 0)
		add_child(flag)
	var poles := MeshInstance3D.new()
	poles.name = "FlagPoles"
	poles.mesh = pole_kit.build()
	add_child(poles)

	_build_leaves()


func _cloth(mesh: Mesh, length: float, a: Color, b: Color, stripes: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _cloth_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = length
	mi.set_instance_shader_parameter("cloth_length", length)
	mi.set_instance_shader_parameter("color_a", a)
	mi.set_instance_shader_parameter("color_b", b)
	mi.set_instance_shader_parameter("stripes", stripes)
	mi.set_instance_shader_parameter("seed", randf())
	_cloth_nodes.append(mi)
	return mi


## Subdivided flag in the xy plane, hoist at x = 0, extending to +x, centred on y = 0.
static func _flag_mesh(length: float, height: float) -> ArrayMesh:
	var pm := PlaneMesh.new()
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = Vector2(length, height)
	pm.subdivide_width = 14
	pm.subdivide_depth = 5
	pm.center_offset = Vector3(length * 0.5, 0, 0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(pm, 0, Transform3D.IDENTITY)
	return st.commit()


## Cone along +x from the mouth (x = 0) to the tail.
static func _windsock_mesh(length: float, mouth: float, tail: float) -> ArrayMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = tail
	cm.bottom_radius = mouth
	cm.height = length
	cm.radial_segments = 10
	cm.rings = 8
	cm.cap_top = false
	cm.cap_bottom = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# CylinderMesh is along +y; rotate -90° about z so +y → +x, then shift the mouth to x = 0.
	st.append_from(cm, 0, Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(length * 0.5, 0, 0)))
	return st.commit()


func _build_leaves() -> void:
	_leaves = GPUParticles3D.new()
	_leaves.name = "Leaves"
	_leaves.amount = 70
	_leaves.lifetime = 6.0
	_leaves.preprocess = 4.0
	_leaves.randomness = 0.5
	_leaves.position = Vector3(0, 3.2, -2.0)
	_leaves.visibility_aabb = AABB(Vector3(-30, -5, -30), Vector3(60, 12, 60))
	_leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_leaf_pm = ParticleProcessMaterial.new()
	_leaf_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_leaf_pm.emission_box_extents = Vector3(13.0, 2.6, 16.0)
	_leaf_pm.direction = Vector3(1, 0, 0)
	_leaf_pm.spread = 25.0
	_leaf_pm.initial_velocity_min = 0.5
	_leaf_pm.initial_velocity_max = 1.0
	_leaf_pm.gravity = Vector3(0, -0.45, 0)
	_leaf_pm.angle_min = -180.0
	_leaf_pm.angle_max = 180.0
	_leaf_pm.angular_velocity_min = -220.0
	_leaf_pm.angular_velocity_max = 220.0
	_leaf_pm.scale_min = 0.7
	_leaf_pm.scale_max = 1.3
	_leaf_pm.turbulence_enabled = true
	_leaf_pm.turbulence_noise_strength = 1.2
	_leaf_pm.turbulence_noise_scale = 4.0
	_leaf_pm.turbulence_influence_min = 0.05
	_leaf_pm.turbulence_influence_max = 0.12
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.32, 0.1))
	ramp.set_color(1, Color(0.75, 0.6, 0.2))
	ramp.add_point(0.5, Color(0.42, 0.2, 0.08))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	_leaf_pm.color_initial_ramp = gt
	var fade := Curve.new()
	fade.add_point(Vector2(0.0, 0.0))
	fade.add_point(Vector2(0.1, 1.0))
	fade.add_point(Vector2(0.85, 1.0))
	fade.add_point(Vector2(1.0, 0.0))
	var fade_tex := CurveTexture.new()
	fade_tex.curve = fade
	_leaf_pm.scale_curve = fade_tex
	_leaves.process_material = _leaf_pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.06)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _leaf_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.9
	quad.material = mat
	_leaves.draw_pass_1 = quad
	add_child(_leaves)


static func _leaf_texture() -> ImageTexture:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / n * 2.0 - 1.0
			var v := (float(y) + 0.5) / n * 2.0 - 1.0
			# leaf: ellipse pinched at both ends, with a darker midrib
			var w := 0.55 * (1.0 - u * u)
			var inside := absf(v) < w
			var shade := 1.0 - 0.35 * float(absf(v) < 0.06) - 0.15 * absf(v)
			img.set_pixel(x, y, Color(shade, shade, shade, 1.0 if inside else 0.0))
	return ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	_t += delta
	var wv: Vector3 = Wind.velocity
	var g: float = Wind.gust
	var spd := wv.length()
	for m in foliage_materials:
		m.set_shader_parameter("wind_vec", Vector2(wv.x, wv.z))
		m.set_shader_parameter("gust", g)
	_cloth_mat.set_shader_parameter("wind", clampf(spd / FULL_WIND, 0.0, 1.0))
	_cloth_mat.set_shader_parameter("gust", g)
	if spd > 0.3:
		var want := atan2(-wv.z, wv.x)
		_cloth_yaw = lerp_angle(_cloth_yaw, want, clampf(delta * 1.5, 0.0, 1.0))
	for i in _cloth_nodes.size():
		var n := _cloth_nodes[i]
		n.rotation.y = _cloth_yaw + 0.08 * sin(_t * (1.3 + 0.2 * i) + i * 2.0) * (0.3 + g)

	if spd > 0.05:
		_leaf_pm.direction = Vector3(wv.x, 0.15, wv.z).normalized()
	_leaf_pm.initial_velocity_min = spd * 0.6
	_leaf_pm.initial_velocity_max = spd * 1.0 + 0.2
	_leaves.amount_ratio = clampf(0.12 + 0.88 * g + spd * 0.03, 0.05, 1.0) if Wind.enabled else 0.06
