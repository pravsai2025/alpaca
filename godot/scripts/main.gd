extends Node3D
## Apex Garage (Godot port): the menu, the drive session loop, cameras and the night lighting.
##
## Flow: the menu lists the catalogue's cars over a slowly orbiting view of the selected car parked
## on the Midnight Expressway. "Drive" starts a scored run; Esc banks the run and returns to the menu.

const VehiclePhysics := preload("res://scripts/vehicle_physics.gd")
const Highway := preload("res://scripts/highway.gd")
const Traffic := preload("res://scripts/traffic.gd")
const CarModel := preload("res://scripts/car_model.gd")
const Score := preload("res://scripts/score.gd")
const Hud := preload("res://scripts/hud.gd")
const EngineAudio := preload("res://scripts/engine_audio.gd")

const CHASE_VIEWS := [
	{"name": "Far", "dist": 7.2, "h": 2.3, "look": 1.0},
	{"name": "Near", "dist": 5.2, "h": 1.7, "look": 0.9},
]
const CAMERAS := ["Chase", "Cockpit", "Hood"]

var highway
var traffic
var car_node
var cam: Camera3D
var hud
var audio
var score
var phys
var env: Environment
var moon: DirectionalLight3D

var car: Dictionary
var car_index := 0
var paint := Color.WHITE
var mode_id := "sport"
var trans := "auto"
var driving := false
var cam_mode := 0
var chase_view := 0
var y := 0.0
var pitch := 0.0
var shake := 0.0
var orbit := 0.0
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _vel_dir := Vector2(1, 0)

# menu widgets
var menu: CanvasLayer
var car_list: ItemList
var mode_opt: OptionButton
var trans_opt: OptionButton
var paint_row: HBoxContainer
var stats_l: Label
var board_l: Label
var name_edit: LineEdit
var result_l: Label


func _ready() -> void:
	_register_inputs()
	_setup_environment()
	highway = Highway.new()
	add_child(highway)                      # builds the road in its _ready
	traffic = Traffic.new()
	add_child(traffic)
	traffic.setup(highway.road, true)
	car_node = CarModel.new()
	add_child(car_node)
	cam = Camera3D.new()
	cam.far = 4000.0
	cam.near = 0.08
	add_child(cam)
	cam.make_current()
	audio = EngineAudio.new()
	add_child(audio)
	hud = Hud.new()
	add_child(hud)
	hud.visible = false
	score = Score.new()
	score.event.connect(hud.add_event)
	score.banked.connect(_on_banked)
	_build_menu()
	if Catalog.cars.is_empty():
		return
	_select_car(0)
	traffic.reset(40.0)


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _register_inputs() -> void:
	var keys := {
		"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN], "left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT],
		"handbrake": [KEY_SPACE], "clutch": [KEY_SHIFT], "shift_up": [KEY_E], "shift_down": [KEY_Q],
		"camera": [KEY_C], "chase_view": [KEY_V], "mode": [KEY_M], "transmission": [KEY_T], "respawn": [KEY_R],
		"lights": [KEY_L], "abs": [KEY_1], "tcs": [KEY_2], "esp": [KEY_3], "menu": [KEY_ESCAPE],
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
	# gamepad: triggers for throttle / brake, left stick to steer, A handbrake, bumpers to shift
	var pad := {"handbrake": JOY_BUTTON_A, "camera": JOY_BUTTON_Y, "shift_up": JOY_BUTTON_RIGHT_SHOULDER, "shift_down": JOY_BUTTON_LEFT_SHOULDER, "menu": JOY_BUTTON_START, "respawn": JOY_BUTTON_BACK}
	for action in pad:
		var jb := InputEventJoypadButton.new()
		jb.button_index = pad[action]
		InputMap.action_add_event(action, jb)
	for a in [["throttle", JOY_AXIS_TRIGGER_RIGHT, 1.0], ["brake", JOY_AXIS_TRIGGER_LEFT, 1.0], ["left", JOY_AXIS_LEFT_X, -1.0], ["right", JOY_AXIS_LEFT_X, 1.0]]:
		var jm := InputEventJoypadMotion.new()
		jm.axis = a[1]
		jm.axis_value = a[2]
		InputMap.action_add_event(a[0], jm)


