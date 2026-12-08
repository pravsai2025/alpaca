extends RefCounted
## Low-poly traffic vehicles — a port of car-customizer/js/trafficcars.js.
##
## Each vehicle is lofted from cross-sections along its length (x forward, y up, z sideways, origin on
## the ground at the middle of the vehicle): sloped bonnet, raked windscreen, cabin and roof, wheel
## arches cut into the sides. Every part lands in a material slot; one mesh per slot per vehicle type
## is drawn with a MultiMesh, so a whole type of traffic costs one draw call per material.

const MeshKit := preload("res://scripts/mesh_kit.gd")

const SLOTS := ["paint", "paint2", "trim", "tyre", "glass", "metal", "tail", "head", "glowTail", "glowHead", "pool"]

## The lorry: between the tractor's drive axles and the trailer's rear bogie there is nothing under the
## trailer floor (clear metres above the road), so cars can drive underneath. solid = parts of the
## length (local x ranges) that are solid all the way down.
const TRUCK := {"XF": 6.6, "XR": -6.6, "clear": 1.75, "solid": [[1.9, 6.6], [-6.6, -4.6]]}

## len / wid are the collision footprint used by the AI.
const TYPES := [
	{"id": "sedan", "n": 12, "len": 4.6, "wid": 1.82, "vMul": 1.0},
	{"id": "hatch", "n": 9, "len": 4.1, "wid": 1.78, "vMul": 1.02},
	{"id": "suv", "n": 9, "len": 4.75, "wid": 1.95, "vMul": 0.97},
	{"id": "van", "n": 6, "len": 5.1, "wid": 2.0, "vMul": 0.92},
	{"id": "pickup", "n": 5, "len": 5.3, "wid": 1.95, "vMul": 0.95},
	{"id": "truck", "n": 5, "len": 13.2, "wid": 2.5, "vMul": 0.8, "solid": [[1.9, 6.6], [-6.6, -4.6]]},
]

# Real-world colour mix: lots of white, silver, grey and black, some blues and reds, the odd bright one.
const CAR_COLORS := [0xf2f2f0, 0xe9e9e6, 0xb9bdc4, 0xa4a8ae, 0x6b7078, 0x3b3f46, 0x15171b, 0x0e0f12, 0x1b3a6b, 0x2459c6, 0x8f1218, 0xc4161c, 0x1f4a35, 0x6e7b5a, 0xcab48a, 0x5a2a1e, 0xe06a1b, 0x2a7f9a]
const VAN_COLORS := [0xf4f4f2, 0xf4f4f2, 0xe8e8e6, 0xb9bdc4, 0x23272e, 0x1d4fa8, 0xc4161c, 0xf2c100]
const CAB_COLORS := [0xc4161c, 0x1d4fa8, 0xf4f4f2, 0x15171b, 0x1f6a3d, 0xe06a1b, 0x6b7078, 0x8f1218]
const TRAILER_COLORS := [0xf4f4f2, 0xe3e4e6, 0xc8ccd2, 0x9aa0a8, 0x1d4fa8, 0xc4161c, 0x2c3138]

static var _cache := {}
static var BODY := func(st: Dictionary) -> Array: return body_ring(st)
static var CABIN := func(st: Dictionary) -> Array: return cabin_ring(st)


static func color_for(id: String, k: int, second := false) -> Color:
	var h := (k * 2654435761) & 0xffffffff
	var list: Array
	var i: int
	if id == "truck":
		list = TRAILER_COLORS if second else CAB_COLORS
		i = ((h >> 5) + k) if second else (h + k * 3)
	elif id == "van":
		list = VAN_COLORS
		i = h + k
	else:
		list = CAR_COLORS
		i = (h >> 3) + k * 5 + id.length()
	return Color.hex((list[posmod(i, list.size())] << 8) | 0xff)


## {slot name: ArrayMesh} for one vehicle type (cached).
static func meshes(id: String) -> Dictionary:
	if not _cache.has(id):
		var kit := MeshKit.new()
		match id:
			"sedan": _car(kit, _sedan())
			"hatch": _car(kit, _hatch())
			"suv": _car(kit, _suv())
			"van": _car(kit, _van())
			"pickup": _car(kit, _pickup())
			"truck": _truck(kit)
		_cache[id] = kit.build_each()
	return _cache[id]


