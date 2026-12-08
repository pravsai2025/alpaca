extends RefCounted
## Points, combo multiplier, personal bests and the leaderboard (port of car-customizer/js/score.js).
##
##  * Close overtake   60–300 pts by how tight the pass was, scaled by speed.
##  * Weave            +150 when consecutive close overtakes alternate sides within 3 s.
##  * Clean overtake   +25 for passing with room to spare.
##  * High speed       points every second above the map's speed threshold.
##  * Drift            angle × speed while sliding; banked when the drift ends cleanly.
##  * Every scoring manoeuvre raises the multiplier (max ×8) for 6 s.
##  * Hitting a wall drops the multiplier; hitting traffic ends the run and banks it.

const STORE := "user://scores.json"
const MAX_MULT := 8.0
const COMBO_TIME := 6.0
const TARGETS := {"highway": [["Gold target", 150000], ["Silver target", 60000], ["Bronze target", 20000]]}

signal event(label: String, pts: int, kind: String)
signal banked(res: Dictionary)

var world := "highway"
var car := ""
var speed_min := 140.0
var score := 0.0
var mult := 1.0
var combo := 0
var combo_t := 0.0
var drift := 0.0
var drift_gap := 0.0
var last_side := 0.0
var last_pass_t := -9.0
var t := 0.0
var best := 0
var stats := {}


# ---- records (stored in user://, the Godot equivalent of localStorage)
static func _load() -> Dictionary:
	if not FileAccess.file_exists(STORE):
		return {}
	var f := FileAccess.open(STORE, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f else null
	return d if typeof(d) == TYPE_DICTIONARY else {}


static func _save(d: Dictionary) -> void:
	var f := FileAccess.open(STORE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


static func player_name() -> String:
	return _load().get("name", "Player 1")


static func set_player_name(n: String) -> String:
	var d := _load()
	n = n.strip_edges().substr(0, 18)
	d["name"] = n if n != "" else "Player 1"
	_save(d)
	return d["name"]


## Top entries for a map, merged with the reference targets.
static func board(w: String) -> Array:
	var rows := []
	for r in _load().get("boards", {}).get(w, []):
		rows.append(r.duplicate())
	for tg in TARGETS.get(w, []):
		rows.append({"name": tg[0], "score": tg[1], "car": "—", "target": true})
	rows.sort_custom(func(a, b): return a.score > b.score)
	return rows.slice(0, 12)


static func best_for(w: String) -> int:
	var nm := player_name()
	var b := 0
	for r in _load().get("boards", {}).get(w, []):
		if r.name == nm:
			b = maxi(b, int(r.score))
	return b


static func submit(w: String, pts: int, car_name: String) -> Dictionary:
	if pts <= 0:
		return {"rank": 0, "pb": false}
	var d := _load()
	var nm: String = d.get("name", "Player 1")
	if not d.has("boards"):
		d["boards"] = {}
	var list: Array = d.boards.get(w, [])
	var prev := 0
	for r in list:
		if r.name == nm:
			prev = maxi(prev, int(r.score))
	var row := {"name": nm, "score": pts, "car": car_name, "ts": Time.get_unix_time_from_system()}
	list.append(row)
	list.sort_custom(func(a, b): return a.score > b.score)
	if list.size() > 10:
		list.resize(10)
	d.boards[w] = list
	_save(d)
	return {"rank": list.find(row) + 1, "pb": pts > prev}


# ---- the run
func reset(p_world: String, p_car: String) -> void:
	world = p_world
	car = p_car
	speed_min = 140.0 if world == "highway" else 170.0
	score = 0.0; mult = 1.0; combo = 0; combo_t = 0.0; drift = 0.0; drift_gap = 0.0
	last_side = 0.0; last_pass_t = -9.0; t = 0.0
	best = best_for(world)
	stats = {"close": 0, "weave": 0, "drift": 0, "top": 0.0}


func _emit(label: String, pts: float, kind := "good") -> void:
	event.emit(label, int(round(pts)), kind)


func _bump(step: float) -> void:
	mult = minf(MAX_MULT, snappedf(mult + step, 0.01))
	combo += 1
	combo_t = COMBO_TIME


func _add(pts: float) -> float:
	var p := pts * mult
	score += p
	return p


## Player passed a traffic car. gap = lateral clearance in metres, side = ±1.
func pass_car(gap: float, side: float, kmh: float) -> void:
	var sp := clampf(kmh / 130.0, 0.5, 2.2)
	if gap < 1.6:
		var close := 1.0 - maxf(0.0, gap) / 1.6
		var p := _add((60.0 + 240.0 * close) * sp)
		stats.close += 1
		_emit("Razor-close overtake" if close > 0.7 else "Close overtake", p)
		if t - last_pass_t < 3.0 and side != last_side and last_side != 0.0:
			stats.weave += 1
			_emit("Weave", _add(150.0 * sp))
			_bump(0.3)
		_bump(0.2 + 0.2 * close)
		last_side = side
		last_pass_t = t
	elif gap < 4.5:
		_emit("Overtake", _add(25.0 * sp), "minor")
		combo_t = maxf(combo_t, 3.0)


## Per-frame scoring. slip_deg = body slip angle, clean = false while off-road.
func tick(dt: float, kmh: float, slip_deg: float, clean := true) -> void:
	t += dt
	stats.top = maxf(stats.top, kmh)
	if clean and kmh > speed_min:
		score += (kmh - speed_min + 20.0) * 0.6 * mult * dt
	if clean and slip_deg > 10.0 and kmh > 40.0:
		drift += dt * slip_deg * kmh * 0.045
		drift_gap = 0.0
	elif drift > 0.0:
		drift_gap += dt
		if drift_gap > 0.7:
			if drift >= 40.0:
				stats.drift += 1
				_emit("Drift", _add(drift))
				_bump(0.15 + minf(0.5, drift / 1500.0))
			drift = 0.0
	if combo_t > 0.0:
		combo_t -= dt
		if combo_t <= 0.0:
			if mult > 1.0:
				_emit("Combo ended", 0, "minor")
			mult = 1.0
			combo = 0


func wall() -> void:
	if mult > 1.0 or drift > 0.0:
		_emit("Wall hit — multiplier lost", 0, "bad")
	mult = 1.0; combo = 0; combo_t = 0.0; drift = 0.0


## Ends the run and stores it. Returns the banked result, or {} if there was nothing to bank.
func bank(reason := "Run banked") -> Dictionary:
	var total := int(round(score + (drift * mult if drift >= 40.0 else 0.0)))
	var res := {}
	if total > 0:
		res = {"total": total, "reason": reason, "stats": stats}
		res.merge(submit(world, total, car))
	reset(world, car)
	if not res.is_empty():
		banked.emit(res)
		_emit("%s: %d pts%s" % [reason, res.total, " — new personal best" if res.pb else ""], 0, "good" if res.pb else "bad")
	return res


func crash() -> Dictionary:
	return bank("Crashed")