func _unhandled_input(ev: InputEvent) -> void:
	if not driving:
		return
	if ev.is_action_pressed("menu"):
		_end_drive()
	elif ev.is_action_pressed("camera"):
		cam_mode = (cam_mode + 1) % CAMERAS.size()
	elif ev.is_action_pressed("chase_view"):
		if cam_mode != 0:
			cam_mode = 0
		else:
			chase_view = (chase_view + 1) % CHASE_VIEWS.size()
	elif ev.is_action_pressed("mode"):
		var ids := VehiclePhysics.MODES.map(func(m): return m.id)
		mode_id = ids[(ids.find(mode_id) + 1) % ids.size()]
		phys.set_mode(mode_id)
		hud.show_message("Drive mode: " + phys.mode.name)
	elif ev.is_action_pressed("transmission"):
		var i := VehiclePhysics.TRANSMISSIONS.find(trans)
		trans = VehiclePhysics.TRANSMISSIONS[(i + 1) % VehiclePhysics.TRANSMISSIONS.size()]
		phys.trans = trans
		if trans == "auto" and phys.gear < 1 and phys.vx > -0.5:
			phys.gear = 1
		hud.show_message("Gearbox: " + VehiclePhysics.TRANSMISSION_NAMES[trans])
	elif ev.is_action_pressed("shift_up") or ev.is_action_pressed("shift_down"):
		var msg: String = phys.shift(1 if ev.is_action_pressed("shift_up") else -1, Input.is_action_pressed("clutch"))
		if msg != "" and msg != "-":
			hud.show_message(msg)
	elif ev.is_action_pressed("respawn"):
		var p: Dictionary = highway.respawn()
		phys.place(p.x, p.z, p.psi)
		score.wall()
		hud.show_message("Back on the road")
	elif ev.is_action_pressed("lights"):
		car_node.set_lights(not car_node.beams[0].visible)
	else:
		for k in ["abs", "tcs", "esp"]:
			if ev.is_action_pressed(k):
				var on: bool = phys.toggle_assist(k)
				hud.show_message("%s %s" % [k.to_upper(), "on" if on else "off"])


# ---------------------------------------------------------------------------
# Night look: dark sky, fog, glow on the lamps and neon, a moon that casts shadows
# ---------------------------------------------------------------------------

func _setup_environment() -> void:
	env = Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.02, 0.025, 0.07)
	sky_mat.sky_horizon_color = Color(0.11, 0.09, 0.17)
	sky_mat.ground_horizon_color = Color(0.06, 0.05, 0.09)
	sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.02)
	sky_mat.sun_angle_max = 2.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.4, 0.62)
	env.ambient_light_energy = 0.45
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.045, 0.095)
	env.fog_density = 0.0028
	env.fog_sky_affect = 0.3
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.66, 0.74, 1.0)
	moon.light_energy = 0.6
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 80.0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.look_at_from_position(Vector3.ZERO, Vector3(0.3, -0.85, -0.25), Vector3.UP)
	add_child(moon)


# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------