# ---------------------------------------------------------------------------
# Cross-sections and helpers
# ---------------------------------------------------------------------------

static func _interp(keys: Array, x: float) -> float:
	if x <= keys[0][0]:
		return keys[0][1]
	for i in range(1, keys.size()):
		if x <= keys[i][0]:
			var x0: float = keys[i - 1][0]; var y0: float = keys[i - 1][1]
			var x1: float = keys[i][0]; var y1: float = keys[i][1]
			return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
	return keys[keys.size() - 1][1]


## Rounded-box cross-section: narrower at the sill, full width through the doors, tucked in at the shoulder.
static func body_ring(st: Dictionary) -> Array:
	var h: float = st.yt - st.yb
	var w: float = st.w
	var wt: float = st.wt
	var pts := [Vector2(w * 0.86, st.yb), Vector2(w, st.yb + h * 0.2), Vector2(w, st.yt - h * 0.3), Vector2((w + wt) / 2.0, st.yt - h * 0.07), Vector2(wt, st.yt)]
	var out := pts.duplicate()
	for i in range(pts.size() - 1, -1, -1):
		out.append(Vector2(-pts[i].x, pts[i].y))
	return out


## Greenhouse cross-section: belt line to roof, leaning in.
static func cabin_ring(st: Dictionary) -> Array:
	return [Vector2(st.w, st.yb), Vector2(st.wt, st.yt), Vector2(-st.wt, st.yt), Vector2(-st.w, st.yb)]


## Soft-edged box (a short loft) for bumpers and the trailer.
static func _rbox(kit, slot: String, x0: float, x1: float, y0: float, y1: float, hw: float, inset := 0.1) -> void:
	var e := minf(inset, (x1 - x0) / 3.0)
	var st := []
	var xs := [x0, x0 + e, x1 - e, x1]
	for i in 4:
		var w := hw - e * 0.6 if (i == 0 or i == 3) else hw
		st.append({"x": xs[i], "yb": y0, "yt": y1, "w": w, "wt": w - e * 0.5})
	kit.loft(slot, st, BODY)


## A flat panel lying on the cabin side: pts are Vector2(x, y) corners, z follows the glass as it leans in.
static func _side_panel(kit, slot: String, pts: Array, z_at: Callable, s: float, off := 0.008) -> void:
	var P := []
	for p in pts:
		P.append(Vector3(p.x, p.y, s * (z_at.call(p.y) + off)))
	for i in range(1, P.size() - 1):
		var a: Vector3 = P[0]; var b: Vector3 = P[i]; var c: Vector3 = P[i + 1]
		var nz := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
		if nz * s > 0.0:
			kit.tri(slot, a, b, c)
		else:
			kit.tri(slot, a, c, b)


static func _wheel(kit, x: float, r: float, tw: float, zc: float, rim_r := 0.62) -> void:
	for s in [1.0, -1.0]:
		kit.cylinder("tyre", r, r * 0.97, tw, Vector3(x, r, s * zc), "z", 14)
		kit.cylinder("metal", r * rim_r, r * rim_r * 0.92, 0.03, Vector3(x, r, s * (zc + tw / 2.0 + 0.005)), "z", 12)
		kit.cylinder("trim", r * 0.16, r * 0.16, 0.035, Vector3(x, r, s * (zc + tw / 2.0 + 0.02)), "z", 8)


