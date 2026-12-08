extends Node3D
## Midnight Expressway — a port of buildHighway() from car-customizer/js/world.js.
##
## A 6.5 km four-lane elevated loop through a night city, with two tunnels, a suspension bridge over
## a river, street lamps, sign gantries and a few hundred lit tower blocks. Also answers the physics'
## questions: what is under the car (surface) and has it hit a barrier (collide).

const LANES := 4
const LW := 3.6                 # lane width
const SH := 1.3                 # hard shoulder
const TH := 5.8                 # tunnel height
const CTRL := [[0, 0], [500, 0], [900, -60], [1250, -260], [1420, -600], [1380, -980], [1120, -1250], [720, -1340], [300, -1300], [-80, -1380], [-460, -1300], [-700, -1040], [-760, -700], [-640, -380], [-380, -140], [-180, -20]]
const TUNNELS := [[0.512, 0.612], [0.845, 0.878]]
const BRIDGE := [0.165, 0.315]
const ELEV_T := [0.0, 0.06, 0.15, 0.2, 0.27, 0.33, 0.42, 0.5, 0.62, 0.7, 0.8, 0.9, 1.0]
const ELEV_Y := [9.0, 9.0, 12.0, 27.0, 27.0, 12.0, 9.0, 3.5, 3.5, 9.0, 14.0, 9.0, 9.0]
const MeshKitRef := preload("res://scripts/mesh_kit.gd")


## Road the traffic drives on: lane offsets, loop length and a point-at-distance query.
class Road:
	extends RefCounted
	var P: Array
	var N: int
	var ds: float
	var len: float
	var half: float
	var lanes: Array

	func at(s: float) -> Dictionary:
		s = fposmod(s, len)
		var f := s / ds
		var i := int(floor(f)) % N
		var a: Dictionary = P[i]
		var b: Dictionary = P[(i + 1) % N]
		var u := f - floor(f)
		return {"x": lerpf(a.x, b.x, u), "y": lerpf(a.y, b.y, u), "z": lerpf(a.z, b.z, u), "tx": a.tx, "tz": a.tz, "nx": a.nx, "nz": a.nz, "tun": a.tun}


var road := Road.new()
var P: Array = []
var N := 0
var ds := 0.0
var half := LANES * LW / 2.0 + SH
var night := true
var _idx := 0
var _last = null
var _rng := 99


func _rand() -> float:
	_rng = (_rng * 1664525 + 1013904223) & 0xffffffff
	return float(_rng) / 4294967296.0


func _ready() -> void:
	_build_path()
	_build_road()
	_build_tunnels()
	_build_lamps_and_signs()
	_build_bridge()
	_build_city()


# ---------------------------------------------------------------------------
# Centreline
# ---------------------------------------------------------------------------