func _build_menu() -> void:
	menu = CanvasLayer.new()
	menu.layer = 2
	add_child(menu)
	var panel := PanelContainer.new()
	panel.position = Vector2(20, 20)
	panel.custom_minimum_size = Vector2(380, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.08, 0.82)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	menu.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	var title := Label.new()
	title.text = "APEX GARAGE · Midnight Expressway"
	title.add_theme_font_size_override("font_size", 22)
	col.add_child(title)

	car_list = ItemList.new()
	car_list.custom_minimum_size = Vector2(350, 260)
	for c in Catalog.cars:
		car_list.add_item("%s %s   (%d hp)" % [c.brand, c.name, int(c.stats.hp)])
	car_list.item_selected.connect(_select_car)
	col.add_child(car_list)

	stats_l = Label.new()
	stats_l.add_theme_font_size_override("font_size", 14)
	col.add_child(stats_l)

	paint_row = HBoxContainer.new()
	col.add_child(paint_row)
	for hex in Catalog.paint_colors.slice(0, 12):
		var b := Button.new()
		b.custom_minimum_size = Vector2(24, 24)
		var st := StyleBoxFlat.new()
		st.bg_color = Color(hex)
		st.set_corner_radius_all(12)
		b.add_theme_stylebox_override("normal", st)
		b.add_theme_stylebox_override("hover", st)
		b.add_theme_stylebox_override("pressed", st)
		var pick := func() -> void:
			paint = Color(hex)
			car_node.paint_mat.albedo_color = paint
		b.pressed.connect(pick)
		paint_row.add_child(b)

	var grid := GridContainer.new()
	grid.columns = 2
	col.add_child(grid)
	var ml := Label.new(); ml.text = "Drive mode"; grid.add_child(ml)
	mode_opt = OptionButton.new()
	for m in VehiclePhysics.MODES:
		mode_opt.add_item(m.name)
	mode_opt.select(1)
	mode_opt.item_selected.connect(func(i): mode_id = VehiclePhysics.MODES[i].id)
	grid.add_child(mode_opt)
	var tl := Label.new(); tl.text = "Gearbox"; grid.add_child(tl)
	trans_opt = OptionButton.new()
	for t in VehiclePhysics.TRANSMISSIONS:
		trans_opt.add_item(VehiclePhysics.TRANSMISSION_NAMES[t])
	trans_opt.item_selected.connect(func(i): trans = VehiclePhysics.TRANSMISSIONS[i])
	grid.add_child(trans_opt)
	var nl := Label.new(); nl.text = "Driver name"; grid.add_child(nl)
	name_edit = LineEdit.new()
	name_edit.text = Score.player_name()
	name_edit.text_submitted.connect(func(t): name_edit.text = Score.set_player_name(t); _refresh_board())
	name_edit.focus_exited.connect(func(): name_edit.text = Score.set_player_name(name_edit.text); _refresh_board())
	grid.add_child(name_edit)

	var go := Button.new()
	go.text = "DRIVE"
	go.custom_minimum_size = Vector2(0, 44)
	go.add_theme_font_size_override("font_size", 20)
	go.pressed.connect(_start_drive)
	col.add_child(go)

	result_l = Label.new()
	result_l.modulate = Color(1.0, 0.85, 0.4)
	result_l.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(result_l)

	var keys := Label.new()
	keys.add_theme_font_size_override("font_size", 12)
	keys.modulate = Color(1, 1, 1, 0.7)
	keys.text = "W/S throttle, brake · A/D steer · Space handbrake\nE/Q shift · Shift clutch (manual) · T gearbox · M mode\nC camera · V chase distance · 1/2/3 ABS/TCS/ESP · L lights\nR back on the road · Esc end run"
	col.add_child(keys)

	# leaderboard on the right
	var bp := PanelContainer.new()
	bp.add_theme_stylebox_override("panel", sb)
	bp.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	bp.position = Vector2(-320, 20)
	bp.custom_minimum_size = Vector2(300, 0)
	menu.add_child(bp)
	board_l = Label.new()
	board_l.add_theme_font_size_override("font_size", 14)
	bp.add_child(board_l)
	_refresh_board()
	car_list.select(0)


func _refresh_board() -> void:
	var lines := ["LEADERBOARD · Midnight Expressway", ""]
	var i := 1
	for r in Score.board("highway"):
		lines.append("%2d. %-16s %10s   %s" % [i, r.name, Hud._fmt(int(r.score)), "" if r.get("target", false) else r.car])
		i += 1
	board_l.text = "\n".join(PackedStringArray(lines))


func _select_car(i: int) -> void:
	car_index = i
	car = Catalog.cars[i]
	paint = Color(car.color) if typeof(car.color) == TYPE_STRING else Color.WHITE
	car_node.build(car, paint)
	car_node.set_lights(true)
	var st: Dictionary = car.stats
	stats_l.text = "%s · %s\n%d hp · %d Nm · %d kg · 0-100 %.1f s · %d km/h\n%s · %s" % [
		car.brand + " " + car.name, car.engine.name, int(st.hp), int(st.tq), int(st.weight), float(st.t100), int(st.top),
		str(car.drive).to_upper(), "$" + Hud._fmt(int(car.price))]
	if not driving:
		_park()


## In the menu the car waits on the hard shoulder while the traffic streams past.
func _park() -> void:
	var p: Dictionary = highway.road.at(40.0)
	var lat: float = highway.half - 1.25
	_pose_car(p.x + p.nx * lat, p.z + p.nz * lat, atan2(-p.tz, p.tx), 0.0)


# ---------------------------------------------------------------------------
# Session
# ---------------------------------------------------------------------------

func _start_drive() -> void:
	phys = VehiclePhysics.new(car.phys)
	phys.set_mode(mode_id)
	phys.trans = trans
	highway.reset()
	var sp: Dictionary = highway.spawn()
	phys.place(sp.x, sp.z, sp.psi)
	var surf: Dictionary = highway.surface(sp.x, sp.z)
	y = surf.y
	traffic.reset(surf.s)
	score.reset("highway", "%s %s" % [car.brand, car.name])
	audio.setup(car.engine)
	driving = true
	menu.visible = false
	hud.visible = true
	result_l.text = ""
	_vel_dir = Vector2(cos(sp.psi), -sin(sp.psi))
	_cam_pos = Vector3(sp.x, y + 3.0, sp.z) - Vector3(_vel_dir.x, 0, _vel_dir.y) * 8.0
	hud.show_message("%s · %s mode · %s" % [car.name, phys.mode.name, VehiclePhysics.TRANSMISSION_NAMES[trans]])