## Lower body from rear bumper to front bumper; the bottom rises over each wheel to cut the arches.
static func _lower_body(kit, o: Dictionary, slot := "paint") -> Dictionary:
	var R: float = o.r + 0.07
	var xr: float = o.xr
	var xf: float = o.xf
	var xs := {}
	for x in [xr, xr + 0.05, xr + 0.14, xr + 0.3, xf - 0.3, xf - 0.14, xf - 0.05, xf]:
		xs[snappedf(x, 0.0001)] = true
	for kx in o.top:
		if kx[0] > xr and kx[0] < xf:
			xs[snappedf(kx[0], 0.0001)] = true
	for wx in o.wheels:
		xs[snappedf(wx - R - 0.02, 0.0001)] = true
		xs[snappedf(wx + R + 0.02, 0.0001)] = true
		for k in 9:
			xs[snappedf(wx - R * cos(PI * k / 8.0), 0.0001)] = true
	var sorted := []
	for x in xs:
		if x >= xr and x <= xf:
			sorted.append(x)
	sorted.sort()
	var yb := func(x: float) -> float:
		var e := minf(x - xr, xf - x)
		var y: float = o.bump + (o.sill - o.bump) * minf(1.0, e / 0.45)
		for wx in o.wheels:
			var dd := absf(x - wx)
			if dd <= R:
				y = maxf(y, o.r + sqrt(R * R - dd * dd) * 0.98)
		return y
	var w_at := func(x: float) -> float:
		var e := minf(x - xr, xf - x)
		return o.W / 2.0 * (0.9 + 0.1 * sqrt(maxf(0.0, e) / 0.32) if e < 0.32 else 1.0)
	var yt := func(x: float) -> float: return _interp(o.top, x)
	var st := []
	for x in sorted:
		var w: float = w_at.call(x)
		st.append({"x": x, "yb": yb.call(x), "yt": yt.call(x), "w": w, "wt": w * o.get("tuck", 0.9)})
	kit.loft(slot, st, BODY)
	return {"yb": yb, "yt": yt, "w_at": w_at}


## Glass greenhouse with a painted roof skin, A pillars and optional B / C pillars.
static func _cabin(kit, g: Dictionary) -> void:
	var xa: float = g.xa; var xb: float = g.xb; var xc: float = g.xc; var xd: float = g.xd
	var belt: float = g.belt; var roof: float = g.roof; var wB: float = g.wB; var wR: float = g.wR
	var H := roof - belt
	var st := []
	for sp in [[xd, 0.0], [xc, H], [xb, H], [xa, 0.0]]:
		st.append({"x": sp[0], "yb": belt - 0.04, "yt": belt + sp[1], "w": wB, "wt": wB + (wR - wB) * (sp[1] / H)})
	if g.has("glassTo"):
		# vans: glass only for the cab, a painted panel-van body behind it
		var mid := {"x": g.glassTo, "yb": belt - 0.04, "yt": roof, "w": wB, "wt": wR}
		kit.loft("glass", [mid, st[2], st[3]], CABIN)
		kit.loft("paint", [st[0], st[1], mid], CABIN)
	else:
		kit.loft("glass", st, CABIN)
	# roof skin, slightly proud of the glass
	var r0 := xc - 0.04
	var r1 := xb + 0.04
	var rs := []
	var rxs := [r0, r0 + 0.12, r1 - 0.12, r1]
	for i in 4:
		rs.append({"x": rxs[i], "yb": roof - 0.045, "yt": roof + (0.015 if (i == 0 or i == 3) else 0.035), "w": wR + 0.02, "wt": wR - 0.08})
	kit.loft("trim" if g.get("blackRoof", false) else "paint", rs, BODY)
	var z_at := func(y: float) -> float: return wB + (wR - wB) * clampf((y - belt) / H, 0.0, 1.0)
	var ap: float = g.get("aPillar", 0.075)
	for s in [1.0, -1.0]:
		kit.strut("paint", Vector3(xa - ap * 0.5, belt + ap * 0.3, s * (wB + 0.004)), Vector3(xb + ap * 0.3, roof - ap * 0.6, s * (wR + 0.006)), ap, 0.045)
		if g.has("cPillar"):
			var cp: float = g.cPillar
			_side_panel(kit, "paint", [Vector2(xd, belt), Vector2(xd + cp + 0.12, belt), Vector2(xc + cp, roof - 0.01), Vector2(xc, roof - 0.01)], z_at, s)
		if g.has("bPillar"):
			var bp: float = g.bPillar
			_side_panel(kit, "trim", [Vector2(bp - 0.05, belt), Vector2(bp + 0.05, belt), Vector2(bp + 0.05 - H * 0.08, roof - 0.01), Vector2(bp - 0.05 - H * 0.08, roof - 0.01)], z_at, s, 0.01)
		kit.strut("trim", Vector3(xd + 0.05, belt + 0.012, s * (wB + 0.004)), Vector3(xa - 0.05, belt + 0.012, s * (wB + 0.004)), 0.025, 0.02)
		if not g.get("noMirrors", false):
			kit.box("paint", 0.16, 0.11, 0.17, xa - 0.12, belt + 0.1, s * (wB + 0.14))
			kit.strut("paint", Vector3(xa - 0.1, belt + 0.06, s * (wB - 0.02)), Vector3(xa - 0.1, belt + 0.07, s * (wB + 0.08)), 0.03, 0.06)
		if g.get("rails", false):
			kit.strut("metal", Vector3(xc + 0.05, roof + 0.07, s * (wR - 0.06)), Vector3(xb - 0.05, roof + 0.07, s * (wR - 0.06)), 0.035, 0.04)


