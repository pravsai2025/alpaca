extends RefCounted
## Procedural mesh helper used by the cars, traffic and the highway.
##
## Triangles are given counter-clockwise when seen from outside (the three.js convention the web
## version was written in) and flipped to Godot's clockwise front faces when the mesh is built.
## Parts are collected into named "slots" (paint, glass, trim...) and each slot becomes one surface.

var slots := {}          # slot name -> {"v": [Vector3], "n": [Vector3], "uv": [Vector2]} (plain Arrays: they are shared by reference)


func _slot(k: String) -> Dictionary:
	if not slots.has(k):
		slots[k] = {"v": [], "n": [], "uv": []}
	return slots[k]


## One triangle, counter-clockwise from outside. Normals per corner are optional (flat if omitted).
func tri(k: String, a: Vector3, b: Vector3, c: Vector3, na = null, nb = null, nc = null, uva := Vector2.ZERO, uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	var fn := (b - a).cross(c - a)
	if fn.length_squared() < 1e-14:
		return
	fn = fn.normalized()
	var s := _slot(k)
	# Godot's front faces are clockwise: emit a, c, b
	s.v.append(a); s.v.append(c); s.v.append(b)
	s.n.append(na if na != null else fn); s.n.append(nc if nc != null else fn); s.n.append(nb if nb != null else fn)
	s.uv.append(uva); s.uv.append(uvc); s.uv.append(uvb)


func quad(k: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	tri(k, a, b, c)
	tri(k, a, c, d)


## Loft rings along x. stations: Array of Dictionaries with at least "x"; ring_fn(st) returns an Array of
## Vector2(z, y) going counter-clockwise when seen from the front (+z bottom, up the +z side, over the top,
## down the -z side). Smooth normals along the length; flat caps on both ends.
func loft(k: String, stations: Array, ring_fn: Callable, caps := true) -> void:
	var rings := []
	for st in stations:
		var ring := []
		for p in ring_fn.call(st):
			ring.append(Vector3(st.x, p.y, p.x))
		rings.append(ring)
	var nr := rings.size()
	var n: int = rings[0].size()
	# accumulate face normals at each grid vertex for smooth shading
	var acc := []
	for i in nr:
		var row := []
		row.resize(n)
		row.fill(Vector3.ZERO)
		acc.append(row)
	for i in nr - 1:
		for j in n:
			var j1 := (j + 1) % n
			var a: Vector3 = rings[i][j]
			var a1: Vector3 = rings[i][j1]
			var b: Vector3 = rings[i + 1][j]
			var b1: Vector3 = rings[i + 1][j1]
			var f1 := (b - a).cross(a1 - a)
			var f2 := (b - a1).cross(b1 - a1)
			acc[i][j] += f1; acc[i + 1][j] += f1 + f2; acc[i][j1] += f1 + f2; acc[i + 1][j1] += f2
	for i in nr - 1:
		for j in n:
			var j1 := (j + 1) % n
			var a: Vector3 = rings[i][j]
			var a1: Vector3 = rings[i][j1]
			var b: Vector3 = rings[i + 1][j]
			var b1: Vector3 = rings[i + 1][j1]
			var na: Vector3 = _nz(acc[i][j]); var na1: Vector3 = _nz(acc[i][j1])
			var nb: Vector3 = _nz(acc[i + 1][j]); var nb1: Vector3 = _nz(acc[i + 1][j1])
			tri(k, a, b, a1, na, nb, na1)
			tri(k, a1, b, b1, na1, nb, nb1)
	if caps:
		for end in [0, nr - 1]:
			var ring: Array = rings[end]
			var c := Vector3.ZERO
			for p in ring:
				c += p
			c /= n
			for j in n:
				var p: Vector3 = ring[j]
				var q: Vector3 = ring[(j + 1) % n]
				if end == 0:
					tri(k, c, p, q)
				else:
					tri(k, c, q, p)


static func _nz(v: Vector3) -> Vector3:
	return v.normalized() if v.length_squared() > 1e-16 else Vector3.UP


## Axis-aligned box centred at (x, y, z) with size (w along x, h along y, d along z).
func box(k: String, w: float, h: float, d: float, x: float, y: float, z: float) -> void:
	box_xf(k, Vector3(w, h, d), Transform3D(Basis(), Vector3(x, y, z)))


## Box of the given size under any transform.
func box_xf(k: String, size: Vector3, xf: Transform3D) -> void:
	var e := size / 2.0
	var c := []
	for i in 8:
		c.append(xf * Vector3(e.x if i & 1 else -e.x, e.y if i & 2 else -e.y, e.z if i & 4 else -e.z))
	# faces counter-clockwise from outside
	quad(k, c[1], c[3], c[7], c[5])   # +x
	quad(k, c[0], c[4], c[6], c[2])   # -x
	quad(k, c[2], c[6], c[7], c[3])   # +y
	quad(k, c[0], c[1], c[5], c[4])   # -y
	quad(k, c[4], c[5], c[7], c[6])   # +z
	quad(k, c[0], c[2], c[3], c[1])   # -z


## A bar of section t (in the plane) x d (sideways) running from a to b: pillars, rails, trim lines.
func strut(k: String, a: Vector3, b: Vector3, t: float, d := -1.0) -> void:
	if d < 0.0:
		d = t
	var dir := (b - a)
	var length := dir.length()
	if length < 1e-6:
		return
	dir /= length
	var up := Vector3.RIGHT if absf(dir.y) > 0.95 else Vector3.UP
	var side := dir.cross(up).normalized()      # horizontal, perpendicular to the bar
	var nrm := side.cross(dir).normalized()
	box_xf(k, Vector3(length, t, d), Transform3D(Basis(dir, nrm, side), (a + b) / 2.0))


## Cylinder with its axis along `axis` ("x", "y" or "z"), centred at c.
func cylinder(k: String, r_top: float, r_bot: float, length: float, c: Vector3, axis := "y", seg := 12) -> void:
	var basis := Basis()
	if axis == "x":
		basis = Basis(Vector3.BACK, -PI / 2)     # local y -> world x
	elif axis == "z":
		basis = Basis(Vector3.RIGHT, PI / 2)     # local y -> world z
	var xf := Transform3D(basis, c)
	var top := []
	var bot := []
	for i in seg:
		var ang := TAU * i / seg
		top.append(xf * Vector3(cos(ang) * r_top, length / 2.0, sin(ang) * r_top))
		bot.append(xf * Vector3(cos(ang) * r_bot, -length / 2.0, sin(ang) * r_bot))
	var ct := xf * Vector3(0, length / 2.0, 0)
	var cb := xf * Vector3(0, -length / 2.0, 0)
	for i in seg:
		var i1 := (i + 1) % seg
		var mid: Vector3 = (top[i] + top[i1] + bot[i] + bot[i1]) / 4.0
		# side quad: order chosen so the face points away from the axis
		var a: Vector3 = bot[i]; var b: Vector3 = bot[i1]; var cc: Vector3 = top[i1]; var d: Vector3 = top[i]
		var axis_pt := c + xf.basis.y.normalized() * (mid - c).dot(xf.basis.y.normalized())
		var fn := (b - a).cross(cc - a)
		if fn.dot(mid - axis_pt) < 0.0:
			quad(k, a, d, cc, b)
		else:
			quad(k, a, b, cc, d)
		# caps
		var ft: Vector3 = (top[i1] - ct).cross(top[i] - ct)
		if ft.dot(xf.basis.y) > 0.0:
			tri(k, ct, top[i1], top[i])
		else:
			tri(k, ct, top[i], top[i1])
		var fb: Vector3 = (bot[i] - cb).cross(bot[i1] - cb)
		if fb.dot(-xf.basis.y) > 0.0:
			tri(k, cb, bot[i], bot[i1])
		else:
			tri(k, cb, bot[i1], bot[i])


## A flat quad facing +x (dir 1) or -x (dir -1) with UVs 0..1, for glow sprites.
func quad_x(k: String, x: float, y: float, z: float, w: float, h: float, dir: int) -> void:
	var a := Vector3(x, y - h / 2, z - w / 2 * dir)
	var b := Vector3(x, y - h / 2, z + w / 2 * dir)
	var c := Vector3(x, y + h / 2, z + w / 2 * dir)
	var d := Vector3(x, y + h / 2, z - w / 2 * dir)
	var n := Vector3(dir, 0, 0)
	tri(k, a, b, c, n, n, n, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
	tri(k, a, c, d, n, n, n, Vector2(0, 1), Vector2(1, 0), Vector2(0, 0))


## A flat quad on the ground (facing up), x0..x1 along the car, z from -hw to hw, UVs u along x.
func ground_quad(k: String, x0: float, x1: float, hw: float, y: float) -> void:
	var n := Vector3.UP
	var a := Vector3(x0, y, hw); var b := Vector3(x1, y, hw); var c := Vector3(x1, y, -hw); var d := Vector3(x0, y, -hw)
	tri(k, a, b, c, n, n, n, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	tri(k, a, c, d, n, n, n, Vector2(0, 0), Vector2(1, 1), Vector2(0, 1))


## Build an ArrayMesh with one surface per slot in `order` (slots with no triangles are skipped).
## Returns {"mesh": ArrayMesh, "slots": [slot names in surface order]}.
func build(order: Array) -> Dictionary:
	var mesh := ArrayMesh.new()
	var used := []
	for k in order:
		if not slots.has(k) or slots[k].v.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(slots[k].v)
		arr[Mesh.ARRAY_NORMAL] = PackedVector3Array(slots[k].n)
		arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array(slots[k].uv)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		used.append(k)
	return {"mesh": mesh, "slots": used}


## One ArrayMesh per slot (for MultiMesh, which takes a single mesh per instance set).
func build_each() -> Dictionary:
	var out := {}
	for k in slots:
		if slots[k].v.is_empty():
			continue
		var res := build([k])
		out[k] = res.mesh
	return out
