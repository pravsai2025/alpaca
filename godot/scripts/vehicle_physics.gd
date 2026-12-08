extends RefCounted
## Car physics — a line-by-line port of Drive._step() from the web version (car-customizer/js/drive.js).
##
## A bicycle model with a Pacejka-style tyre curve, load transfer, a six-speed gearbox with
## automatic / semi-automatic / manual shifting, turbo lag, ABS, traction control, stability
## control and a drift state. Units: metres, seconds, kilograms, radians.
##
## Coordinates match the web version: y is up, the car moves along (cos psi, 0, -sin psi).
## vx / vy are the car's forward / sideways speed, r its yaw rate.

const G := 9.81
const REVERSE := 3.3
const TYRE_C := 1.4

## Driving modes, exactly as in the web version. See DRIVE_MODES in drive.js for what each value does.
const MODES := [
	{"id": "comfort", "name": "Comfort", "steer": 0.72, "thr": 3.0, "grip": 0.97, "tcK": 1.0, "tcLim": 0.85, "esc": 0.2, "rollF": 0.02, "roll": 1.35, "brake": 0.92, "shift": 1.35, "rear": 1.02, "drift": 0.0},
	{"id": "sport", "name": "Sport", "steer": 1.1, "thr": 9.0, "grip": 1.0, "tcK": 0.92, "tcLim": 0.95, "esc": 0.3, "rollF": 0.0, "roll": 1.0, "brake": 1.0, "shift": 0.9, "rear": 1.0, "drift": 0.15},
	{"id": "track", "name": "Track", "steer": 1.22, "thr": 14.0, "grip": 1.05, "tcK": 0.9, "tcLim": 0.97, "esc": 0.36, "rollF": -0.03, "roll": 0.65, "brake": 1.08, "shift": 0.7, "rear": 1.01, "drift": 0.1},
	{"id": "drift", "name": "Drift", "steer": 1.35, "thr": 16.0, "grip": 1.0, "tcK": 0.75, "tcLim": 1.0, "esc": 1.0, "rollF": -0.04, "roll": 1.1, "brake": 1.0, "shift": 0.7, "rear": 0.9, "drift": 1.0},
	{"id": "race", "name": "Race", "steer": 1.38, "thr": 22.0, "grip": 1.06, "tcK": 0.8, "tcLim": 1.0, "esc": 0.5, "rollF": -0.03, "roll": 0.55, "brake": 1.14, "shift": 0.5, "rear": 1.0, "drift": 0.3},
]
const ASSIST_DEFAULTS := {
	"comfort": {"abs": true, "tcs": true, "esp": true}, "sport": {"abs": true, "tcs": true, "esp": true},
	"track": {"abs": true, "tcs": true, "esp": true}, "drift": {"abs": true, "tcs": false, "esp": false},
	"race": {"abs": true, "tcs": true, "esp": false},
}
const TRANSMISSIONS := ["auto", "semi", "manual"]
const TRANSMISSION_NAMES := {"auto": "Automatic", "semi": "Semi-automatic", "manual": "Manual"}

var P: Dictionary                 # per-car constants, exported by tools/export_catalog.mjs
var mode: Dictionary = MODES[1]
var trans := "auto"
var assist_override := {}
var time := 0.0

# --- state
var x := 0.0
var z := 0.0
var psi := 0.0
var vx := 0.0
var vy := 0.0
var r := 0.0
var st := 0.0                       # steering input after the steering-speed filter (-1..1)
var steer := 0.0                    # front wheel angle (rad)
var gear := 1
var shift_t := 0.0
var rpm := 800.0
var rpm_free := 800.0
var ax := 0.0
var ay := 0.0
var boost := 0.0
var thr := 0.0
var thr_in := 0.0
var cut_t := 0.0
var cut := false
var slip := 0.0
var drift_t := 0.0
var po_t := 0.0
var beta := 0.0
var abs_on := 0.0
var tcs_on := 0.0
var esp_on := 0.0
var lock_f := false
var lock_r := false
var back_was := false
var back_fwd := false
var spin_f := 0.0
var spin_r := 0.0