## Lamps, grille, bumpers, door seams, handles and plates shared by all cars.
static func _details(kit, o: Dictionary, body: Dictionary) -> void:
	var xr: float = o.xr
	var xf: float = o.xf
	var W: float = o.W
	for s in [1.0, -1.0]:
		var hd: Dictionary = o.head
		var z: float = s * hd.z
		kit.box("metal", 0.05, hd.h + 0.04, hd.w + 0.04, xf - 0.025, hd.y, z)
		kit.box("head", 0.05, hd.h, hd.w, xf - 0.012, hd.y, z)
		kit.quad_x("glowHead", xf + 0.06, hd.y, z, hd.w * 2.6, hd.h * 4.0, 1)
		var tl: Dictionary = o.tail
		kit.box("tail", 0.05, tl.h, tl.w, xr + 0.012, tl.y, s * tl.z)
		kit.quad_x("glowTail", xr - 0.06, tl.y, s * tl.z, tl.w * 2.4, tl.h * 3.4, -1)
	var gr: Dictionary = o.grille
	kit.box("trim", 0.05, gr.h, gr.w, xf - 0.015, gr.y, 0.0)
	kit.box("trim", 0.05, 0.1, W * 0.55, xf - 0.02, o.bump + 0.1, 0.0)
	kit.box("metal", 0.03, 0.11, 0.5, xf + 0.005, o.bump + 0.22, 0.0)
	kit.box("metal", 0.03, 0.11, 0.5, xr - 0.005, o.get("plateR", o.tail.y - 0.2), 0.0)
	_rbox(kit, "trim", xf - 0.16, xf + 0.012, o.bump - 0.02, o.bump + 0.06, W / 2.0 * 0.88, 0.05)
	_rbox(kit, "trim", xr - 0.012, xr + 0.16, o.bump - 0.02, o.bump + 0.06, W / 2.0 * 0.88, 0.05)
	for x in o.get("seams", []):
		var yb: float = body.yb.call(x)
		var yt: float = body.yt.call(x)
		var w: float = body.w_at.call(x)
		var h := yt - yb
		for s in [1.0, -1.0]:
			kit.strut("trim", Vector3(x, yb + h * 0.22, s * (w + 0.002)), Vector3(x, yt - h * 0.32, s * (w + 0.002)), 0.012, 0.01)
	for x in o.get("handles", []):
		var yb: float = body.yb.call(x)
		var yt: float = body.yt.call(x)
		var w: float = body.w_at.call(x)
		for s in [1.0, -1.0]:
			kit.box("metal", 0.16, 0.035, 0.03, x, yt - (yt - yb) * 0.35, s * (w + 0.005))
	# underbody, so the arches show the tyre with darkness behind it
	kit.box("trim", xf - xr - 0.9, 0.12, W - o.tw * 2.0 - 0.12, (xf + xr) / 2.0, o.r * 0.9, 0.0)
	kit.ground_quad("pool", xf + 0.25, xf + 7.75, W * 0.85, 0.05)


