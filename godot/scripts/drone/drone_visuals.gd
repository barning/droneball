class_name DroneVisuals
extends Node3D
## Procedural look of the Drone: icosahedral carbon cage, X-frame, 4 spinning props with blur
## discs, LED ring + glow, blob shadow, touchdown marker and a faint flight trail.
## Child of Drone; reads its state every frame. No gameplay logic here.

const LED_RED := Color(1.0, 0.12, 0.08)
const PROP_RADIUS := 0.055
const MOTOR_OFFSET := 0.088
const TRAIL_POINTS := 26
const TRAIL_LIFE := 0.38

const MARKER_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float urgency = 0.0;
uniform float phase = 0.0;
uniform float intensity = 1.0;
float ring(float r, float c, float w) { return 1.0 - smoothstep(0.0, w, abs(r - c)); }
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float a = ring(r, 0.80, 0.045);
	float ph = fract(phase);
	a += ring(r, 0.80 - ph * 0.66, 0.06) * (1.0 - ph) * (0.55 + urgency);
	a += (1.0 - smoothstep(0.07, 0.13, r)) * (0.7 + 0.5 * urgency);
	float ang = atan(uv.y, uv.x);
	float ticks = smoothstep(0.93, 0.985, abs(cos(ang * 2.0))) * step(0.86, r) * step(r, 0.99);
	a += ticks * (0.6 + 0.6 * urgency);
	a += (1.0 - smoothstep(0.0, 0.85, r)) * 0.10 * (0.4 + urgency);
	a *= step(r, 1.0);
	ALBEDO = tint.rgb * intensity;
	ALPHA = clamp(a, 0.0, 1.0);
}
"""

var drone: Drone

var _body: Node3D
var _props: Array[Node3D] = []
var _blades: Array[MeshInstance3D] = []
var _prop_angle: PackedFloat32Array = PackedFloat32Array([0.0, 1.3, 2.1, 0.7])
var _led_mat: StandardMaterial3D
var _blur_mat: StandardMaterial3D
var _halo_mat: StandardMaterial3D
var _shadow_mat: StandardMaterial3D
var _marker_mat: ShaderMaterial
var _trail_mat: StandardMaterial3D
var _light: OmniLight3D
var _halo: MeshInstance3D
var _shadow: MeshInstance3D
var _marker: MeshInstance3D
var _trail: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _trail_pts: Array[Vector3] = []
var _trail_age: PackedFloat32Array = PackedFloat32Array()

var _orient := Quaternion.IDENTITY
var _yaw := 0.0
var _yaw_rate := 0.6
var _tumble_axis := Vector3.RIGHT
var _tumble_angle := 0.0
var _spin := 0.0            ## smoothed prop angular speed (rad/s)
var _thrust_n := 0.0        ## smoothed thrust / hover thrust
var _marker_phase := 0.0
var _flash := 0.0
var _bump := 0.0
var _vis_time := 0.0


func _ready() -> void:
	drone = get_parent() as Drone
	_build()


# ---- hooks from Drone -------------------------------------------------------------

func on_strike(_side: int, kind: String) -> void:
	_flash = 1.0
	_yaw_rate += (7.0 if kind == "smash" else 4.0) * (1.0 if randf() < 0.5 else -1.0)
	_trail_pts.clear()
	_trail_age.resize(0)


func on_net() -> void:
	_tumble_axis = Vector3(randf_range(-1, 1), randf_range(-0.3, 0.3), randf_range(-1, 1)).normalized()
	if _tumble_axis.length() < 0.1:
		_tumble_axis = Vector3.RIGHT
	_flash = 0.6


func on_bump() -> void:
	_bump = 1.0


func refresh_now() -> void:
	_update_led(0.0)


# ---- build ------------------------------------------------------------------------

func _build() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	var carbon := StandardMaterial3D.new()
	carbon.albedo_color = Color(0.035, 0.037, 0.042)
	carbon.metallic = 0.25
	carbon.roughness = 0.38
	carbon.rim_enabled = true
	carbon.rim = 0.25
	carbon.rim_tint = 0.5

	var cage := MeshInstance3D.new()
	cage.name = "Cage"
	cage.mesh = _make_cage_mesh(Drone.CAGE_RADIUS, 0.0065)
	cage.material_override = carbon
	_body.add_child(cage)

	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = Color(0.2, 0.2, 0.2)
	_led_mat.emission_enabled = true
	_led_mat.emission = Court.COLOR_NEUTRAL
	_led_mat.emission_energy_multiplier = 3.0
	_led_mat.roughness = 0.4

	var ring := MeshInstance3D.new()
	ring.name = "LedRing"
	var tm := TorusMesh.new()
	tm.inner_radius = Drone.CAGE_RADIUS - 0.012
	tm.outer_radius = Drone.CAGE_RADIUS + 0.008
	tm.rings = 48
	tm.ring_segments = 8
	ring.mesh = tm
	ring.material_override = _led_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(ring)

	# X-frame
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.11, 0.115, 0.13)
	frame_mat.metallic = 0.3
	frame_mat.roughness = 0.45
	for i in 2:
		var arm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(MOTOR_OFFSET * 2.0 * sqrt(2.0) + 0.02, 0.007, 0.016)
		arm.mesh = bm
		arm.material_override = frame_mat
		arm.rotation.y = PI * 0.25 + PI * 0.5 * i
		_body.add_child(arm)

	var core := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.07, 0.028, 0.06)
	core.mesh = cbm
	core.material_override = frame_mat
	core.position.y = 0.012
	_body.add_child(core)

	var battery := MeshInstance3D.new()
	var bbm := BoxMesh.new()
	bbm.size = Vector3(0.05, 0.018, 0.032)
	battery.mesh = bbm
	var bat_mat := StandardMaterial3D.new()
	bat_mat.albedo_color = Color(0.85, 0.85, 0.9)
	bat_mat.roughness = 0.6
	battery.material_override = bat_mat
	battery.position.y = 0.035
	_body.add_child(battery)

	# downward range sensor / laser
	var sensor := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.009
	sm.height = 0.018
	sensor.mesh = sm
	var sens_mat := StandardMaterial3D.new()
	sens_mat.albedo_color = Color.BLACK
	sens_mat.emission_enabled = true
	sens_mat.emission = Color(1.0, 0.15, 0.1)
	sens_mat.emission_energy_multiplier = 4.0
	sensor.material_override = sens_mat
	sensor.position.y = -0.004
	_body.add_child(sensor)

	# underglow strip in LED colour
	var glow := MeshInstance3D.new()
	var gcm := CylinderMesh.new()
	gcm.top_radius = 0.03
	gcm.bottom_radius = 0.03
	gcm.height = 0.004
	gcm.radial_segments = 16
	glow.mesh = gcm
	glow.material_override = _led_mat
	glow.position.y = -0.003
	_body.add_child(glow)

	# motors + props
	var motor_mat := StandardMaterial3D.new()
	motor_mat.albedo_color = Color(0.5, 0.52, 0.56)
	motor_mat.metallic = 0.9
	motor_mat.roughness = 0.25
	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.12, 0.12, 0.14)
	blade_mat.roughness = 0.5
	_blur_mat = StandardMaterial3D.new()
	_blur_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blur_mat.albedo_color = Color(0.55, 0.6, 0.7, 0.0)
	_blur_mat.roughness = 0.3
	_blur_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_blur_mat.albedo_texture = _make_radial_texture(
		PackedColorArray([Color(1, 1, 1, 0.15), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.0)]),
		PackedFloat32Array([0.0, 0.45, 0.88, 1.0]))
	var blur_quad := QuadMesh.new()
	blur_quad.size = Vector2(PROP_RADIUS * 2.0, PROP_RADIUS * 2.0)
	blur_quad.orientation = PlaneMesh.FACE_Y
	for i in 4:
		var sx := 1.0 if (i == 0 or i == 3) else -1.0
		var sz := 1.0 if i < 2 else -1.0
		var mp := Vector3(sx * MOTOR_OFFSET, 0.0, sz * MOTOR_OFFSET)
		var motor := MeshInstance3D.new()
		var mcm := CylinderMesh.new()
		mcm.top_radius = 0.011
		mcm.bottom_radius = 0.012
		mcm.height = 0.02
		mcm.radial_segments = 12
		motor.mesh = mcm
		motor.material_override = motor_mat
		motor.position = mp + Vector3(0, 0.008, 0)
		_body.add_child(motor)

		var prop := Node3D.new()
		prop.position = mp + Vector3(0, 0.021, 0)
		_body.add_child(prop)
		_props.append(prop)
		var blade := MeshInstance3D.new()
		var blm := BoxMesh.new()
		blm.size = Vector3(PROP_RADIUS * 2.0, 0.0025, 0.013)
		blade.mesh = blm
		blade.material_override = blade_mat
		blade.rotation.x = 0.12
		prop.add_child(blade)
		_blades.append(blade)
		var disc := MeshInstance3D.new()
		disc.mesh = blur_quad
		disc.material_override = _blur_mat
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.position = mp + Vector3(0, 0.022, 0)
		_body.add_child(disc)

	# glow light + halo (not tilted)
	_light = OmniLight3D.new()
	_light.name = "Glow"
	_light.omni_range = 2.2
	_light.omni_attenuation = 1.6
	_light.light_energy = 0.9
	_light.shadow_enabled = false
	add_child(_light)

	_halo_mat = StandardMaterial3D.new()
	_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_halo_mat.disable_fog = true
	_halo_mat.albedo_texture = _make_radial_texture(
		PackedColorArray([Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.0)]),
		PackedFloat32Array([0.0, 0.35, 1.0]))
	_halo = MeshInstance3D.new()
	_halo.name = "Halo"
	var hq := QuadMesh.new()
	hq.size = Vector2(1.0, 1.0)
	_halo.mesh = hq
	_halo.material_override = _halo_mat
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halo)

	# blob shadow
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_shadow_mat.albedo_color = Color(0, 0, 0, 0.7)
	_shadow_mat.albedo_texture = _make_radial_texture(
		PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)]),
		PackedFloat32Array([0.0, 0.4, 1.0]))
	_shadow = MeshInstance3D.new()
	_shadow.name = "BlobShadow"
	var sq := QuadMesh.new()
	sq.size = Vector2(1.0, 1.0)
	sq.orientation = PlaneMesh.FACE_Y
	_shadow.mesh = sq
	_shadow.material_override = _shadow_mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.top_level = true
	add_child(_shadow)

	# touchdown marker
	var sh := Shader.new()
	sh.code = MARKER_SHADER
	_marker_mat = ShaderMaterial.new()
	_marker_mat.shader = sh
	_marker = MeshInstance3D.new()
	_marker.name = "TouchdownMarker"
	var mq := QuadMesh.new()
	mq.size = Vector2(1.1, 1.1)
	mq.orientation = PlaneMesh.FACE_Y
	_marker.mesh = mq
	_marker.material_override = _marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.top_level = true
	_marker.visible = false
	add_child(_marker)

	# trail ribbon
	_trail_mat = StandardMaterial3D.new()
	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_mat.vertex_color_use_as_albedo = true
	_trail_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_trail_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.name = "Trail"
	_trail.mesh = _trail_mesh
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	add_child(_trail)

	_update_led(0.0)


static func _make_radial_texture(colors: PackedColorArray, offsets: PackedFloat32Array) -> GradientTexture2D:
	var grad := Gradient.new()
	grad.offsets = offsets
	grad.colors = colors
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	return tex


## Geodesic (frequency-2 icosahedron) cage made of thin tubes.
static func _make_cage_mesh(radius: float, tube: float) -> ArrayMesh:
	var phi := (1.0 + sqrt(5.0)) * 0.5
	var verts: Array[Vector3] = []
	for a in [-1.0, 1.0]:
		for b in [-phi, phi]:
			verts.append(Vector3(0, a, b))
			verts.append(Vector3(a, b, 0))
			verts.append(Vector3(b, 0, a))
	var faces: Array[PackedInt32Array] = []
	var n := verts.size()
	for i in n:
		for j in range(i + 1, n):
			if absf(verts[i].distance_to(verts[j]) - 2.0) > 0.01:
				continue
			for k in range(j + 1, n):
				if absf(verts[i].distance_to(verts[k]) - 2.0) < 0.01 and absf(verts[j].distance_to(verts[k]) - 2.0) < 0.01:
					faces.append(PackedInt32Array([i, j, k]))
	var edges := {}
	for f in faces:
		var a: Vector3 = verts[f[0]].normalized()
		var b: Vector3 = verts[f[1]].normalized()
		var c: Vector3 = verts[f[2]].normalized()
		var ab := (a + b).normalized()
		var bc := (b + c).normalized()
		var ca := (c + a).normalized()
		for e in [[a, ab], [ab, b], [b, bc], [bc, c], [c, ca], [ca, a], [ab, bc], [bc, ca], [ca, ab]]:
			var p: Vector3 = e[0]
			var q: Vector3 = e[1]
			var key := str((p + q).snapped(Vector3(0.001, 0.001, 0.001)))
			edges[key] = [p * radius, q * radius]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 5
	for key: String in edges:
		var e: Array = edges[key]
		var p0: Vector3 = e[0]
		var p1: Vector3 = e[1]
		var d := (p1 - p0).normalized()
		var u := d.cross(Vector3.UP)
		if u.length() < 0.1:
			u = d.cross(Vector3.RIGHT)
		u = u.normalized()
		var v := d.cross(u).normalized()
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var n0 := u * cos(a0) + v * sin(a0)
			var n1 := u * cos(a1) + v * sin(a1)
			st.set_normal(n0); st.add_vertex(p0 + n0 * tube)
			st.set_normal(n1); st.add_vertex(p0 + n1 * tube)
			st.set_normal(n1); st.add_vertex(p1 + n1 * tube)
			st.set_normal(n0); st.add_vertex(p0 + n0 * tube)
			st.set_normal(n1); st.add_vertex(p1 + n1 * tube)
			st.set_normal(n0); st.add_vertex(p1 + n0 * tube)
	return st.commit()


# ---- per frame --------------------------------------------------------------------

func _process(delta: float) -> void:
	if drone == null:
		return
	_vis_time += delta
	_flash = maxf(_flash - delta * 3.0, 0.0)
	_bump = maxf(_bump - delta * 4.0, 0.0)
	_update_attitude(delta)
	_update_props(delta)
	_update_led(delta)
	_update_ground(delta)
	_update_trail(delta)


func thrust_ratio() -> float:
	return _thrust_n


func _update_attitude(delta: float) -> void:
	var st := drone.state
	var thrust := drone.accel + Vector3(0, Drone.GRAVITY, 0)
	# a real quad also tilts into its velocity to fight drag
	thrust += Vector3(drone.velocity.x, 0, drone.velocity.z) * 0.45
	if st == Drone.State.PARKED:
		thrust = Vector3(0, 0.0, 0)
	var tn := thrust.length() / Drone.GRAVITY
	_thrust_n = lerpf(_thrust_n, tn, 1.0 - exp(-delta * 10.0))

	var up := Vector3.UP
	if st != Drone.State.PARKED:
		up = Vector3(thrust.x, maxf(thrust.y, 4.0), thrust.z).normalized()
		var tilt := up.angle_to(Vector3.UP)
		var max_tilt := deg_to_rad(38.0)
		if tilt > max_tilt:
			var axis := Vector3.UP.cross(up).normalized()
			up = Vector3.UP.rotated(axis, max_tilt)
	_yaw_rate = lerpf(_yaw_rate, 0.0 if st == Drone.State.PARKED else 0.6, 1.0 - exp(-delta * 1.2))
	_yaw = wrapf(_yaw + _yaw_rate * delta, -PI, PI)
	var tilt_q := Quaternion(Vector3.UP, up) if up.distance_to(Vector3.UP) > 0.0001 else Quaternion.IDENTITY
	var target := tilt_q * Quaternion(Vector3.UP, _yaw)
	_orient = _orient.slerp(target, 1.0 - exp(-delta * 12.0))
	if drone.tumble_left > 0.0:
		_tumble_angle += delta * 11.0
	else:
		_tumble_angle = lerpf(_tumble_angle, roundf(_tumble_angle / TAU) * TAU, 1.0 - exp(-delta * 6.0))
	var q := _orient
	if absf(_tumble_angle) > 0.001:
		q = Quaternion(_tumble_axis, _tumble_angle) * q
	_body.quaternion = q.normalized()
	# micro wobble while hovering, a squash on floor bumps
	var wob := 0.0 if st == Drone.State.PARKED else 1.0
	_body.position = Vector3(sin(_vis_time * 9.1) * 0.002, sin(_vis_time * 7.3) * 0.003 - _bump * 0.02, cos(_vis_time * 8.3) * 0.002) * wob


func _update_props(delta: float) -> void:
	var target := 0.0
	if drone.state != Drone.State.PARKED:
		target = 90.0 + 150.0 * clampf(_thrust_n, 0.0, 3.0) + 220.0 * drone.strike_kick
	elif drone.velocity.length() > 0.01:
		target = 60.0
	_spin = lerpf(_spin, target, 1.0 - exp(-delta * (6.0 if target > _spin else 1.5)))
	for i in _props.size():
		var dir := 1.0 if (i % 2) == 0 else -1.0
		# at high speed the blades strobe, but they are hidden and the blur disc takes over
		_prop_angle[i] = wrapf(_prop_angle[i] + dir * _spin * delta, -PI, PI)
		_props[i].rotation.y = _prop_angle[i]
	var blur := clampf((_spin - 25.0) / 90.0, 0.0, 1.0)
	_blur_mat.albedo_color.a = 0.55 * blur
	for b in _blades:
		b.visible = blur < 0.85


func _led_color() -> Color:
	return Court.side_color(drone.last_hitter_side)


func _update_led(_delta: float) -> void:
	if _led_mat == null or drone == null:
		return
	var col := _led_color()
	var energy := 3.0
	if drone.state == Drone.State.DEAD:
		var on := fmod(_vis_time, 0.5) < 0.28
		col = LED_RED
		energy = 4.0 if on else 0.25
	elif drone.state == Drone.State.PARKED:
		energy = 1.0 + 0.6 * sin(_vis_time * 1.5)
	energy += _flash * 6.0
	_led_mat.emission = col
	_led_mat.emission_energy_multiplier = energy
	_led_mat.albedo_color = col * 0.25
	_light.light_color = col
	_light.light_energy = 0.35 * energy
	# the halo is a readability aid for far cameras; fade it out up close
	var cam_fade := 1.0
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam:
		cam_fade = clampf((cam.global_position.distance_to(global_position) - 2.0) / 6.0, 0.0, 1.0)
	_halo.visible = cam_fade > 0.01
	_halo_mat.albedo_color = Color(col.r, col.g, col.b, clampf(0.12 * energy, 0.04, 0.9) * cam_fade)
	var hs := 0.75 + 0.35 * _flash
	_halo.scale = Vector3(hs, hs, hs)


func _update_ground(delta: float) -> void:
	var gp := drone.global_position
	var h := maxf(gp.y, 0.0)
	_shadow.global_position = Vector3(gp.x, 0.012, gp.z)
	var ss := 0.42 + h * 0.18
	_shadow.scale = Vector3(ss, 1.0, ss)
	_shadow_mat.albedo_color.a = clampf(0.9 - h * 0.12, 0.25, 0.9)

	var flying := drone.state == Drone.State.FLIGHT
	_marker.visible = flying
	if flying:
		var ttd := drone.time_to_down()
		var urgency := clampf(1.0 - ttd / 1.4, 0.0, 1.0)
		_marker_phase += delta * (0.8 + urgency * 3.2)
		var dp := drone.predicted_down_point()
		_marker.global_position = Vector3(dp.x, 0.02, dp.z)
		var ms := 1.0 - 0.25 * urgency + 0.06 * sin(_marker_phase * TAU)
		_marker.scale = Vector3(ms, 1.0, ms)
		_marker.rotation.y = _marker_phase * 0.6
		var col := _led_color()
		if drone.will_hit_net():
			col = col.lerp(LED_RED, 0.35)
		_marker_mat.set_shader_parameter("tint", col)
		_marker_mat.set_shader_parameter("urgency", urgency)
		_marker_mat.set_shader_parameter("phase", _marker_phase)
		_marker_mat.set_shader_parameter("intensity", 1.2 + urgency * 1.6)


func _update_trail(delta: float) -> void:
	for i in _trail_age.size():
		_trail_age[i] += delta
	while _trail_age.size() > 0 and _trail_age[0] > TRAIL_LIFE:
		_trail_age.remove_at(0)
		_trail_pts.remove_at(0)
	if drone.state == Drone.State.FLIGHT and drone.velocity.length() > 2.0:
		_trail_pts.append(drone.global_position)
		_trail_age.append(0.0)
		while _trail_pts.size() > TRAIL_POINTS:
			_trail_pts.remove_at(0)
			_trail_age.remove_at(0)
	_trail_mesh.clear_surfaces()
	var n := _trail_pts.size()
	if n < 2:
		return
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	var col := _led_color()
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_mat)
	for i in n:
		var p := _trail_pts[i]
		var d := (_trail_pts[mini(i + 1, n - 1)] - _trail_pts[maxi(i - 1, 0)])
		var view := (cam.global_position - p) if cam else Vector3.UP
		var side := d.cross(view)
		if side.length() < 0.0001:
			side = Vector3.RIGHT
		var life := 1.0 - clampf(_trail_age[i] / TRAIL_LIFE, 0.0, 1.0)
		var w := 0.05 * life
		side = side.normalized() * w
		var c := Color(col.r, col.g, col.b, 0.3 * life * life)
		_trail_mesh.surface_set_color(c)
		_trail_mesh.surface_add_vertex(p - side)
		_trail_mesh.surface_set_color(c)
		_trail_mesh.surface_add_vertex(p + side)
	_trail_mesh.surface_end()
