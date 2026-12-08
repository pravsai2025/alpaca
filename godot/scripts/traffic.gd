extends Node3D
## AI traffic for the expressway — a port of car-customizer/js/traffic.js.
##
## Every vehicle follows its lane with the Intelligent Driver Model (a speed-dependent gap to whatever
## is in front, the player included), changes lane to get round slower traffic when the next lane is
## clear, and is recycled ahead of / behind the player so the road always looks busy.

const Models := preload("res://scripts/traffic_models.gd")
const AHEAD := 620.0
const BEHIND := 230.0
const GLOWS := ["glowTail", "glowHead", "pool"]

var road                     # highway road: {lanes, len, at(s)}
var night := true
var cars := []               # {type, k, mm (Array of MultiMesh), s, lat, lane, v, vDes, cool, pds, hitT}
var _sets := {}              # type id -> Array of MultiMesh


func setup(p_road, p_night := true) -> void:
	road = p_road
	night = p_night
	var mats := _materials()
	for t in Models.TYPES:
		var meshes: Dictionary = Models.meshes(t.id)
		var group := []
		for slot in Models.SLOTS:
			if not meshes.has(slot):
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = slot == "paint" or slot == "paint2"
			mm.mesh = meshes[slot]
			mm.instance_count = t.n
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mats[slot]
			mmi.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 600, 8000))
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if slot in ["paint", "paint2", "glass", "tyre"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visible = night or not (slot in GLOWS)
			mmi.name = "%s_%s" % [t.id, slot]
			add_child(mmi)
			if mm.use_colors:
				for k in t.n:
					mm.set_instance_color(k, Models.color_for(t.id, k, slot == "paint2"))
			group.append(mm)
		_sets[t.id] = group
		for k in t.n:
			cars.append({"type": t, "k": k, "mm": group, "s": 0.0, "lat": 0.0, "lane": 0, "v": 25.0, "vDes": 25.0, "cool": randf() * 6.0, "pds": 0.0, "hitT": 0.0})


func _materials() -> Dictionary:
	var m := {}
	var paint := func() -> StandardMaterial3D:
		var p := StandardMaterial3D.new()
		p.vertex_color_use_as_albedo = true
		p.metallic = 0.25
		p.roughness = 0.38
		p.clearcoat_enabled = true
		p.clearcoat = 1.0
		p.clearcoat_roughness = 0.06
		return p
	m["paint"] = paint.call()
	m["paint2"] = paint.call()
	m["trim"] = _std(Color.hex(0x141518ff), 0.55, 0.25)
	m["tyre"] = _std(Color.hex(0x0d0d0fff), 0.9, 0.0)
	m["glass"] = _std(Color.hex(0x07090dff), 0.12, 0.35)
	m["metal"] = _std(Color.hex(0xd4d8deff), 0.3, 0.6)
	m["tail"] = _std(Color.hex(0x4a0306ff), 0.25, 0.0)
	m["tail"].emission_enabled = true
	m["tail"].emission = Color.hex(0xff1a12ff)
	m["tail"].emission_energy_multiplier = 2.2 if night else 0.55
	m["head"] = _std(Color.hex(0xdfe5ecff), 0.1, 0.2)
	m["head"].emission_enabled = true
	m["head"].emission = Color.hex(0xfff2dcff)
	m["head"].emission_energy_multiplier = 2.4 if night else 0.35
	var round_fn := func(u: float, v: float) -> float:
		var d := Vector2(u - 0.5, v - 0.5).length() * 2.0
		return pow(maxf(0.0, 1.0 - d), 2.2) + 0.6 * pow(maxf(0.0, 1.0 - d * 2.2), 2.0)
	# two headlight beams that spread and fade with distance (u runs along the car, v across)
	var beam_fn := func(u: float, v: float) -> float:
		var spread := 0.1 + u * 0.22
		var fade := pow(1.0 - u, 1.6) * minf(1.0, u / 0.06)
		var l1 := exp(-pow((v - (0.34 + u * 0.02)) / spread, 2))
		var l2 := exp(-pow((v - (0.66 - u * 0.02)) / spread, 2))
		return fade * minf(1.0, l1 + l2) * 0.9
	var round_tex := _glow_texture(64, 64, round_fn)
	var beam_tex := _glow_texture(128, 64, beam_fn)
	m["glowTail"] = _glow(Color(1.0, 0.16, 0.1, 0.85), round_tex)
	m["glowHead"] = _glow(Color(1.0, 0.91, 0.77, 0.75), round_tex)
	m["pool"] = _glow(Color(1.0, 0.89, 0.69, 0.22), beam_tex)
	return m


static func _std(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var p := StandardMaterial3D.new()
	p.albedo_color = c
	p.roughness = rough
	p.metallic = metal
	return p


static func _glow(c: Color, tex: Texture2D) -> StandardMaterial3D:
	var p := StandardMaterial3D.new()
	p.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	p.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	p.cull_mode = BaseMaterial3D.CULL_DISABLED
	p.albedo_color = c
	p.albedo_texture = tex
	return p


## Greyscale glow made on the CPU once: f(u, v) -> brightness 0..1.
static func _glow_texture(w: int, h: int, f: Callable) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for j in h:
		for i in w:
			var a := clampf(f.call(float(i) / (w - 1), float(j) / (h - 1)), 0.0, 1.0)
			img.set_pixel(i, j, Color(a, a, a, 1.0))
	return ImageTexture.create_from_image(img)


func _wrap(d: float) -> float:
	var L: float = road.len
	return fposmod(d + L / 2.0, L) - L / 2.0


func _place(c: Dictionary, s: float, lane := -1) -> void:
	var lanes: Array = road.lanes
	c.s = s
	c.lane = lane if lane >= 0 else randi() % lanes.size()
	c.lat = lanes[c.lane]
	# faster traffic keeps to the higher-numbered lanes
	c.vDes = (22.0 + c.lane * 2.6 + randf() * 5.0) * c.type.vMul
	c.v = c.vDes * (0.85 + randf() * 0.15)
	c.cool = 2.0 + randf() * 6.0


## Spread the traffic around the player's position.
func reset(sP: float) -> void:
	var taken := []
	for c in cars:
		var s := 0.0
		var lane := 0
		var tries := 0
		while true:
			s = sP - BEHIND + randf() * (AHEAD + BEHIND)
			lane = randi() % road.lanes.size()
			var ok := absf(s - sP) > 45.0
			for t in taken:
				if t[1] == lane and absf(t[0] - s) < 34.0:
					ok = false
			tries += 1
			if ok or tries >= 40:
				break
		taken.append([s, lane])
		_place(c, s, lane)
		c.pds = _wrap(c.s - sP)


func _free(c: Dictionary, lane: int, back: float, front: float, pl = null) -> bool:
	var lat: float = road.lanes[lane]
	for o in cars:
		if o == c or (absf(o.lat - lat) > 2.2 and o.lane != lane):
			continue
		var d := _wrap(o.s - c.s)
		if d > -back and d < front:
			return false
	if pl != null:
		var d2 := _wrap(pl.s - c.s)
		var closing := maxf(0.0, pl.v - c.v)
		if absf(pl.lat - lat) < 2.6 and d2 > -(back + closing * 2.8) and d2 < front:
			return false
	return true


## pl = {s, lat, v, len, wid} in road coordinates. Returns {passes: [{gap, side}], hit: Dictionary or null}.
func update_traffic(dt: float, pl: Dictionary) -> Dictionary:
	var lanes: Array = road.lanes
	var out := {"passes": [], "hit": null}
	for c in cars:
		var target: float = lanes[c.lane]
		# --- car following (IDM): nearest vehicle ahead in this lane, the player included
		var gap := 1e9
		var dv := 0.0
		var lv := 0.0
		var cands := []
		for o in cars:
			if o != c:
				cands.append([o.s, o.lat, o.v, o.type.len])
		cands.append([pl.s, pl.lat, pl.v, pl.len])
		for q in cands:
			if absf(q[1] - c.lat) > 2.1:
				continue
			var d: float = _wrap(q[0] - c.s) - (q[3] + c.type.len) / 2.0
			if d > -1.0 and d < gap:
				gap = maxf(0.5, d)
				dv = c.v - q[2]
				lv = q[2]
		var want: float = 3.0 + c.v * 1.15 + c.v * dv / (2.0 * sqrt(1.5 * 2.6))
		var acc: float = 1.5 * (1.0 - pow(c.v / c.vDes, 4) - (pow(want / gap, 2) if gap < 200.0 else 0.0))
		c.v = maxf(0.0, c.v + maxf(-7.0, acc) * dt)
		if gap < 1.5:
			c.v = minf(c.v, maxf(0.0, lv))            # never drive into the vehicle ahead
		c.v = minf(c.v, c.vDes * 1.25)
		c.s += c.v * dt
		# --- lane changes: get round slower traffic, drift back out of the fast lanes when clear
		c.cool -= dt
		if absf(c.lat - target) > 0.02:
			c.lat += signf(target - c.lat) * minf(absf(target - c.lat), 1.25 * dt)
		elif c.cool <= 0.0:
			var to := -1
			if gap < 30.0 and dv > -0.5:
				for l in [c.lane + 1, c.lane - 1]:
					if l >= 0 and l < lanes.size() and _free(c, l, 16.0 + c.type.len, 30.0 + c.type.len, pl):
						to = l
						break
			elif randf() < 0.04 * dt:
				var l2: int = c.lane + (1 if randf() < 0.5 else -1)
				if l2 >= 0 and l2 < lanes.size() and _free(c, l2, 22.0, 36.0, pl):
					to = l2
			if to >= 0:
				c.lane = to
				c.cool = 5.0 + randf() * 7.0
			else:
				c.cool = 0.6
		# --- keep the traffic around the player
		var ds := _wrap(c.s - pl.s)
		if ds < -BEHIND or ds > AHEAD + 60.0:
			var ahead := ds < 0.0
			var s0: float = c.s
			var l0: int = c.lane
			var ok := false
			for k in 6:
				_place(c, pl.s + AHEAD - randf() * 140.0 if ahead else pl.s - BEHIND + randf() * 50.0)
				ok = _free(c, c.lane, 34.0 + c.type.len, 34.0 + c.type.len)
				if ok:
					break
			if not ok:
				c.s = s0
				c.lane = l0
				c.lat = lanes[l0]
			ds = _wrap(c.s - pl.s)
			c.pds = ds
		# --- interaction with the player. The lorry is only solid along its cab and rear wheels.
		var dLat: float = pl.lat - c.lat
		var halfW: float = (pl.wid + c.type.wid) / 2.0
		c.hitT = maxf(0.0, c.hitT - dt)
		var hit = null
		if absf(dLat) < halfW - 0.05:
			var parts: Array = c.type.get("solid", [[-c.type.len / 2.0, c.type.len / 2.0]])
			for seg in parts:
				var sds: float = ds + (seg[0] + seg[1]) / 2.0
				var halfL: float = (pl.len + seg[1] - seg[0]) / 2.0
				if absf(sds) < halfL and (hit == null or absf(sds) < absf(hit.ds)):
					hit = {"car": c, "ds": sds, "dLat": dLat, "halfL": halfL, "halfW": halfW, "fresh": c.hitT <= 0.0}
		if hit != null:
			if out.hit == null or absf(hit.ds) < absf(out.hit.ds):
				out.hit = hit
			c.hitT = 1.5
		elif c.pds > 0.0 and ds <= 0.0 and c.pds - ds < 25.0 and pl.v - c.v > 3.0 and c.hitT <= 0.0:
			out.passes.append({"gap": absf(dLat) - halfW, "side": signf(dLat) if dLat != 0.0 else 1.0})
		c.pds = ds
		# --- draw
		var p: Dictionary = road.at(c.s)
		var sl: float = (road.at(c.s + 3.0).y - road.at(c.s - 3.0).y) / 6.0
		var yaw: float = atan2(-p.tz, p.tx) + (target - c.lat) * 0.035
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, atan(sl))
		var xf := Transform3D(basis, Vector3(p.x + p.nx * c.lat, p.y, p.z + p.nz * c.lat))
		for mm in c.mm:
			mm.set_instance_transform(c.k, xf)
	return out