func _init(phys: Dictionary) -> void:
	P = phys
	rpm = P.idle
	rpm_free = P.idle


static func _tyre(v: float) -> float:
	return sin(TYRE_C * atan(v))


func set_mode(id: String) -> void:
	for m in MODES:
		if m.id == id:
			mode = m


func assists() -> Dictionary:
	var d: Dictionary = ASSIST_DEFAULTS.get(mode.id, ASSIST_DEFAULTS.sport).duplicate()
	d.merge(assist_override, true)
	return d


func toggle_assist(k: String) -> bool:
	var now: bool = assists()[k]
	assist_override[k] = not now
	return not now


func place(px: float, pz: float, ppsi: float) -> void:
	x = px; z = pz; psi = ppsi
	vx = 0.0; vy = 0.0; r = 0.0; gear = 1; st = 0.0; drift_t = 0.0; boost = 0.0


func speed() -> float:
	return Vector2(vx, vy).length()


## Gear change request (semi-automatic and manual). Returns "" when it worked, otherwise a message.
func shift(dir: int, clutch: bool) -> String:
	if trans == "auto":
		return "Automatic gearbox — press T to change transmission"
	var to := clampi(gear + dir, -1, 6)
	if to == gear:
		return "-"
	if trans == "manual" and not clutch:
		return "Hold the clutch (Left Shift) to change gear"
	if to == -1 and vx > 2.0:
		return "Stop before selecting reverse"
	if to >= 1 and vx < -2.0:
		return "Stop before selecting a forward gear"
	if to >= 1 and dir < 0 and absf(vx) * P.gears[to - 1] * P.final * 60.0 / (TAU * P.R) > P.redline * 1.06:
		return "Too fast for that gear"
	gear = to
	shift_t = 0.11 * mode.shift if trans == "semi" else 0.03
	return ""


## Run the physics for one frame in small fixed-size steps. inp = {fwd, back, steer, hand, clutch}.
## surf = {grip, drag, off, slope, tx, tz} from the world.
func update(dt: float, inp: Dictionary, surf: Dictionary) -> void:
	time += dt
	var n := clampi(int(ceil(dt / 0.006)), 4, 48)
	for i in n:
		_step(dt / n, inp, surf)