func _end_drive() -> void:
	score.bank("Run ended")
	driving = false
	audio.stop()
	menu.visible = true
	hud.visible = false
	car_node.body.rotation = Vector3.ZERO
	_park()
	_refresh_board()


func _on_banked(res: Dictionary) -> void:
	result_l.text = "%s: %s pts%s%s" % [res.reason, Hud._fmt(res.total), "  ·  new personal best" if res.pb else "",
		("  ·  rank %d" % res.rank) if res.rank > 0 else ""]
	_refresh_board()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if driving:
		_drive(dt)
	else:
		_menu_view(dt)


func _menu_view(dt: float) -> void:
	orbit += dt * 0.15
	var base: Vector3 = car_node.position
	var d := 6.5
	cam.position = base + Vector3(cos(orbit) * d, 1.6, sin(orbit) * d)
	cam.look_at(base + Vector3(0, 0.6, 0), Vector3.UP)
	cam.fov = 45.0
	traffic.update_traffic(dt, {"s": 40.0, "lat": 100.0, "v": 0.0, "len": 0.1, "wid": 0.1})


func _input_state() -> Dictionary:
	return {
		"fwd": Input.get_action_strength("throttle"),
		"back": Input.get_action_strength("brake"),
		"steer": Input.get_action_strength("left") - Input.get_action_strength("right"),
		"hand": 1.0 if Input.is_action_pressed("handbrake") else 0.0,
		"clutch": 1.0 if Input.is_action_pressed("clutch") else 0.0,
	}


func _drive(dt: float) -> void:
	var inp := _input_state()
	var surf: Dictionary = highway.surface(phys.x, phys.z)
	phys.update(dt, inp, surf)
	var P: Dictionary = phys.P

	# --- barriers
	surf = highway.surface(phys.x, phys.z)
	var hit = highway.collide()
	if hit != null:
		var cp := cos(phys.psi)
		var sp := sin(phys.psi)
		var wx: float = phys.vx * cp - phys.vy * sp
		var wz: float = -phys.vx * sp - phys.vy * cp
		var vn: float = wx * hit.nx + wz * hit.nz
		if vn < 0.0:
			wx -= 1.2 * vn * hit.nx
			wz -= 1.2 * vn * hit.nz
			var keep := 0.86 if vn < -3.0 else 0.97
			wx *= keep
			wz *= keep
			phys.vx = wx * cp - wz * sp
			phys.vy = -wx * sp - wz * cp
			phys.r *= 0.6
			if vn < -2.5:
				shake = minf(0.6, -vn / 20.0)
			if vn < -3.5:
				score.wall()
		phys.x = hit.x
		phys.z = hit.z

	# --- traffic: overtakes and collisions
	var kmh: float = absf(phys.vx) * 3.6
	var along: float = phys.vx * (cos(phys.psi) * surf.tx - sin(phys.psi) * surf.tz)
	var res: Dictionary = traffic.update_traffic(dt, {"s": surf.s, "lat": surf.lat, "v": along, "len": P.len, "wid": P.wid})
	for p in res.passes:
		score.pass_car(p.gap, p.side, kmh)
	if res.hit != null:
		var h: Dictionary = res.hit
		var tc: Dictionary = h.car
		var oL: float = h.halfL - absf(h.ds)
		var oW: float = h.halfW - absf(h.dLat)
		var cp := cos(phys.psi)
		var sp := sin(phys.psi)
		var wx: float = phys.vx * cp - phys.vy * sp
		var wz: float = -phys.vx * sp - phys.vy * cp
		if oW < oL * 0.6:                       # side-swipe: push apart sideways
			var sg: float = signf(h.dLat) if h.dLat != 0.0 else 1.0
			phys.x += surf.nx * sg * oW
			phys.z += surf.nz * sg * oW
			var vl: float = wx * surf.nx + wz * surf.nz
			if vl * sg < 0.0:
				wx -= 1.3 * vl * surf.nx
				wz -= 1.3 * vl * surf.nz
			wx *= 0.97
			wz *= 0.97
		else:                                   # nose-to-tail: match speeds
			var sg := -1.0 if h.ds > 0.0 else 1.0
			phys.x += surf.tx * sg * oL
			phys.z += surf.tz * sg * oL
			var va: float = wx * surf.tx + wz * surf.tz
			var rel: float = va - tc.v
			if rel * sg < 0.0:
				var nv: float = tc.v - sg * 1.5
				wx += (nv - va) * surf.tx
				wz += (nv - va) * surf.tz
				if h.fresh:
					tc.v = maxf(0.0, tc.v + clampf(rel * 0.3, -6.0, 6.0))
		phys.vx = wx * cp - wz * sp
		phys.vy = -wx * sp - wz * cp
		phys.r *= 0.7
		if h.fresh:
			shake = 0.7
			score.crash()

	score.tick(dt, kmh, absf(phys.beta) * 57.3 if phys.vx > 3.0 else 0.0, surf.off < 0.5)

	# --- show it
	surf = highway.surface(phys.x, phys.z)
	y = lerpf(y, surf.y, minf(1.0, dt * 20.0))
	var fwd_dot: float = cos(phys.psi) * surf.tx - sin(phys.psi) * surf.tz
	pitch = lerpf(pitch, atan(surf.slope * fwd_dot), minf(1.0, dt * 10.0))
	_pose_car(phys.x, phys.z, phys.psi, pitch)
	car_node.animate(dt, phys, inp.back if phys.vx > 0.5 else 0.0, phys.mode.roll)
	audio.set_state(phys.rpm, phys.thr, phys.speed(), phys.slip)
	_camera(dt)

	var info := "%s %s\nCamera: %s%s · Mode: %s · %s" % [car.brand, car.name, CAMERAS[cam_mode],
		(" · " + CHASE_VIEWS[chase_view].name) if cam_mode == 0 else "", phys.mode.name, VehiclePhysics.TRANSMISSION_NAMES[trans]]
	if trans == "manual" and inp.clutch > 0.0:
		info += " · CLUTCH"
	hud.update_hud(dt, {"kmh": kmh, "gear": phys.gear, "rpm": phys.rpm, "redline": P.redline, "score": score.score, "mult": score.mult,
		"combo_t": score.combo_t, "best": score.best, "info": info, "abs": phys.abs_on, "tcs": phys.tcs_on, "esp": phys.esp_on})


