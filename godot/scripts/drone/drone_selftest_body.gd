extends RefCounted
## Drone + ShotCalc self-test body. Run through drone_selftest.gd (a SceneTree bootstrap),
## so that autoloads (Events) exist before this script compiles.

const DT := 1.0 / 120.0

var drone: Drone
var failures := 0
var checks := 0
var downs: Array = []
var nets: Array = []
var arrivals := 0
var bus_downs := 0
var bus_nets := 0


func run(root: Window) -> int:
	ShotCalc.set_seed(12345)
	drone = (load("res://scenes/drone.tscn") as PackedScene).instantiate() as Drone
	root.add_child(drone)
	drone.set_physics_process(false)
	drone.went_down.connect(func(p: Vector3, s: int, inb: bool) -> void: downs.append([p, s, inb]))
	drone.hit_net.connect(func(p: Vector3) -> void: nets.append(p))
	drone.arrived_for_serve.connect(func() -> void: arrivals += 1)
	Events.drone_down.connect(func(_p: Vector3, _s: int, _i: bool) -> void: bus_downs += 1)
	Events.drone_net.connect(func(_p: Vector3) -> void: bus_nets += 1)
	_run()
	print("")
	if failures == 0:
		print("DRONE SELFTEST: PASS (%d checks)" % checks)
	else:
		print("DRONE SELFTEST: FAIL (%d of %d checks failed)" % [failures, checks])
	drone.queue_free()
	return failures


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("  FAIL: ", msg)


func reset_counts() -> void:
	downs.clear()
	nets.clear()
	arrivals = 0
	bus_downs = 0
	bus_nets = 0


func place(pos: Vector3) -> void:
	drone.global_position = pos
	drone.velocity = Vector3.ZERO
	drone.state = Drone.State.SERVE_HOVER


func step_until_dead(max_t: float) -> float:
	var t := 0.0
	while t < max_t and drone.state == Drone.State.FLIGHT:
		drone.sim_step(DT)
		t += DT
	return t


func shot(side: int, pos: Vector3, aim: Vector2, charge: float, button: String, q: float, mult: float, serve: bool) -> Dictionary:
	return ShotCalc.compute({
		"hitter_side": side,
		"hitter_pos": Vector3(pos.x, 0, pos.z + 0.8 * side),
		"drone_pos": pos,
		"aim": aim, "charge": charge, "button": button, "quality": q,
		"speed_multiplier": mult, "is_serve": serve,
	})