## Closed centripetal Catmull-Rom through the control points, resampled every ~4 m by arc length.
func _build_path() -> void:
	var pts := []
	for c in CTRL:
		pts.append(Vector2(c[0], c[1]))
	var n := pts.size()
	var dense := []
	for i in n:
		var p0: Vector2 = pts[(i - 1 + n) % n]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[(i + 1) % n]
		var p3: Vector2 = pts[(i + 2) % n]
		var t0 := 0.0
		var t1 := t0 + sqrt(p0.distance_to(p1))
		var t2 := t1 + sqrt(p1.distance_to(p2))
		var t3 := t2 + sqrt(p2.distance_to(p3))
		for k in 200:
			var t := lerpf(t1, t2, k / 200.0)
			var a1 := p0 * (t1 - t) / (t1 - t0) + p1 * (t - t0) / (t1 - t0)
			var a2 := p1 * (t2 - t) / (t2 - t1) + p2 * (t - t1) / (t2 - t1)
			var a3 := p2 * (t3 - t) / (t3 - t2) + p3 * (t - t2) / (t3 - t2)
			var b1 := a1 * (t2 - t) / (t2 - t0) + a2 * (t - t0) / (t2 - t0)
			var b2 := a2 * (t3 - t) / (t3 - t1) + a3 * (t - t1) / (t3 - t1)
			dense.append(b1 * (t2 - t) / (t2 - t1) + b2 * (t - t1) / (t2 - t1))
	var cum := [0.0]
	for i in range(1, dense.size() + 1):
		cum.append(cum[i - 1] + dense[i - 1].distance_to(dense[i % dense.size()]))
	var total: float = cum[cum.size() - 1]
	N = int(round(total / 4.0))
	ds = total / N
	var raw := []
	var j := 0
	for i in N:
		var s := i * ds
		while cum[j + 1] < s:
			j += 1
		var u: float = (s - cum[j]) / maxf(1e-9, cum[j + 1] - cum[j])
		raw.append(dense[j].lerp(dense[(j + 1) % dense.size()], u))
	for i in N:
		var a: Vector2 = raw[(i + N - 1) % N]
		var b: Vector2 = raw[(i + 1) % N]
		var t := (b - a).normalized()
		var tt := float(i) / N
		P.append({"x": raw[i].x, "z": raw[i].y, "y": _elev(tt), "tx": t.x, "tz": t.y, "nx": -t.y, "nz": t.x,
			"tun": _in(tt, TUNNELS[0]) or _in(tt, TUNNELS[1]), "br": _in(tt, BRIDGE)})
	road.P = P
	road.N = N
	road.ds = ds
	road.len = total
	road.half = half
	road.lanes = []
	for l in LANES:
		road.lanes.append((l - (LANES - 1) / 2.0) * LW)


static func _in(t: float, r: Array) -> bool:
	return t >= r[0] and t <= r[1]


## Monotone cubic (PCHIP) interpolation of the elevation profile.
static func _elev(x: float) -> float:
	var xs := ELEV_T
	var ys := ELEV_Y
	var n := xs.size()
	var h := []
	var d := []
	for i in n - 1:
		h.append(xs[i + 1] - xs[i])
		d.append((ys[i + 1] - ys[i]) / h[i])
	var m := []
	m.resize(n)
	m[0] = d[0]
	m[n - 1] = d[n - 2]
	for i in range(1, n - 1):
		m[i] = 0.0 if d[i - 1] * d[i] <= 0.0 else (2.0 * d[i - 1] * d[i]) / (d[i - 1] + d[i])
	x = clampf(x, xs[0], xs[n - 1])
	var i := 0
	while i < n - 2 and x > xs[i + 1]:
		i += 1
	var t: float = (x - xs[i]) / h[i]
	var t2 := t * t
	var t3 := t2 * t
	return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h[i] * m[i] + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h[i] * m[i + 1]


# ---------------------------------------------------------------------------
# Mesh helpers
# ---------------------------------------------------------------------------

