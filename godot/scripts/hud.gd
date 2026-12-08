extends CanvasLayer
## Driving HUD: speedometer, gear and rev bar, score with multiplier and combo timer, assists,
## camera / mode / gearbox labels and a feed of scoring events. Built in code, no scene needed.

var speed_l: Label
var gear_l: Label
var rpm_bar: ProgressBar
var score_l: Label
var mult_l: Label
var combo_bar: ProgressBar
var best_l: Label
var info_l: Label
var assist_l: Label
var feed: VBoxContainer
var msg_l: Label
var _msg_t := 0.0
var _red := false


func _ready() -> void:
	layer = 1
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# bottom right: speed, gear, revs
	var dash := VBoxContainer.new()
	dash.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	dash.position = Vector2(-300, -170)
	dash.size = Vector2(280, 150)
	dash.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(dash)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	dash.add_child(row)
	speed_l = _label(64, HORIZONTAL_ALIGNMENT_RIGHT)
	row.add_child(speed_l)
	var unit := _label(18)
	unit.text = "km/h"
	row.add_child(unit)
	gear_l = _label(48, HORIZONTAL_ALIGNMENT_CENTER)
	gear_l.custom_minimum_size = Vector2(56, 0)
	row.add_child(gear_l)
	rpm_bar = ProgressBar.new()
	rpm_bar.show_percentage = false
	rpm_bar.custom_minimum_size = Vector2(280, 12)
	dash.add_child(rpm_bar)
	assist_l = _label(15, HORIZONTAL_ALIGNMENT_RIGHT)
	dash.add_child(assist_l)

	# top centre: score
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-200, 16)
	top.size = Vector2(400, 120)
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	root.add_child(top)
	score_l = _label(40, HORIZONTAL_ALIGNMENT_CENTER)
	top.add_child(score_l)
	mult_l = _label(22, HORIZONTAL_ALIGNMENT_CENTER)
	mult_l.modulate = Color(1.0, 0.8, 0.3)
	top.add_child(mult_l)
	combo_bar = ProgressBar.new()
	combo_bar.show_percentage = false
	combo_bar.max_value = 6.0
	combo_bar.custom_minimum_size = Vector2(400, 6)
	top.add_child(combo_bar)
	best_l = _label(15, HORIZONTAL_ALIGNMENT_CENTER)
	best_l.modulate = Color(1, 1, 1, 0.7)
	top.add_child(best_l)

	# top left: car, camera, mode, gearbox and keys
	info_l = _label(15)
	info_l.position = Vector2(16, 12)
	root.add_child(info_l)

	# left: event feed
	feed = VBoxContainer.new()
	feed.position = Vector2(16, 170)
	feed.size = Vector2(460, 300)
	root.add_child(feed)

	# centre: short messages (gearbox refusals, respawn...)
	msg_l = _label(22, HORIZONTAL_ALIGNMENT_CENTER)
	msg_l.set_anchors_preset(Control.PRESET_CENTER)
	msg_l.position = Vector2(-300, 60)
	msg_l.size = Vector2(600, 40)
	root.add_child(msg_l)


func _label(sz: int, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", maxi(4, sz / 6))
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func show_message(t: String, secs := 2.2) -> void:
	msg_l.text = t
	_msg_t = secs


func add_event(label: String, pts: int, kind: String) -> void:
	var l := _label(20 if kind == "good" else 17)
	l.text = label + ("   +%d" % pts if pts > 0 else "")
	l.modulate = {"good": Color(0.55, 1.0, 0.6), "minor": Color(0.85, 0.9, 1.0), "bad": Color(1.0, 0.45, 0.4)}.get(kind, Color.WHITE)
	feed.add_child(l)
	feed.move_child(l, 0)
	while feed.get_child_count() > 6:
		var last := feed.get_child(feed.get_child_count() - 1)
		feed.remove_child(last)
		last.queue_free()
	var tw := create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


## s = {kmh, gear, rpm, redline, score, mult, combo_t, best, info, abs, tcs, esp}
func update_hud(dt: float, s: Dictionary) -> void:
	speed_l.text = "%d" % int(round(s.kmh))
	gear_l.text = "R" if s.gear == -1 else ("N" if s.gear == 0 else str(s.gear))
	rpm_bar.max_value = s.redline
	rpm_bar.value = s.rpm
	var red: bool = s.rpm > s.redline * 0.92
	if red != _red:
		_red = red
		rpm_bar.modulate = Color(1.0, 0.35, 0.3) if red else Color.WHITE
	score_l.text = _fmt(int(s.score))
	mult_l.text = "×%.1f" % s.mult if s.mult > 1.0 else ""
	combo_bar.value = maxf(0.0, s.combo_t)
	combo_bar.visible = s.combo_t > 0.0
	best_l.text = "Personal best  %s" % _fmt(s.best)
	info_l.text = s.info
	var a := []
	if s.abs > 0.0: a.append("ABS")
	if s.tcs > 0.0: a.append("TCS")
	if s.esp > 0.0: a.append("ESP")
	assist_l.text = "  ".join(PackedStringArray(a))
	if _msg_t > 0.0:
		_msg_t -= dt
		if _msg_t <= 0.0:
			msg_l.text = ""


static func _fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