static func _car(kit, o: Dictionary) -> void:
	var body := _lower_body(kit, o)
	_cabin(kit, o.gh)
	if o.has("bed"):
		var bd: Dictionary = o.bed
		var hw: float = o.W / 2.0 - 0.09
		kit.box("trim", bd.x1 - bd.x0, 0.02, hw * 2.0, (bd.x0 + bd.x1) / 2.0, bd.y + 0.002, 0.0)
		for s in [1.0, -1.0]:
			kit.strut("paint", Vector3(bd.x0, bd.y + 0.04, s * (o.W / 2.0 - 0.05)), Vector3(bd.x1, bd.y + 0.04, s * (o.W / 2.0 - 0.05)), 0.08, 0.08)
		kit.box("paint", 0.08, 0.08, o.W - 0.1, bd.x0 + 0.02, bd.y + 0.04, 0.0)
	if o.get("spoiler", false):
		kit.box("paint", 0.22, 0.04, o.W * 0.7, o.xr + 0.12, body.yt.call(o.xr + 0.12) + 0.03, 0.0)
	_details(kit, o, body)
	for wx in o.wheels:
		_wheel(kit, wx, o.r, o.tw, o.W / 2.0 - o.tw / 2.0 - 0.015, o.get("rimR", 0.62))


## Articulated lorry: cab-over tractor with a high box trailer you can drive under.
static func _truck(kit) -> void:
	var W := 2.5
	var r := 0.52
	var tw := 0.36
	var XF: float = TRUCK.XF
	var XR: float = TRUCK.XR
	var clear: float = TRUCK.clear
	var cx := XF - 2.2
	_lower_body(kit, {"xr": cx, "xf": XF, "W": 2.45, "r": r, "tw": tw, "sill": 0.95, "bump": 0.42, "wheels": [XF - 0.85], "top": [[cx, 1.75], [XF, 1.7]], "tuck": 0.94})
	_cabin(kit, {"xa": XF - 0.05, "xb": XF - 0.25, "xc": cx + 0.05, "xd": cx, "belt": 1.72, "roof": 2.95, "wB": 1.2, "wR": 1.12, "aPillar": 0.1, "cPillar": 0.9, "noMirrors": true})
	for s in [1.0, -1.0]:
		kit.box("trim", 0.12, 0.42, 0.14, XF - 0.15, 2.15, s * 1.48)
		kit.strut("trim", Vector3(XF - 0.12, 2.3, s * 1.2), Vector3(XF - 0.12, 2.3, s * 1.45), 0.04)
		kit.box("metal", 0.5, 0.06, 0.28, cx - 0.5, 0.7, s * 1.08)
		kit.cylinder("metal", 0.28, 0.28, 1.0, Vector3(cx - 1.0, 0.85, s * 0.95), "x", 12)
		kit.box("trim", XF - 2.0, 0.22, 0.18, (XF + 1.95) / 2.0, 0.78, s * 0.5)
		kit.box("trim", 2.1, 0.06, 0.5, 3.1, 1.12, s * 0.98)
		kit.box("trim", 0.04, 0.55, 0.5, 2.0, 0.6, s * 0.98)
		kit.box("trim", 0.1, clear - 0.5, 0.1, 1.98, clear / 2.0 + 0.25, s * 0.68)
		kit.box("trim", 0.2, 0.04, 0.2, 1.98, 0.5, s * 0.68)
		kit.strut("metal", Vector3(XR + 0.1, clear + 0.2, s * (W / 2.0 + 0.01)), Vector3(cx - 0.35, clear + 0.2, s * (W / 2.0 + 0.01)), 0.06, 0.02)
		kit.box("trim", 2.2, 0.25, 0.18, -5.45, clear - 0.12, s * 0.5)
		kit.box("trim", 0.1, clear - 0.6, 0.1, XR + 0.08, (clear + 0.6) / 2.0, s * 0.7)
		kit.box("trim", 0.04, 0.55, 0.5, -4.56, 0.6, s * 0.98)
	kit.box("paint", 0.35, 0.06, 2.3, XF - 0.08, 3.0, 0.0)
	kit.loft("paint", [{"x": cx + 0.1, "yb": 2.95, "yt": clear + 2.5, "w": 1.15, "wt": 1.0}, {"x": XF - 0.5, "yb": 2.95, "yt": 3.05, "w": 1.15, "wt": 1.0}], BODY)
	_rbox(kit, "trim", XF - 0.25, XF + 0.08, 0.35, 0.75, 1.22, 0.05)
	kit.box("trim", 0.05, 0.55, 1.4, XF + 0.01, 1.3, 0.0)
	kit.cylinder("metal", 0.07, 0.07, 1.9, Vector3(cx - 0.08, 3.4, 0.9), "y", 8)
	kit.box("metal", 1.0, 0.1, 1.4, 3.1, 1.0, 0.0)
	# trailer: bevelled box on a floor frame high above the road
	_rbox(kit, "paint2", XR, cx - 0.25, clear + 0.12, clear + 2.55, W / 2.0, 0.08)
	kit.box("trim", cx - 0.25 - XR - 0.1, 0.12, W - 0.02, (XR + cx - 0.25) / 2.0, clear + 0.06, 0.0)
	kit.box("trim", 0.12, 0.18, 2.3, XR - 0.05, 0.62, 0.0)
	var dy := clear + 1.33
	kit.box("trim", 0.03, 2.35, 0.03, XR - 0.015, dy, 0.0)
	for s in [1.0, -1.0]:
		kit.box("trim", 0.03, 2.35, 0.03, XR - 0.015, dy, s * 1.18)
		kit.box("metal", 0.05, 2.25, 0.05, XR - 0.03, dy, s * 0.3)
		kit.box("metal", 0.05, 2.25, 0.05, XR - 0.03, dy, s * 0.85)
		kit.box("metal", 0.05, 0.24, 0.5, XF, 0.95, s * 0.88)
		kit.box("head", 0.05, 0.18, 0.42, XF + 0.015, 0.95, s * 0.88)
		kit.quad_x("glowHead", XF + 0.09, 0.95, s * 0.88, 1.0, 0.7, 1)
		kit.box("tail", 0.05, 0.18, 0.34, XR - 0.11, 0.75, s * 0.9)
		kit.quad_x("glowTail", XR - 0.18, 0.75, s * 0.9, 0.85, 0.6, -1)
		kit.box("tail", 0.05, 0.08, 0.2, XR - 0.015, clear + 2.4, s * 1.05)
		kit.quad_x("glowTail", XR - 0.06, clear + 2.4, s * 1.05, 0.5, 0.3, -1)
		kit.box("head", 0.1, 0.05, 0.1, XF - 0.15, 3.04, s * 0.7)
		for x in [-3.0, -0.5, 1.0]:
			kit.box("tail", 0.12, 0.05, 0.03, x, clear + 0.1, s * (W / 2.0 + 0.012))
	kit.ground_quad("pool", XF + 0.3, XF + 11.3, 2.5, 0.05)
	for x in [XF - 0.85, 3.6, 2.6, -5.0, -5.95]:
		_wheel(kit, x, r, tw, 0.98, 0.6)