## Ribbon between two lateral offsets / heights along the road, only where filter(point) holds.
func _strip(o0: float, dy0: float, o1: float, dy1: float, vs := 10.0, filter := "", u0 := 0.0, u1 := 1.0) -> ArrayMesh:
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in N:
		var a: Dictionary = P[i]
		var b: Dictionary = P[(i + 1) % N]
		if filter == "open" and (a.tun or b.tun):
			continue
		if filter == "tun" and not (a.tun and b.tun):
			continue
		var A0 := Vector3(a.x + a.nx * o0, a.y + dy0, a.z + a.nz * o0)
		var A1 := Vector3(a.x + a.nx * o1, a.y + dy1, a.z + a.nz * o1)
		var B0 := Vector3(b.x + b.nx * o0, b.y + dy0, b.z + b.nz * o0)
		var B1 := Vector3(b.x + b.nx * o1, b.y + dy1, b.z + b.nz * o1)
		var va := i * ds / vs
		var vb := (i + 1) * ds / vs
		var n := (B0 - A0).cross(A1 - A0).normalized()
		if dy0 == dy1 and n.y < 0.0:
			n = -n                     # flat ribbons face up
		for q in [[A0, Vector2(u0, va)], [B0, Vector2(u0, vb)], [B1, Vector2(u1, vb)], [A0, Vector2(u0, va)], [B1, Vector2(u1, vb)], [A1, Vector2(u1, va)]]:
			v.append(q[0]); nrm.append(n); uv.append(q[1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	var mesh := ArrayMesh.new()
	if not v.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _add(mesh: Mesh, mat: Material, shadows := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func mat(c: Color, rough := 0.8, metal := 0.0, double := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if double:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Self-lit surface (lamps, neon, beacons): black albedo plus emission, so it glows with the bloom.
static func emissive(c: Color, energy := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func tex_from(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func textured(t: Texture2D, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _box(size: Vector3, m: Material, p: Dictionary, off: float, y: float, yaw: float) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = m
	mi.position = Vector3(p.x + p.nx * off, y, p.z + p.nz * off)
	mi.rotation.y = yaw
	add_child(mi)
	return mi


static func _yaw(p: Dictionary) -> float:
	return atan2(-p.tz, p.tx)


# ---------------------------------------------------------------------------
# Road, barriers, deck
# ---------------------------------------------------------------------------

func _build_road() -> void:
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color8(38, 40, 44))
	var m := w / (half * 2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9000:
		var g := rng.randf_range(30, 56) / 255.0
		var px := rng.randi_range(0, w - 2)
		var py := rng.randi_range(0, h - 2)
		var old := img.get_pixel(px, py)
		img.fill_rect(Rect2i(px, py, 2, 2), old.lerp(Color(g, g, g + 0.008), 0.5))
	for l in LANES:   # tyre tracks
		for off in [0.75, 2.35]:
			img.fill_rect(Rect2i(int((SH + l * LW + off) * m), 0, int(0.5 * m), h), Color8(30, 31, 34))
	var white := Color8(230, 230, 230)
	img.fill_rect(Rect2i(int((SH - 0.15) * m), 0, max(1, int(0.16 * m)), h), white)
	img.fill_rect(Rect2i(int((half * 2.0 - SH) * m), 0, max(1, int(0.16 * m)), h), white)
	for l in range(1, LANES):
		img.fill_rect(Rect2i(int((SH + l * LW - 0.07) * m), 0, max(1, int(0.14 * m)), h / 2), white)
	var road_m := textured(tex_from(img), 0.62, 0.08)
	var road_mi := _add(_strip(-half, 0.0, half, 0.0, 12.0), road_m)
	road_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# barriers, deck fascia and underside
	var wimg := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	wimg.fill(Color8(139, 142, 148))
	wimg.fill_rect(Rect2i(0, 0, 64, 6), Color8(111, 114, 120))
	wimg.fill_rect(Rect2i(0, 54, 64, 10), Color8(111, 114, 120))
	wimg.fill_rect(Rect2i(28, 22, 8, 8), Color8(255, 179, 71))
	var wall_m := textured(tex_from(wimg), 0.8)
	var conc := mat(Color8(85, 88, 94), 0.9)
	for s in [1.0, -1.0]:
		_add(_strip(s * half, 0.0, s * half, 1.05, 4.0, "open"), wall_m, true)
		_add(_strip(s * half, 1.05, s * (half + 0.35), 1.05, 10.0, "open"), conc)
		_add(_strip(s * (half + 0.35), 1.05, s * (half + 0.35), -1.3, 10.0, "open"), conc)
	_add(_strip(-half - 0.35, -1.3, half + 0.35, -1.3, 10.0, "open"), conc)

	# pillars under the deck
	var pil := []
	for i in range(0, N, 11):
		if P[i].y > 2.6:
			pil.append(P[i])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(2.2, 1.0, half * 1.1)
	mm.mesh = bm
	mm.instance_count = pil.size()
	for i in pil.size():
		var p: Dictionary = pil[i]
		var ph: float = p.y - 1.3
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _yaw(p)).scaled(Vector3(1, ph, 1)), Vector3(p.x, ph / 2.0, p.z)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = conc
	add_child(mmi)

	# city ground
	var gimg := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	gimg.fill(Color8(13, 14, 18))
	for e in [Rect2i(0, 0, 256, 5), Rect2i(0, 251, 256, 5), Rect2i(0, 0, 5, 256), Rect2i(251, 0, 5, 256)]:
		gimg.fill_rect(e, Color8(28, 29, 36))
	for i in 80:
		var c := Color(1.0, 0.8, 0.55) if randf() < 0.5 else Color(0.75, 0.86, 1.0)
		gimg.fill_rect(Rect2i(randi_range(0, 254), randi_range(0, 254), 2, 2), c)
	var gm := textured(tex_from(gimg), 0.9)
	gm.uv1_scale = Vector3(87.5, 87.5, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(7000, 7000)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = gm
	ground.position = Vector3(330, 0, -690)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)


# ---------------------------------------------------------------------------
# Tunnels
# ---------------------------------------------------------------------------

func _build_tunnels() -> void:
	var timg := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	timg.fill(Color8(185, 179, 159))
	for i in 9:
		timg.fill_rect(Rect2i(min(127, i * 16), 0, 1, 128), Color8(150, 145, 130))
		timg.fill_rect(Rect2i(0, min(127, i * 16), 128, 1), Color8(150, 145, 130))
	timg.fill_rect(Rect2i(0, 102, 128, 8), Color8(93, 106, 90))
	timg.fill_rect(Rect2i(0, 114, 128, 14), Color8(74, 76, 80))
	var tile_m := textured(tex_from(timg), 0.6)
	var ceil_m := mat(Color8(29, 29, 32), 0.9)
	var light_m := emissive(Color(1.0, 0.89, 0.69), 3.0)
	var conc := mat(Color8(85, 88, 94), 0.9)
	for s in [1.0, -1.0]:
		_add(_strip(s * half, 0.0, s * half, TH, 6.0, "tun"), tile_m)
		_add(_strip(s * (half - 0.9), TH - 0.02, s * (half - 0.2), TH - 0.02, 5.0, "tun"), light_m)
		_add(_strip(s * (half + 1.2), -1.3, s * (half + 1.2), TH + 1.3, 10.0, "tun"), conc)
	_add(_strip(-half, TH, half, TH, 10.0, "tun"), ceil_m)
	_add(_strip(-half - 1.2, TH + 1.3, half + 1.2, TH + 1.3, 10.0, "tun"), conc)
	# warm light on the tunnel floor
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.69, 0.38, 0.16)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_add(_strip(-half, 0.03, half, 0.03, 10.0, "tun"), glow)
	# portals
	for tr in TUNNELS:
		for t in tr:
			var p: Dictionary = P[int(round(t * N)) % N]
			_box(Vector3(1.5, 3.2, half * 2.0 + 4.4), conc, p, 0.0, p.y + TH + 1.1, _yaw(p))
			for s in [1.0, -1.0]:
				_box(Vector3(1.5, TH + 2.6, 1.9), conc, p, s * (half + 1.1), p.y + TH / 2.0, _yaw(p))


# ---------------------------------------------------------------------------
# Street lamps and sign gantries
# ---------------------------------------------------------------------------

func _build_lamps_and_signs() -> void:
	var lamps := []
	for i in range(4, N, 9):
		if not P[i].tun:
			lamps.append([P[i], 1.0 if (i / 9) % 2 else -1.0])
	var pole_m := mat(Color8(42, 45, 51), 0.5, 0.7, false)
	var head_m := emissive(Color(1.0, 0.85, 0.63), 2.5)
	var parts := [
		[_cyl(0.1, 0.14, 9.0), pole_m, func(p, s): return [s * (half + 0.18), 5.5]],
		[_boxm(Vector3(0.14, 0.14, 3.0)), pole_m, func(p, s): return [s * (half - 1.3), 9.9]],
		[_boxm(Vector3(0.5, 0.14, 1.3)), head_m, func(p, s): return [s * (half - 2.6), 9.85]],
	]
	for part in parts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = part[0]
		mm.instance_count = lamps.size()
		for i in lamps.size():
			var p: Dictionary = lamps[i][0]
			var o: Array = part[2].call(p, lamps[i][1])
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _yaw(p)), Vector3(p.x + p.nx * o[0], p.y + o[1], p.z + p.nz * o[0])))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = part[1]
		add_child(mmi)
	# light pools on the road under each lamp
	var pimg := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for j in 64:
		for i in 64:
			var d := Vector2(i - 31.5, j - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0) * 0.5
			pimg.set_pixel(i, j, Color(a, a * 0.8, a * 0.55, 1.0))
	var pool_m := StandardMaterial3D.new()
	pool_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pool_m.albedo_texture = ImageTexture.create_from_image(pimg)
	pool_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pool_m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pool_m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var pm := PlaneMesh.new()
	pm.size = Vector2(26, 20)
	var mm2 := MultiMesh.new()
	mm2.transform_format = MultiMesh.TRANSFORM_3D
	mm2.mesh = pm
	mm2.instance_count = lamps.size()
	for i in lamps.size():
		var p: Dictionary = lamps[i][0]
		var o: float = lamps[i][1] * half * 0.45
		mm2.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _yaw(p)), Vector3(p.x + p.nx * o, p.y + 0.045, p.z + p.nz * o)))
	var pmi := MultiMeshInstance3D.new()
	pmi.multimesh = mm2
	pmi.material_override = pool_m
	pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pmi)

	# overhead sign gantries with green boards
	var boards := ["C1  INNER LOOP", "BAYSHORE  →  WANGAN", "TUNNEL  AHEAD", "HARBOUR  BRIDGE", "KEEP  LEFT  ·  80"]
	var board_m := mat(Color8(11, 90, 58), 0.6, 0.0)
	var gi := 0
	for i in range(60, N, 150):
		var p: Dictionary = P[i]
		if p.tun or P[(i + 20) % N].tun:
			continue
		var yaw := _yaw(p)
		for s in [1.0, -1.0]:
			_box(Vector3(0.4, 7.6, 0.4), pole_m, p, s * (half + 0.6), p.y + 3.8, yaw)
		_box(Vector3(0.5, 0.7, half * 2.0 + 1.6), pole_m, p, 0.0, p.y + 7.4, yaw)
		gi += 1
		var side := 3.0 if gi % 2 else -3.0
		var panel := _box(Vector3(0.1, 2.5, 10.5), board_m, p, side, p.y + 6.4, yaw)
		var lbl := Label3D.new()
		lbl.text = boards[gi % boards.size()]
		lbl.font_size = 96
		lbl.pixel_size = 0.012
		lbl.modulate = Color(0.95, 0.97, 0.96)
		lbl.outline_size = 0
		lbl.position = Vector3(-0.08, 0, 0)
		lbl.rotation.y = -PI / 2       # face the oncoming traffic
		panel.add_child(lbl)