func _run() -> void:
	print("== prediction accuracy / kinds ==")
	var cases := [
		[1, Vector3(0.4, 1.35, 4.5), Vector2.ZERO, 0.5, "hit", 1.0, 1.0, true, "serve"],
		[-1, Vector3(-0.3, 1.2, -4.8), Vector2.ZERO, 0.6, "hit", 1.0, 1.0, false, "drive"],
		[1, Vector3(1.0, 1.1, 5.5), Vector2(-1, 1), 1.0, "hit", 1.0, 1.0, false, "drive"],
		[1, Vector3(0.0, 1.3, 4.0), Vector2(0.5, 0), 0.3, "lob", 1.0, 1.0, false, "lob"],
		[-1, Vector3(0.5, 2.4, -2.0), Vector2(0.3, 0), 0.9, "hit", 1.0, 1.0, false, "smash"],
		[1, Vector3(0.0, 1.0, 2.0), Vector2.ZERO, 0.1, "hit", 1.0, 1.0, false, "drop"],
		[-1, Vector3(1.5, 1.4, -5.0), Vector2(1, -0.5), 0.8, "hit", 1.0, 1.6, false, "drive"],
		[1, Vector3(-1.0, 1.2, 5.0), Vector2(0, 1), 1.0, "lob", 1.0, 1.6, false, "lob"],
	]
	for c: Array in cases:
		var side: int = c[0]
		var pos: Vector3 = c[1]
		var s := shot(side, pos, c[2], c[3], c[4], c[5], c[6], c[7])
		var kind: String = s["kind"]
		check(kind == c[8], "kind %s expected %s" % [kind, c[8]])
		place(pos)
		reset_counts()
		drone.strike(s, side)
		var ttd := drone.time_to_down()
		var pdp := drone.predicted_down_point()
		var probes := [0.15, 0.4, ttd * 0.5, ttd * 0.85]
		probes.sort()
		for k in probes.size():
			probes[k] = roundf(float(probes[k]) / DT) * DT
		var preds: Array[Vector3] = []
		for pt: float in probes:
			preds.append(drone.predict_position(pt))
		var t := 0.0
		var max_err := 0.0
		var pi := 0
		var net_y := -1.0
		var prev := drone.global_position
		while drone.state == Drone.State.FLIGHT and t < 5.0:
			drone.sim_step(DT)
			t += DT
			if Court.side_of(prev) != Court.side_of(drone.global_position):
				net_y = drone.global_position.y
			prev = drone.global_position
			while pi < probes.size() and t >= float(probes[pi]) - DT * 0.5:
				max_err = maxf(max_err, drone.global_position.distance_to(preds[pi]))
				pi += 1
		check(downs.size() == 1, "%s: went_down once (got %d)" % [kind, downs.size()])
		var dpos: Vector3 = downs[0][0] if downs.size() > 0 else Vector3.ZERO
		var derr := Vector2(dpos.x - pdp.x, dpos.z - pdp.z).length()
		var dterr := absf(t - ttd)
		print("  %-5s side %+d dur %.2fs apex %.2f speed %4.1f net_clear %.2f | pos err %.3f m, down pt err %.3f m, t err %.3f s, in=%s" % [
			kind, side, s["duration"], s["apex"], s["speed"], s["net_clearance"], max_err, derr, dterr, str(downs[0][2]) if downs.size() > 0 else "?"])
		check(max_err < 0.10, "%s: prediction error %.3f" % [kind, max_err])
		check(derr < 0.10, "%s: down point error %.3f" % [kind, derr])
		check(dterr < 0.05, "%s: time_to_down error %.3f" % [kind, dterr])
		check(nets.size() == 0, "%s: no net on a perfect shot" % kind)
		check(net_y > Court.NET_HEIGHT, "%s: crossed above the net (%.2f)" % [kind, net_y])
		check(downs.size() == 1 and bool(downs[0][2]) and int(downs[0][1]) == -side, "%s: perfect shot lands in opponent half" % kind)
		var mult: float = c[6]
		if mult == 1.0:
			if kind == "smash":
				check(float(s["duration"]) < 0.9, "smash fast")
			else:
				check(float(s["duration"]) >= 0.9 and float(s["duration"]) <= 2.4, "%s duration %.2f in 0.9..2.4" % [kind, s["duration"]])
			if kind == "lob":
				check(float(s["apex"]) >= 4.5 and float(s["apex"]) <= 6.0, "lob apex %.2f" % s["apex"])
		# stays down: keep stepping, no second event
		for i in 240:
			drone.sim_step(DT)
		check(downs.size() == 1 and bus_downs == 1, "%s: went_down only once (+bus)" % kind)
		check(drone.state == Drone.State.DEAD, "%s: DEAD after down" % kind)
		check(absf(drone.global_position.y - Drone.DEAD_HOVER_HEIGHT) < 0.08, "%s: dead hover height %.2f" % [kind, drone.global_position.y])

	print("== net ==")
	place(Vector3(0.5, 1.0, 3.0))
	reset_counts()
	drone.strike({"kind": "drive", "target": Vector3(0, 0, -3), "apex": 1.3, "duration": 1.0}, 1)
	check(drone.will_hit_net(), "will_hit_net predicts the net")
	step_until_dead(3.0)
	for i in 360:
		drone.sim_step(DT)
	check(nets.size() == 1 and bus_nets == 1, "hit_net once (got %d)" % nets.size())
	check(downs.size() == 0, "no went_down after net")
	check(drone.state == Drone.State.DEAD, "DEAD after net")
	check(drone.global_position.z > 0.3, "fell back to hitter side (z=%.2f)" % drone.global_position.z)
	check(absf(drone.global_position.y - Drone.DEAD_HOVER_HEIGHT) < 0.08, "net: dead hover height")
	# going around the post is legal
	place(Vector3(3.9, 1.0, 2.0))
	reset_counts()
	drone.strike({"kind": "drive", "target": Vector3(3.9, 0, -3), "apex": 1.2, "duration": 1.0}, 1)
	step_until_dead(3.0)
	check(nets.size() == 0 and downs.size() == 1, "outside the net posts is not a net")

	print("== in / out ==")
	var bounds_cases := [
		[Vector3(0, 0, -4), true, -1],
		[Vector3(4.6, 0, -3), false, 0],
		[Vector3(0.5, 0, -8.5), false, 0],
		[Vector3(-2.5, 0, -6.0), true, -1],
		[Vector3(0, 0, 1.0), true, 1],   # short, never reaches the net? (drops on own side)
	]
	for bc: Array in bounds_cases:
		var tgt: Vector3 = bc[0]
		var start := Vector3(0, 1.2, 4.0)
		if tgt.z > 0.0:
			start = Vector3(0, 1.2, 4.0)
		place(start)
		reset_counts()
		drone.strike({"kind": "drive", "target": tgt, "apex": 3.5, "duration": 1.4}, 1)
		step_until_dead(4.0)
		var ok := downs.size() == 1 and bool(downs[0][2]) == bool(bc[1]) and int(downs[0][1]) == int(bc[2])
		check(ok, "target %s -> %s" % [str(tgt), str(downs)])

	print("== timing scatter ==")
	for q: float in [1.0, 0.75, 0.5, 0.2]:
		var n_out := 0
		var n_net := 0
		var trials := 400
		for i in trials:
			var aim := Vector2(randf_range(-1, 1), randf_range(-1, 1))
			var hz := randf_range(3.0, 6.0)
			var s2 := shot(1, Vector3(randf_range(-2, 2), randf_range(0.9, 1.6), hz), aim, randf(), "hit", q, 1.0, false)
			if float(s2["net_clearance"]) < 0.0:
				n_net += 1
			elif not Court.in_bounds(s2["target"], -0.0):
				n_out += 1
		print("  quality %.2f: out %4.1f %%  net %4.1f %%" % [q, 100.0 * n_out / trials, 100.0 * n_net / trials])
		if q == 1.0:
			check(n_out == 0 and n_net == 0, "perfect timing never faults")
		if q == 0.2:
			check(n_out + n_net > trials * 0.15, "bad timing is risky")
	var serve_faults := 0
	for i in 300:
		var s3 := shot(1, Vector3(0.4, 1.35, 4.5) + Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.2), randf_range(-0.3, 0.3)),
			Vector2(randf_range(-1, 1), randf_range(-1, 1)), randf(), "hit", randf_range(0.0, 1.0), 1.0, true)
		if float(s3["net_clearance"]) < 0.0 or not Court.in_bounds(s3["target"]):
			serve_faults += 1
	check(serve_faults == 0, "serves are safe (faults %d)" % serve_faults)
	check(ShotCalc.timing_quality(Vector3(0, 1.2, 0), Vector3(0, 1.2, 0)) == 1.0, "timing_quality perfect")
	check(ShotCalc.timing_quality(Vector3(0, 1.2, 1.6), Vector3(0, 1.2, 0)) == 0.0, "timing_quality far")

	print("== serve / park moves ==")
	drone.global_position = Court.pad_position()
	drone.velocity = Vector3.ZERO
	drone.state = Drone.State.PARKED
	drone.sim_step(DT)
	reset_counts()
	drone.go_to_serve(-1)
	var t2 := 0.0
	while drone.state != Drone.State.SERVE_HOVER and t2 < 10.0:
		drone.sim_step(DT)
		t2 += DT
	print("  pad -> serve(-1): %.2f s" % t2)
	check(drone.state == Drone.State.SERVE_HOVER and arrivals == 1, "arrived for serve once")
	check(drone.global_position.distance_to(drone.serve_point(-1)) < 0.1, "at serve point")
	check(drone.is_hittable(), "hittable in SERVE_HOVER")
	check(drone.last_hitter_side == 0, "neutral before serve")
	for i in 240:
		drone.sim_step(DT)
	check(arrivals == 1, "arrived only once while hovering")
	# from a dead spot on the near side to a far-side serve: must hop over the net
	drone.global_position = Vector3(0.0, 0.35, 1.0)
	drone.state = Drone.State.DEAD
	drone.go_to_serve(-1)
	var min_net_y := INF
	var prev2 := drone.global_position
	t2 = 0.0
	while drone.state != Drone.State.SERVE_HOVER and t2 < 10.0:
		drone.sim_step(DT)
		t2 += DT
		if Court.side_of(prev2) != Court.side_of(drone.global_position):
			min_net_y = minf(min_net_y, drone.global_position.y)
		prev2 = drone.global_position
	print("  dead(+1) -> serve(-1): %.2f s, crossed net at y=%.2f" % [t2, min_net_y])
	check(drone.state == Drone.State.SERVE_HOVER, "reached serve over the net")
	check(min_net_y > Court.NET_HEIGHT + 0.2, "hopped over the net")
	drone.park()
	t2 = 0.0
	while drone.state != Drone.State.PARKED and t2 < 12.0:
		drone.sim_step(DT)
		t2 += DT
	print("  serve -> pad: %.2f s" % t2)
	check(drone.state == Drone.State.PARKED, "parked")
	check(drone.global_position.distance_to(Court.pad_position()) < 0.3, "on the pad")
	check(drone.time_to_down() == INF, "time_to_down INF when not flying")