func _pose_car(px: float, pz: float, psi: float, p_pitch: float) -> void:
	if not driving:
		y = highway.surface(px, pz).y
	car_node.transform = Transform3D(Basis(Vector3.UP, psi) * Basis(Vector3.BACK, p_pitch), Vector3(px, y, pz))


func _camera(dt: float) -> void:
	var xf: Transform3D = car_node.transform
	var fwd := Vector3(cos(phys.psi), 0.0, -sin(phys.psi))
	var v: float = phys.speed()
	var jolt := Vector3.ZERO
	if shake > 0.0:
		shake = maxf(0.0, shake - dt * 1.6)
		jolt = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * shake * 0.25
	if cam_mode == 0:
		# chase: trail the direction of travel so slides are visible
		var vw := Vector2(phys.vx * cos(phys.psi) - phys.vy * sin(phys.psi), -phys.vx * sin(phys.psi) - phys.vy * cos(phys.psi))
		var want := vw.normalized() if v > 3.0 and phys.vx > 0.0 else Vector2(fwd.x, fwd.z)
		_vel_dir = _vel_dir.lerp(want, minf(1.0, dt * 3.0)).normalized()
		var dir := Vector3(_vel_dir.x, 0.0, _vel_dir.y)
		var cv: Dictionary = CHASE_VIEWS[chase_view]
		var target: Vector3 = xf.origin - dir * (cv.dist + v * 0.02) + Vector3.UP * cv.h
		_cam_pos = _cam_pos.lerp(target, minf(1.0, dt * 10.0))
		_cam_look = xf.origin + Vector3.UP * cv.look + fwd * 2.0
		cam.position = _cam_pos + jolt
		cam.look_at(_cam_look, Vector3.UP)
		cam.fov = 58.0 + minf(20.0, v * 0.2)
	else:
		var body_xf: Transform3D = xf * car_node.body.transform
		var eye: Vector3 = car_node.eye if cam_mode == 1 else car_node.hood_eye
		cam.position = body_xf * eye + jolt * 0.4
		cam.look_at(body_xf * (eye + Vector3(20.0, -0.6 if cam_mode == 1 else -1.0, 0.0)), body_xf.basis.y)
		cam.fov = (62.0 if cam_mode == 1 else 66.0) + minf(14.0, v * 0.15)
		_cam_pos = cam.position
	# keep the moon's shadow map centred on the car
	moon.position = xf.origin