func _cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 6
	return c


func _boxm(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


# ---------------------------------------------------------------------------
# Suspension bridge
# ---------------------------------------------------------------------------

var _river_center := Vector2.ZERO
var _river_dir := Vector2.RIGHT
const RIVER_HALF := 250.0

func _build_bridge() -> void:
	var b0 := int(round(BRIDGE[0] * N))
	var b1 := int(round(BRIDGE[1] * N))
	var t1 := int(round(lerpf(b0, b1, 0.26)))
	var t2 := int(round(lerpf(b0, b1, 0.74)))
	var tower_m := mat(Color8(143, 150, 163), 0.6, 0.3, false)
	var blue := emissive(Color(0.31, 0.66, 1.0), 2.0)
	var red := emissive(Color(1.0, 0.16, 0.16), 2.0)
	var TOP := 62.0
	for ti in [t1, t2]:
		var p: Dictionary = P[ti]
		var yaw := _yaw(p)
		for s in [1.0, -1.0]:
			_box(Vector3(3, p.y + TOP, 3), tower_m, p, s * (half + 2.2), (p.y + TOP) / 2.0, yaw)
			_box(Vector3(0.3, TOP - 6.0, 0.3), blue, p, s * (half + 0.55), p.y + TOP / 2.0 + 2.0, yaw)
			_box(Vector3(0.8, 0.8, 0.8), red, p, s * (half + 2.2), p.y + TOP + 0.6, yaw)
		for yy in [TOP - 3.0, TOP * 0.55, 9.0]:
			_box(Vector3(2.4, 2.6, half * 2.0 + 4.4), tower_m, p, 0.0, p.y + yy, yaw)
	var cable_y := func(i: int) -> float:
		if i <= t1:
			var u := float(i - b0) / (t1 - b0)
			return 2.0 + (TOP - 2.0) * u * u
		if i >= t2:
			var u2 := float(b1 - i) / (b1 - t2)
			return 2.0 + (TOP - 2.0) * u2 * u2
		var u3 := float(i - t1) / (t2 - t1)
		return 7.0 + (TOP - 7.0) * pow(2.0 * u3 - 1.0, 2)
	var cab := MeshKitRef.new()
	for s in [1.0, -1.0]:
		var prev = null
		for i in range(b0, b1 + 1, 3):
			var p: Dictionary = P[i]
			var cy: float = cable_y.call(i)
			var pt := Vector3(p.x + p.nx * s * (half + 2.2), p.y + cy, p.z + p.nz * s * (half + 2.2))
			if prev != null:
				cab.strut("c", prev, pt, 0.5)
			prev = pt
			if i % 6 == 0 and cy > 3.0:
				cab.strut("c", Vector3(pt.x, p.y + 0.5, pt.z), pt, 0.12)
	var res: Dictionary = cab.build(["c"])
	var cmi := MeshInstance3D.new()
	cmi.mesh = res.mesh
	cmi.material_override = mat(Color8(111, 134, 181), 0.5, 0.4, false)
	add_child(cmi)
	# the river
	var pm: Dictionary = P[int(round((b0 + b1) / 2.0))]
	_river_center = Vector2(pm.x, pm.z)
	_river_dir = Vector2(pm.tx, pm.tz)
	var water := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(RIVER_HALF * 2.0, 5200)
	water.mesh = wp
	var wm := mat(Color8(10, 26, 46), 0.12, 0.75, false)
	water.material_override = wm
	water.position = Vector3(pm.x, 0.2, pm.z)
	water.rotation.y = _yaw(pm)
	add_child(water)


func _in_river(x: float, z: float) -> bool:
	return absf((x - _river_center.x) * _river_dir.x + (z - _river_center.y) * _river_dir.y) < RIVER_HALF + 14.0


# ---------------------------------------------------------------------------
# City: tower blocks with lit windows, neon signs, aircraft beacons
# ---------------------------------------------------------------------------

func _build_city() -> void:
	var CELL := 60.0
	var hash := {}
	for i in N:
		var k := Vector2i(floori(P[i].x / CELL), floori(P[i].z / CELL))
		if not hash.has(k):
			hash[k] = []
		hash[k].append(i)
	var road_dist := func(x: float, z: float) -> float:
		var best := 1e12
		var cx := floori(x / CELL)
		var cz := floori(z / CELL)
		for a in range(-3, 4):
			for b in range(-3, 4):
				var l = hash.get(Vector2i(cx + a, cz + b))
				if l != null:
					for i in l:
						best = minf(best, pow(P[i].x - x, 2) + pow(P[i].z - z, 2))
		return sqrt(best)
	var facades := [_facade(Color8(21, 23, 28), 0.3, 0.2), _facade(Color8(27, 26, 31), 0.22, 0.7), _facade(Color8(16, 19, 24), 0.45, 0.5)]
	var mats := []
	for t in facades:
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
		m.emission_enabled = true
		m.emission = Color.WHITE
		m.emission_texture = t
		m.emission_energy_multiplier = 0.85
		m.roughness = 0.6
		m.metallic = 0.3
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mats.append(m)
	var geo := [[[], [], []], [[], [], []], [[], [], []]]      # per facade: vertices, normals, uvs
	var neon_cols := [Color.hex(0xff2d78ff), Color.hex(0x22d3eeff), Color.hex(0xff5a1fff), Color.hex(0xa855f7ff), Color.hex(0x4ade80ff)]
	var neon := MeshKitRef.new()
	var beacons := MeshKitRef.new()
	var x := -1100.0
	while x <= 1750.0:
		var z := -1700.0
		while z <= 330.0:
			var bx := x + (_rand() - 0.5) * 16.0
			var bz := z + (_rand() - 0.5) * 16.0
			var d: float = road_dist.call(bx, bz)
			var skip := _rand() < 0.18
			if not (d < 30.0 or d > 210.0 or _in_river(bx, bz) or skip):
				var down := maxf(0.0, 1.0 - Vector2(bx - 330.0, bz + 660.0).length() / 900.0)
				var w := 20.0 + _rand() * 14.0
				var dp := 20.0 + _rand() * 14.0
				var h := 14.0 + _rand() * 34.0 + down * _rand() * 150.0 + (_rand() * 40.0 if d > 120.0 else 0.0)
				_building(geo[int(_rand() * 3.0) % 3], bx, bz, w, h, dp)
				if h > 90.0:
					beacons.box("b", 1.2, 1.2, 1.2, bx, h + 0.8, bz)
				if d < 70.0 and _rand() < 0.3:
					neon.box(str(int(_rand() * 5.0) % 5), w * 0.7, 2.2, 0.4, bx, 8.0 + _rand() * (h * 0.5), bz + (1.0 if _rand() < 0.5 else -1.0) * (dp / 2.0 + 0.3))
			z += 44.0
		x += 44.0
	for i in 3:
		if geo[i][0].is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(geo[i][0])
		arr[Mesh.ARRAY_NORMAL] = PackedVector3Array(geo[i][1])
		arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array(geo[i][2])
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mats[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	var b: Dictionary = beacons.build(["b"])
	if not b.slots.is_empty():
		_add(b.mesh, emissive(Color(1, 0.19, 0.19), 2.0))
	var neon_meshes: Dictionary = neon.build_each()
	for k in neon_meshes:
		_add(neon_meshes[k], emissive(neon_cols[int(k)], 2.5))


## Window grid texture: dark wall, a share of windows lit warm or cool.
func _facade(wall: Color, lit: float, cool: float) -> ImageTexture:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(wall)
	for y in 8:
		for x in 8:
			var c := Color8(11, 16, 24)
			if randf() < lit:
				c = Color8(191, 224, 255) if randf() < cool else Color8(255, 213, 138)
			img.fill_rect(Rect2i(x * 32 + 7, y * 32 + 8, 18, 17), c)
	return tex_from(img)


## One tower block (no bottom face) with windows scaled to its size; the roof samples a dark texel.
func _building(g: Array, bx: float, bz: float, w: float, h: float, dp: float) -> void:
	var x0 := bx - w / 2.0
	var x1 := bx + w / 2.0
	var z0 := bz - dp / 2.0
	var z1 := bz + dp / 2.0
	var ru_w := roundf(w / 3.2) / 8.0
	var ru_d := roundf(dp / 3.2) / 8.0
	var rv := roundf(h / 3.4) / 8.0
	# each face: 4 corners counter-clockwise from outside, normal, u repeat
	var faces := [
		[Vector3(x1, 0, z1), Vector3(x1, 0, z0), Vector3(x1, h, z0), Vector3(x1, h, z1), Vector3.RIGHT, ru_d],
		[Vector3(x0, 0, z0), Vector3(x0, 0, z1), Vector3(x0, h, z1), Vector3(x0, h, z0), Vector3.LEFT, ru_d],
		[Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(x1, h, z1), Vector3(x0, h, z1), Vector3.BACK, ru_w],
		[Vector3(x1, 0, z0), Vector3(x0, 0, z0), Vector3(x0, h, z0), Vector3(x1, h, z0), Vector3.FORWARD, ru_w],
	]
	for f in faces:
		var a: Vector3 = f[0]; var b: Vector3 = f[1]; var c: Vector3 = f[2]; var d: Vector3 = f[3]
		var ua := Vector2(0, rv); var ub := Vector2(f[5], rv); var uc := Vector2(f[5], 0); var ud := Vector2(0, 0)
		# Godot front faces are clockwise: a, c, b and a, d, c
		for q in [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]:
			g[0].append(q[0]); g[1].append(f[4]); g[2].append(q[1])
	var top := [Vector3(x0, h, z1), Vector3(x1, h, z1), Vector3(x1, h, z0), Vector3(x0, h, z0)]
	for q in [top[0], top[2], top[1], top[0], top[3], top[2]]:
		g[0].append(q); g[1].append(Vector3.UP); g[2].append(Vector2(0.01, 0.01))



# ---------------------------------------------------------------------------
# Physics queries
# ---------------------------------------------------------------------------

func spawn() -> Dictionary:
	var p := road.at(40.0)
	return {"x": p.x + p.nx * road.lanes[1], "z": p.z + p.nz * road.lanes[1], "psi": atan2(-p.tz, p.tx)}


func reset() -> void:
	_idx = int(round(40.0 / ds))
	_last = null


## What is under the car at (x, z): grip, drag, height, slope, road frame and distance along the loop.
func surface(x: float, z: float) -> Dictionary:
	var best := 1e12
	var bi := _idx
	for k in range(-50, 51):
		var i := (_idx + k + N) % N
		var d: float = pow(P[i].x - x, 2) + pow(P[i].z - z, 2)
		if d < best:
			best = d
			bi = i
	if best > 3600.0:
		for i in range(0, N, 4):
			var d2: float = pow(P[i].x - x, 2) + pow(P[i].z - z, 2)
			if d2 < best:
				best = d2
				bi = i
	_idx = bi
	var p: Dictionary = P[bi]
	var rx: float = x - p.x
	var rz: float = z - p.z
	var along: float = rx * p.tx + rz * p.tz
	var lat: float = rx * p.nx + rz * p.nz
	var slope: float = (P[(bi + 1) % N].y - P[(bi + N - 1) % N].y) / (2.0 * ds)
	_last = {"p": p, "along": along, "lat": lat}
	return {"grip": 1.0, "drag": 0.0, "off": 0.0, "y": p.y + along * slope, "slope": slope, "tx": p.tx, "tz": p.tz, "nx": p.nx, "nz": p.nz, "s": bi * ds + along, "lat": lat, "tunnel": p.tun}


## Barrier contact after surface(): {x, z, nx, nz} to push the car back to, or null.
func collide():
	var lim := half - 0.95
	if _last == null or absf(_last.lat) <= lim:
		return null
	var p: Dictionary = _last.p
	var sg := signf(_last.lat)
	return {"x": p.x + p.tx * _last.along + p.nx * sg * lim, "z": p.z + p.tz * _last.along + p.nz * sg * lim, "nx": -sg * p.nx, "nz": -sg * p.nz}


func respawn() -> Dictionary:
	var p: Dictionary = P[_idx]
	var l: float = road.lanes[0]
	if _last != null:
		for q in road.lanes:
			if absf(q - _last.lat) < absf(l - _last.lat):
				l = q
	return {"x": p.x + p.nx * l, "z": p.z + p.nz * l, "psi": atan2(-p.tz, p.tx)}