# ---------------------------------------------------------------------------
# Vehicle catalogue
# ---------------------------------------------------------------------------

static func _sedan() -> Dictionary:
	return {"xr": -2.3, "xf": 2.3, "W": 1.82, "r": 0.33, "tw": 0.22, "sill": 0.3, "bump": 0.24, "wheels": [1.4, -1.38], "rimR": 0.64,
		"top": [[-2.3, 0.82], [-2.18, 0.92], [-1.95, 0.97], [-1.3, 0.99], [0.9, 0.95], [1.85, 0.86], [2.18, 0.78], [2.3, 0.68]],
		"gh": {"xa": 0.9, "xb": 0.06, "xc": -0.82, "xd": -1.4, "belt": 0.97, "roof": 1.44, "wB": 0.85, "wR": 0.66, "cPillar": 0.2, "bPillar": -0.33},
		"head": {"y": 0.66, "z": 0.62, "w": 0.34, "h": 0.1}, "tail": {"y": 0.83, "z": 0.58, "w": 0.46, "h": 0.12}, "grille": {"y": 0.52, "h": 0.13, "w": 0.62},
		"seams": [0.86, -0.32, -1.3], "handles": [0.3, -0.62]}


static func _hatch() -> Dictionary:
	return {"xr": -2.05, "xf": 2.05, "W": 1.78, "r": 0.32, "tw": 0.21, "sill": 0.3, "bump": 0.25, "wheels": [1.3, -1.3], "rimR": 0.6,
		"top": [[-2.05, 0.92], [-1.95, 0.98], [-1.7, 1.0], [0.75, 0.94], [1.6, 0.86], [1.95, 0.77], [2.05, 0.66]],
		"gh": {"xa": 0.75, "xb": -0.05, "xc": -1.55, "xd": -1.95, "belt": 0.99, "roof": 1.48, "wB": 0.83, "wR": 0.68, "cPillar": 0.32, "bPillar": -0.45},
		"head": {"y": 0.68, "z": 0.6, "w": 0.32, "h": 0.11}, "tail": {"y": 1.02, "z": 0.68, "w": 0.18, "h": 0.24}, "grille": {"y": 0.52, "h": 0.12, "w": 0.55},
		"seams": [0.72, -0.48], "handles": [0.15, -0.95], "spoiler": true, "plateR": 0.62}


