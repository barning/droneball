class_name LightNet
extends Node3D
## Light-curtain net across z = 0: posts at x = ±Court.NET_HALF_WIDTH, a glowing top cable at
## Court.NET_HEIGHT, emitter boxes on the posts and an additive shader grid. No collision.
## flash(world_pos) makes it pulse (called by Arena on Events.drone_net).

const NetShader := preload("res://shaders/light_net.gdshader")

const CURTAIN_BOTTOM := 0.06
const CABLE_COLOR := Color(0.55, 0.92, 1.0)
const FLASH_COLOR := Color(1.0, 0.16, 0.12)

var _net_mat: ShaderMaterial
var _cable_mat: StandardMaterial3D
var _emitter_mat: StandardMaterial3D
var _flash := 0.0
var _flash_age := 10.0


func _ready() -> void:
	var hw := Court.NET_HALF_WIDTH
	var h := Court.NET_HEIGHT
	var curtain_h := h - CURTAIN_BOTTOM

	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.16, 0.17, 0.19)
	metal.metallic = 0.85
	metal.roughness = 0.32

	var housing := StandardMaterial3D.new()
	housing.albedo_color = Color(0.05, 0.055, 0.065)
	housing.metallic = 0.4
	housing.roughness = 0.4

	_emitter_mat = StandardMaterial3D.new()
	_emitter_mat.albedo_color = Color(0.1, 0.12, 0.14)
	_emitter_mat.emission_enabled = true
	_emitter_mat.emission = CABLE_COLOR
	_emitter_mat.emission_energy_multiplier = 4.0

	_cable_mat = StandardMaterial3D.new()
	_cable_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cable_mat.albedo_color = CABLE_COLOR * 2.2
	_cable_mat.disable_receive_shadows = true

	var kit := ArenaMeshKit.new()
	for sx: float in [-1.0, 1.0]:
		var x := sx * hw
		# Post, base plate, emitter housings top and bottom.
		kit.cylinder(0.045, 0.055, h + 0.12, ArenaMeshKit.xf(Vector3(x, (h + 0.12) * 0.5, 0)), metal, 14)
		kit.cylinder(0.16, 0.18, 0.04, ArenaMeshKit.xf(Vector3(x, 0.02, 0)), metal, 6)
		kit.box(Vector3(0.13, 0.26, 0.13), ArenaMeshKit.xf(Vector3(x, h - 0.02, 0)), housing)
		kit.box(Vector3(0.12, 0.16, 0.12), ArenaMeshKit.xf(Vector3(x, 0.18, 0)), housing)
		# Glowing lens strips facing the court on both faces.
		kit.box(Vector3(0.02, 0.18, 0.08), ArenaMeshKit.xf(Vector3(x - sx * 0.066, h - 0.02, 0)), _emitter_mat)
		kit.box(Vector3(0.02, 0.09, 0.07), ArenaMeshKit.xf(Vector3(x - sx * 0.061, 0.18, 0)), _emitter_mat)
		kit.box(Vector3(0.135, 0.02, 0.135), ArenaMeshKit.xf(Vector3(x, h + 0.12, 0)), _emitter_mat)
	var hw_mesh := MeshInstance3D.new()
	hw_mesh.name = "NetHardware"
	hw_mesh.mesh = kit.build()
	add_child(hw_mesh)

	# Top and bottom cables.
	var cables := ArenaMeshKit.new()
	cables.cylinder(0.011, 0.011, hw * 2.0, ArenaMeshKit.xf(Vector3(0, h, 0), Vector3(0, 0, 90)), _cable_mat, 6)
	cables.cylinder(0.006, 0.006, hw * 2.0, ArenaMeshKit.xf(Vector3(0, CURTAIN_BOTTOM + 0.02, 0), Vector3(0, 0, 90)), _cable_mat, 6)
	var cable_mi := MeshInstance3D.new()
	cable_mi.name = "Cables"
	cable_mi.mesh = cables.build()
	cable_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cable_mi)

	# The curtain itself.
	var quad := QuadMesh.new()
	quad.size = Vector2(hw * 2.0 - 0.1, curtain_h)
	_net_mat = ShaderMaterial.new()
	_net_mat.shader = NetShader
	_net_mat.set_shader_parameter("size", quad.size)
	_net_mat.set_shader_parameter("tint", Color(0.42, 0.82, 1.0))
	_net_mat.set_shader_parameter("flash_tint", FLASH_COLOR)
	quad.material = _net_mat
	var curtain := MeshInstance3D.new()
	curtain.name = "Curtain"
	curtain.mesh = quad
	curtain.position = Vector3(0, CURTAIN_BOTTOM + curtain_h * 0.5, 0)
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(curtain)


## Pulse the curtain red and send a ripple out from [param world_pos].
func flash(world_pos: Vector3) -> void:
	var local := to_local(world_pos)
	_net_mat.set_shader_parameter("hit_pos", Vector2(local.x, clampf(local.y - CURTAIN_BOTTOM, 0.0, Court.NET_HEIGHT)))
	_flash = 1.0
	_flash_age = 0.0


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.01)
	if _flash > 0.0 or _flash_age < 3.0:
		_flash_age += real_dt
		_flash = maxf(0.0, _flash - real_dt * 1.6)
		_net_mat.set_shader_parameter("flash", _flash)
		_net_mat.set_shader_parameter("flash_age", _flash_age)
		var c := CABLE_COLOR.lerp(FLASH_COLOR, _flash)
		_cable_mat.albedo_color = c * (2.2 + 4.0 * _flash)
		_emitter_mat.emission = c
		_emitter_mat.emission_energy_multiplier = 4.0 + 10.0 * _flash