func _step(h: float, inp: Dictionary, surf: Dictionary) -> void:
	var m: float = P.m
	var L: float = P.L
	var a: float = P.a
	var b := L - a
	var auto := trans == "auto"
	var md := mode
	var hCg: float = P.h
	var rollF: float = P.rollF + md.rollF

	# --- pedals. Automatic: S brakes, then selects reverse once stopped.
	var thr_raw: float = inp.fwd
	var brk: float = inp.back
	if auto:
		if gear == 0:
			gear = 1
		if inp.back > 0 and not back_was:
			back_fwd = false
		if inp.back > 0 and inp.fwd > 0:
			back_fwd = true
		back_was = inp.back > 0
		if gear >= 1 and inp.back > 0 and inp.fwd == 0 and not back_fwd and vx < 0.6:
			gear = -1
		if gear == -1:
			thr_raw = inp.back
			brk = inp.fwd
			if inp.fwd > 0 and vx > -0.6:
				gear = 1
				thr_raw = inp.fwd
				brk = 0.0
	thr_in += clampf(thr_raw - thr_in, -md.thr * 1.6 * h, md.thr * h)
	var thr_p := thr_in
	var v := speed()
	beta = atan2(vy, absf(vx)) if v > 2.0 else 0.0
	var grip: float = surf.grip * md.grip

	# --- steering: the lock available is what the tyres can use at this speed, plus counter-steer room
	var dmax := minf(0.62, atan(L * P.mu * grip * G / maxf(16.0, v * v)) + P.aPeak * 1.15 + 0.02)
	if drift_t > 0.0 or absf(beta) > 0.15:
		dmax = minf(0.62, maxf(dmax, absf(beta) * 1.15 + 0.22))
	var rate: float = md.steer * (1.7 if (inp.steer == 0 or inp.steer * st < 0) else 1.0) / (0.16 + v * 0.0045)
	st += clampf(inp.steer - st, -rate * h, rate * h)
	var d := st * dmax
	steer = d
	var cd := cos(d)
	var sd := sin(d)

	# --- engine and gearbox
	var AS := assists()
	shift_t = maxf(0.0, shift_t - h)
	var ratio: float = -REVERSE if gear == -1 else (0.0 if gear == 0 else P.gears[gear - 1])
	var engaged := ratio != 0.0 and not (trans == "manual" and inp.clutch > 0) and shift_t <= 0.0
	var k: float = absf(ratio) * P.final * 60.0 / (TAU * P.R)
	var coupled := absf(vx) * k
	var slip_rpm: float = P.idle + thr_p * (P.launch - P.idle)
	var e_rpm: float
	var te := thr_p
	cut_t = maxf(0.0, cut_t - h)
	if engaged:
		# first and reverse slip the clutch: revs climb smoothly with the wheels and lock by lockRpm
		if gear == 1 or gear == -1:
			var S0 := slip_rpm
			var lock_rpm := minf(1.6 * S0, S0 + 0.6 * (P.redline - S0))
			var u := minf(1.0, coupled / lock_rpm)
			var p0 := lock_rpm / (lock_rpm - S0)
			var w := 0.5
			var pw := (p0 - w) / (1.0 - w)
			e_rpm = coupled if coupled >= lock_rpm else S0 + (lock_rpm - S0) * ((1.0 - w) * pow(u, pw) + w * u)
		else:
			e_rpm = maxf(coupled, P.idle * 0.85)
		if e_rpm >= P.redline:
			cut_t = 0.07
		e_rpm = minf(e_rpm, P.redline * 1.01)
		rpm_free = e_rpm
	else:
		var target: float = P.idle + thr_p * (P.redline * 1.04 - P.idle) if (thr_p > 0.02 and cut_t <= 0.0) else P.idle
		rpm_free += (target - rpm_free) * (1.0 - exp(-(P.rev if target > rpm_free else 2.4) * h))
		if rpm_free >= P.redline:
			cut_t = 0.07
		e_rpm = rpm_free
	cut = cut_t > 0.0
	if cut or shift_t > 0.0:
		te = 0.0
	var xr: float = e_rpm / P.redline
	var shape := (xr / 0.85) * (0.8 + 0.2 * clampf(xr / 0.5, 0.0, 1.0)) if xr < 0.85 else 1.0 - 1.5 * pow(xr - 0.85, 2)
	if P.tg > 0:
		var want: float = te * clampf((xr - P.spoolAt) / 0.35, 0.0, 1.0)
		boost += (want - boost) * (1.0 - exp(-((1.0 / P.lag) if want > boost else 3.5) * h))
	var boost_f: float = (1.0 + P.sg + P.tg * boost) / (1.0 + P.sg + P.tg)
	var Fd := 0.0
	if engaged:
		Fd = te * P.powerW * shape * boost_f / (e_rpm * TAU / 60.0) * absf(ratio) * P.final * 0.88 / P.R * signf(ratio)
	if engaged and coupled > P.idle:
		Fd -= signf(vx) * (1.0 - te) * 0.05 * m * G * xr * minf(3.0, absf(ratio))   # engine braking

	# --- tyre loads: static + longitudinal transfer + downforce
	var aero: float = 0.6 * P.down * 3.2 * v * v
	var latG := minf(1.3, absf(ay) / G)
	var Fzf := maxf(0.12 * m * G, m * G * b / L - m * ax * hCg / L + aero * 0.42)
	var Fzr := maxf(0.12 * m * G, m * G * a / L + m * ax * hCg / L + aero * 0.58)
	var hk := hCg / 0.5
	var baseF: float = P.mu * grip * Fzf * (1.0 - 0.16 * rollF * latG * latG * hk)
	var baseR: float = P.muR * md.rear * grip * Fzr * (1.0 - 0.16 * (1.0 - rollF) * latG * latG * hk)
	var capF: float = baseF * P.pf.lat
	var capR: float = baseR * P.pr.lat
	var lonF: float = baseF * P.pf.long
	var lonR: float = baseR * P.pr.long * (P.launchGrip if (gear == 1 and v < 20.0) else 1.0)

	# --- cornering force each axle is asked for (slip angles)
	var vyf := vy + a * r
	var vyr := vy - b * r
	var af := -atan2(-vx * sd + vyf * cd, maxf(2.0, absf(vx * cd + vyf * sd)))
	var ar := -atan2(vyr, maxf(2.0, absf(vx)))
	var Fyf := capF * _tyre(P.B * P.pf.stiff * af)
	var Fyr := capR * _tyre(P.B * P.pr.stiff * ar)

	# --- drift state: handbrake starts it, staying sideways on the throttle keeps it going
	var easy: float = md.drift
	var split: float = P.split
	var over_power := easy > 0.05 and (split < 1.0 if easy > 0.6 else split == 0.0) and thr_p > 0.9 - 0.2 * easy \
		and absf(st) > 0.9 - 0.25 * easy and gear >= 1 and gear <= (3 if easy > 0.6 else 2) \
		and absf(Fd) * (1.0 - split) > lonR * (1.3 - 0.35 * easy)
	po_t = po_t + h if over_power else 0.0
	if inp.hand > 0 or po_t > 0.75 - 0.5 * easy:
		drift_t = 1.0
	elif drift_t > 0.0 and absf(beta) > 0.12 - 0.05 * easy and thr_p > 0.2 and v > 5.0:
		drift_t = maxf(drift_t, 0.35)
	else:
		drift_t = maxf(0.0, drift_t - h)
	var drifting := drift_t > 0.0

	# --- stability control (ESP): compare the yaw the driver asks for with the yaw the car has
	var espM := 0.0
	var esp_cut := 1.0
	var esp_brake := 0.0
	if AS.esp and v > 6.0 and vx > 0.0:
		var rMax: float = P.mu * grip * G / v
		var rWant := clampf(vx * d / (L * (1.0 + pow(v / 38.0, 2))), -rMax, rMax)
		var err := r - rWant
		var over: bool = absf(beta) > md.esc * 0.8 or (absf(err) > 0.09 + 0.05 * md.esc * 3.0 and signf(err) == signf(r) and absf(r) > absf(rWant))
		var under: bool = not over and absf(af) > P.aPeak * 1.25 and absf(r) < absf(rWant) * 0.82 and absf(rWant) > 0.05
		if over and not drifting:
			var kO := clampf(maxf(absf(err) - 0.07, (absf(beta) - md.esc * 0.8) * 1.6), 0.0, 0.5) / 0.5
			espM = -signf(r if r != 0.0 else err) * kO * 0.3 * baseF * P.track / 2.0
			esp_brake = absf(espM) / (P.track / 2.0)
			esp_cut = 1.0 - 0.75 * kO
		elif under:
			var kU := clampf((absf(rWant) - absf(r)) / maxf(0.05, absf(rWant)), 0.0, 1.0)
			espM = signf(rWant) * kU * 0.16 * baseR * P.track / 2.0
			esp_brake = absf(espM) / (P.track / 2.0)
			esp_cut = 1.0 - 0.5 * kU
		esp_on = 0.25 if espM != 0.0 else maxf(0.0, esp_on - h)
	else:
		esp_on = maxf(0.0, esp_on - h)
	if Fd * vx >= 0.0:
		Fd *= esp_cut

	# --- grip left over after cornering is what the brakes and the engine may use
	var leftF := lonF * sqrt(maxf(0.09, 1.0 - pow(md.tcK * Fyf / maxf(1.0, capF), 2)))
	var leftR := lonR * sqrt(maxf(0.09, 1.0 - pow(md.tcK * Fyr / maxf(1.0, capR), 2)))
	var dir := -signf(vx) if absf(vx) > 0.25 else 0.0
	var Fb: float = brk * m * G * 1.25 * md.brake
	var FbF := Fb * 0.66
	var FbR := Fb * 0.34
	var want_lock_f := FbF > lonF * (0.75 if lock_f else 1.02) and v > 1.5
	var want_lock_r := FbR > lonR * (0.75 if lock_r else 1.02) and v > 1.5
	if AS.abs:
		abs_on = 0.2 if ((FbF > leftF * 0.97 or FbR > leftR * 0.97) and v > 2.0) else maxf(0.0, abs_on - h)
		FbF = minf(FbF, leftF * 0.97)
		FbR = minf(FbR, leftR * 0.97)
		lock_f = false
		lock_r = false
	else:
		abs_on = 0.0
		lock_f = want_lock_f
		lock_r = want_lock_r

	# --- drive. TCS on: torque is cut to what the surface can take. Off: excess torque spins the wheels.
	var loose := 0.9 if grip < 0.85 else 1.0
	var tcs_hit := false
	var res_f := _drive(Fd * split, lonF, leftF, false, AS, drifting, md, loose, easy)
	var res_r := _drive(Fd * (1.0 - split), lonR, leftR, true, AS, drifting, md, loose, easy)
	tcs_hit = res_f[3] or res_r[3]
	var Fdf: float = res_f[0]
	var Fdr: float = res_r[0]
	spin_f = res_f[1]
	spin_r = res_r[1]
	var front_lat: float = res_f[2]
	var rear_lat: float = res_r[2]
	tcs_on = 0.2 if (tcs_hit and absf(Fd) > 1.0) else maxf(0.0, tcs_on - h)
	if inp.hand > 0:
		rear_lat *= 0.42
	Fyr *= rear_lat
	Fyf *= front_lat
	if split > 0.0:
		Fyf *= 1.0 - 0.1 * pow(minf(1.0, Fdf / lonF), 2)
	var Fxf := Fdf + dir * FbF
	var Fxr: float = Fdr + dir * FbR + dir * inp.hand * lonR * 0.8
	# locked wheels: pure sliding friction opposite to the direction the tyre is moving
	if lock_f:
		var spf := Vector2(vx, vyf).length()
		if spf == 0.0: spf = 1.0
		Fxf = -0.8 * lonF * vx / spf
		Fyf = -0.8 * lonF * vyf / spf * cd
	if lock_r:
		var spr := Vector2(vx, vyr).length()
		if spr == 0.0: spr = 1.0
		Fxr = -0.8 * lonR * vx / spr
		Fyr = -0.8 * lonR * vyr / spr
	Fxf += dir * esp_brake * 0.5
	Fxr += dir * esp_brake * 0.5

	# --- resistances and gradient
	var fwd_dot: float = cos(psi) * surf.tx - sin(psi) * surf.tz
	var off_drag: float = surf.drag
	var roll_res: float = 0.014 * (Fzf * P.pf.roll + Fzr * P.pr.roll) / (m * G)
	var drag: float = 0.6 * P.cda * vx * absf(vx) + signf(vx) * (m * G * (roll_res + off_drag * 0.14)) \
		+ off_drag * m * 0.05 * vx + m * G * surf.slope * fwd_dot

	# --- integrate
	var axl := (Fxf * cd - Fyf * sd + Fxr - drag) / m
	var ayl := (Fxf * sd + Fyf * cd + Fyr) / m
	vx += (axl + vy * r) * h
	vy += (ayl - vx * r) * h
	r += (a * (Fxf * sd + Fyf * cd) - b * Fyr + espM) / P.Iz * h
	if v < 3.0:                                   # parking speeds: blend to a kinematic model
		var wk := 1.0 - v / 3.0
		vy *= 1.0 - minf(1.0, h * 8.0 * wk)
		r += (vx * tan(d) / L - r) * minf(1.0, h * 10.0 * wk)
	if brk > 0 and thr_p == 0.0 and absf(vx) < 0.35:
		vx = 0.0; vy *= 0.5; r *= 0.5
	r *= 1.0 - minf(1.0, h * 0.2)
	# Drift mode's gentle catch, so a slide can be held at a big angle without spinning
	if md.drift > 0.6 and v > 4.0:
		var ex := clampf((absf(beta) - 0.95) / 0.3, 0.0, 1.0)
		if ex > 0.0:
			vy *= 1.0 - minf(1.0, h * 3.0 * ex)
			r *= 1.0 - minf(1.0, h * 2.0 * ex)
	# ESP's last line of defence: past the mode's limit it brakes wheels hard enough to stop a spin
	if AS.esp and v > 4.0:
		var lim: float = maxf(0.85, md.esc) if drifting else md.esc
		var ex2 := clampf((absf(beta) - lim) / 0.3, 0.0, 1.0)
		if ex2 > 0.0:
			vy *= 1.0 - minf(1.0, h * (3.0 if drifting else 5.0) * ex2)
			r *= 1.0 - minf(1.0, h * 2.5 * ex2)
			vx *= 1.0 - minf(1.0, h * 0.25 * ex2)
			esp_on = 0.25
	psi += r * h
	var cp := cos(psi)
	var sp := sin(psi)
	x += (vx * cp - vy * sp) * h
	z += (-vx * sp - vy * cp) * h
	ax += (axl - ax) * minf(1.0, h * 12.0)
	ay += (ayl - ay) * minf(1.0, h * 12.0)

	# --- automatic gearbox
	if auto and gear >= 1 and shift_t <= 0.0:
		if maxf(coupled, e_rpm) > P.redline * 0.965 and gear < 6:
			gear += 1
			shift_t = 0.18 * md.shift
		elif gear > 1 and coupled * P.gears[gear - 2] / P.gears[gear - 1] < P.redline * (0.8 if thr_p > 0.7 else 0.52):
			gear -= 1
			shift_t = 0.13 * md.shift
	rpm += (e_rpm - rpm) * minf(1.0, h * 22.0)
	thr = te
	var sv := clampf(v / 8.0, 0.0, 1.0)
	slip = maxf(slip * (1.0 - h * 6.0), maxf(minf(1.5, maxf(spin_f, spin_r) * 0.8),
		maxf(clampf((absf(ar) - P.aPeak) / 0.25, 0.0, 1.0) * sv,
		maxf(clampf((absf(af) - P.aPeak * 1.25) / 0.25, 0.0, 1.0) * sv, 1.0 if ((lock_f or lock_r) and v > 3.0) else 0.0))))


## Share one axle's drive force out against the grip it has. Returns [force, wheelspin, side-grip factor, tcs acted].
func _drive(req: float, lon: float, lft: float, is_rear: bool, AS: Dictionary, drifting: bool, md: Dictionary, loose: float, easy: float) -> Array:
	var tc_on: bool = AS.tcs and not (is_rear and drifting)
	var lim: float = lft * md.tcLim * loose
	if tc_on and absf(req) > minf(lim, lon * 1.08):
		var f := signf(req) * minf(lim, lon * 1.08)
		return [f, (absf(f) / lon - 1.0) if absf(f) > lon else 0.0, 1.0, true]
	if absf(req) <= lon:
		return [req, 0.0, 1.0 if tc_on else sqrt(maxf(0.2, 1.0 - 0.8 * pow(req / lon, 2))), false]
	var spin := absf(req) / lon - 1.0                # a spinning tyre pushes ~12 % less and has little side grip
	return [signf(req) * lon * (0.88 + 0.06 / (1.0 + spin * 3.0)), spin,
		sqrt(maxf(0.1 + (0.12 * easy if is_rear else 0.0), 0.3 - 0.2 * minf(1.0, spin))), false]