static func _suv() -> Dictionary:
	return {"xr": -2.375, "xf": 2.375, "W": 1.95, "r": 0.38, "tw": 0.26, "sill": 0.44, "bump": 0.36, "wheels": [1.45, -1.45], "rimR": 0.62, "tuck": 0.93,
		"top": [[-2.375, 1.06], [-2.25, 1.14], [-1.9, 1.16], [0.95, 1.13], [1.95, 1.07], [2.27, 1.0], [2.375, 0.9]],
		"gh": {"xa": 0.95, "xb": 0.22, "xc": -1.98, "xd": -2.28, "belt": 1.15, "roof": 1.78, "wB": 0.92, "wR": 0.78, "cPillar": 0.34, "bPillar": -0.38, "rails": true},
		"head": {"y": 0.88, "z": 0.66, "w": 0.36, "h": 0.12}, "tail": {"y": 1.05, "z": 0.74, "w": 0.2, "h": 0.26}, "grille": {"y": 0.74, "h": 0.2, "w": 0.8},
		"seams": [0.9, -0.38, -1.15], "handles": [0.3, -0.75], "plateR": 0.7}


static func _van() -> Dictionary:
	return {"xr": -2.55, "xf": 2.55, "W": 2.0, "r": 0.36, "tw": 0.24, "sill": 0.38, "bump": 0.3, "wheels": [1.75, -1.65], "rimR": 0.55, "tuck": 0.95,
		"top": [[-2.55, 1.14], [-2.45, 1.16], [1.3, 1.14], [1.9, 1.1], [2.35, 1.02], [2.55, 0.88]],
		"gh": {"xa": 1.35, "xb": 0.6, "xc": -2.5, "xd": -2.52, "belt": 1.15, "roof": 2.12, "wB": 0.98, "wR": 0.92, "glassTo": 0.0, "bPillar": 0.05},
		"head": {"y": 0.92, "z": 0.7, "w": 0.34, "h": 0.16}, "tail": {"y": 0.82, "z": 0.86, "w": 0.16, "h": 0.4}, "grille": {"y": 0.72, "h": 0.22, "w": 0.9},
		"seams": [1.3, 0.05, -1.4], "handles": [0.65, -0.3], "plateR": 0.55}


static func _pickup() -> Dictionary:
	return {"xr": -2.65, "xf": 2.65, "W": 1.95, "r": 0.39, "tw": 0.27, "sill": 0.48, "bump": 0.38, "wheels": [1.7, -1.75], "rimR": 0.6, "tuck": 0.94,
		"top": [[-2.65, 1.12], [-2.55, 1.16], [1.0, 1.16], [2.1, 1.1], [2.5, 1.04], [2.65, 0.92]],
		"gh": {"xa": 1.0, "xb": 0.32, "xc": -0.62, "xd": -0.7, "belt": 1.17, "roof": 1.86, "wB": 0.92, "wR": 0.8, "cPillar": 0.1, "bPillar": 0.0},
		"bed": {"x0": -2.6, "x1": -0.78, "y": 1.16},
		"head": {"y": 0.92, "z": 0.66, "w": 0.36, "h": 0.14}, "tail": {"y": 0.95, "z": 0.86, "w": 0.14, "h": 0.3}, "grille": {"y": 0.78, "h": 0.26, "w": 0.95},
		"seams": [0.95, -0.02, -0.72], "handles": [0.4, -0.45], "plateR": 0.62}
