extends Node3D
## The player's car, built procedurally from the catalogue's real dimensions and body profile
## (dims, gc, tireR, tireW and profile from car-customizer/js/data.js).
##
## This is a simpler body than the web version's sculpted one (body.js): it uses the same lofting as
## the traffic, shaped by each car's nose / cowl / deck / tail heights and windscreen positions, so
## every car keeps its own silhouette, stance and wheel size.

const MeshKit := preload("res://scripts/mesh_kit.gd")
const Models := preload("res://scripts/traffic_models.gd")

var car: Dictionary
var body: Node3D               # rolls and pitches
var wheels := []               # [{pivot, spin, front}]
var brake_mat: StandardMaterial3D
var head_mat: StandardMaterial3D
var paint_mat: StandardMaterial3D
var beams := []
var nose_x := 0.0
var tail_x := 0.0
var eye := Vector3.ZERO        # cockpit eye point (body space)
var hood_eye := Vector3.ZERO


func build(p_car: Dictionary, paint: Color) -> void:
	car = p_car
	for c in get_children():
		c.queue_free()
	wheels.clear()
	beams.clear()
	body = Node3D.new()
	add_child(body)
	var d: Dictionary = car.dims
	var pr: Dictionary = car.profile
	var L: float = d.L
	var W: float = d.W
	var H: float = d.H
	var wb: float = d.wb
	var gc: float = car.gc
	var R: float = car.tireR
	nose_x = wb / 2.0 + d.fo
	tail_x = nose_x - L
	var X := func(fr: float) -> float: return nose_x - fr * L
	var cowl_x: float = X.call(pr.cowl)
	var ws_x: float = X.call(pr.wsTop)
	var rw_x: float = X.call(pr.rwTop)
	var deck_x: float = X.call(pr.deck)

	# top line: tail, boot deck, cabin, bonnet (curved by hoodPow), nose
	var top := [[tail_x, pr.tailH * 0.9], [tail_x + 0.1, pr.tailH], [deck_x, pr.deckH], [cowl_x, pr.cowlH]]
	for k in range(1, 5):
		var f := k / 5.0
		var x := lerpf(cowl_x, nose_x - 0.08, f)
		var hood: float = pr.noseH + (pr.cowlH - pr.noseH) * pow(clampf((nose_x - x) / (nose_x - cowl_x), 0.0, 1.0), pr.hoodPow)
		top.append([x, hood])
	top.append([nose_x, pr.noseH * 0.9])

	var kit := MeshKit.new()
	var lower: Dictionary = Models._lower_body(kit, {"xr": tail_x, "xf": nose_x, "W": W, "r": R, "tw": car.tireW[1], "sill": gc + 0.06,
		"bump": gc + 0.1, "wheels": [wb / 2.0, -wb / 2.0], "top": top, "tuck": 0.88})
	var belt: float = minf(pr.cowlH, pr.deckH) - 0.01
	var wB: float = W / 2.0 - pr.shoulder - 0.02
	var wR: float = wB - pr.tumble * (H - belt) * 0.9
	Models._cabin(kit, {"xa": cowl_x, "xb": ws_x, "xc": rw_x, "xd": deck_x, "belt": belt, "roof": H, "wB": wB, "wR": wR, "cPillar": 0.12, "aPillar": 0.07})
	# lamps, grille, diffuser, plates, side skirts
	var hz := W / 2.0 * 0.6
	for s in [1.0, -1.0]:
		kit.box("metal", 0.05, 0.13, 0.42, nose_x - 0.035, pr.noseH - 0.14, s * hz)
		kit.box("head", 0.05, 0.09, 0.36, nose_x - 0.02, pr.noseH - 0.14, s * hz)
		kit.box("tail", 0.05, 0.08, 0.44, tail_x + 0.02, pr.tailH - 0.12, s * hz)
		kit.strut("trim", Vector3(-wb / 2.0 + R + 0.1, gc + 0.04, s * (W / 2.0 * 0.9)), Vector3(wb / 2.0 - R - 0.1, gc + 0.04, s * (W / 2.0 * 0.9)), 0.06, 0.05)
	kit.box("trim", 0.05, 0.14, W * 0.5, nose_x - 0.02, gc + 0.2, 0.0)
	kit.box("metal", 0.03, 0.11, 0.5, nose_x + 0.005, gc + 0.32, 0.0)
	kit.box("metal", 0.03, 0.11, 0.5, tail_x - 0.005, pr.tailH - 0.28, 0.0)
	kit.box("trim", 0.3, 0.1, W * 0.7, tail_x + 0.15, gc + 0.08, 0.0)
	for s in [1.0, -1.0]:
		kit.cylinder("metal", 0.045, 0.045, 0.12, Vector3(tail_x - 0.02, gc + 0.12, s * 0.35), "x", 10)
	kit.box("trim", L - 0.9, 0.1, W - 0.6, (nose_x + tail_x) / 2.0, gc + 0.03, 0.0)

	paint_mat = StandardMaterial3D.new()
	paint_mat.albedo_color = paint
	paint_mat.metallic = 0.45
	paint_mat.roughness = 0.3
	paint_mat.clearcoat_enabled = true
	paint_mat.clearcoat = 1.0
	paint_mat.clearcoat_roughness = 0.04
	head_mat = _lamp(Color(0.87, 0.9, 0.93), Color(1.0, 0.95, 0.86), 2.0)
	brake_mat = _lamp(Color(0.29, 0.01, 0.02), Color(1.0, 0.1, 0.07), 1.0)
	var mats := {
		"paint": paint_mat,
		"trim": _std(Color(0.06, 0.065, 0.07), 0.5, 0.3),
		"glass": _std(Color(0.03, 0.035, 0.05), 0.08, 0.5),
		"metal": _std(Color(0.8, 0.82, 0.85), 0.25, 0.85),
		"tail": brake_mat,
		"head": head_mat,
	}
	var res: Dictionary = kit.build(["paint", "trim", "glass", "metal", "tail", "head"])
	var mi := MeshInstance3D.new()
	mi.mesh = res.mesh
	for i in res.slots.size():
		mi.set_surface_override_material(i, mats[res.slots[i]])
	body.add_child(mi)

	# wheels: a tyre and a five-spoke rim on a steering pivot and a spinning hub
	var tyre_m := _std(Color(0.05, 0.05, 0.055), 0.85, 0.0)
	var rim_m := _std(Color(0.55, 0.57, 0.6), 0.25, 0.9)
	for wx in [wb / 2.0, -wb / 2.0]:
		for s in [1.0, -1.0]:
			var tw: float = car.tireW[0] if wx > 0 else car.tireW[1]
			var pivot := Node3D.new()
			pivot.position = Vector3(wx, R, s * (W / 2.0 - tw / 2.0 - 0.02))
			add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var wk := MeshKit.new()
			wk.cylinder("tyre", R, R, tw, Vector3.ZERO, "z", 20)
			wk.cylinder("rim", R * 0.72, R * 0.72, 0.02, Vector3(0, 0, s * (tw / 2.0 + 0.005)), "z", 20)
			for k in 5:
				var a := TAU * k / 5.0
				wk.strut("rim", Vector3(0, 0, s * (tw / 2.0 + 0.015)), Vector3(cos(a) * R * 0.7, sin(a) * R * 0.7, s * (tw / 2.0 + 0.012)), 0.06, 0.03)
			wk.cylinder("rim", R * 0.15, R * 0.15, 0.04, Vector3(0, 0, s * (tw / 2.0 + 0.02)), "z", 10)
			var wr: Dictionary = wk.build(["tyre", "rim"])
			var wmi := MeshInstance3D.new()
			wmi.mesh = wr.mesh
			wmi.set_surface_override_material(0, tyre_m)
			wmi.set_surface_override_material(1, rim_m)
			spin.add_child(wmi)
			wheels.append({"pivot": pivot, "spin": spin, "front": wx > 0})

	# headlight beams
	for s in [1.0, -1.0]:
		var sl := SpotLight3D.new()
		sl.light_color = Color(1.0, 0.95, 0.85)
		sl.light_energy = 6.0
		sl.spot_range = 60.0
		sl.spot_angle = 28.0
		sl.spot_attenuation = 0.8
		sl.shadow_enabled = false
		sl.position = Vector3(nose_x - 0.05, pr.noseH - 0.14, s * hz)
		sl.rotation = Vector3(0, -PI / 2, 0)     # point forward (+x)
		sl.rotate_object_local(Vector3.RIGHT, -0.06)
		body.add_child(sl)
		beams.append(sl)

	# camera points: driver's eye behind the windscreen, and just above the bonnet
	var side := -1.0 if car.brand in ["Nissan", "Toyota", "Honda", "Mazda", "Subaru", "Mitsubishi", "Lexus"] else 1.0
	eye = Vector3(lerpf(cowl_x, rw_x, 0.42), H - 0.16, side * 0.37)
	hood_eye = Vector3(cowl_x + 0.3, pr.cowlH + 0.3, 0.0)


func set_lights(on: bool) -> void:
	for b in beams:
		b.visible = on
	head_mat.emission_energy_multiplier = 2.4 if on else 0.4


## Per frame: wheel spin and steering, brake lamps, body roll and pitch from the physics.
func animate(dt: float, phys, brake: float, roll_k: float) -> void:
	var R: float = car.tireR
	for w in wheels:
		w.spin.rotate_object_local(Vector3.BACK, -phys.vx * dt / R)
		w.pivot.rotation.y = phys.steer if w.front else 0.0
	brake_mat.emission_energy_multiplier = 4.0 if brake > 0.1 else 1.0
	var roll := clampf(-phys.ay * 0.0045 * roll_k, -0.07, 0.07)
	var pitch := clampf(phys.ax * 0.0035 * roll_k, -0.05, 0.05)
	body.rotation = body.rotation.lerp(Vector3(roll, 0.0, pitch), minf(1.0, dt * 8.0))


static func _std(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _lamp(c: Color, glow: Color, energy: float) -> StandardMaterial3D:
	var m := _std(c, 0.15, 0.1)
	m.emission_enabled = true
	m.emission = glow
	m.emission_energy_multiplier = energy
	return m
