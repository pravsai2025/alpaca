extends AudioStreamPlayer
## Synthesised engine note (a much lighter version of the web game's Web Audio engine, audio.js).
##
## Every cylinder firing starts a short decaying pulse at the engine's "tone" frequency, so the
## spacing of the pulses follows the rpm the way a real engine's does; a little noise rides on each
## pulse, the volume and brightness follow the throttle, and wind / tyre noise follows the speed.

const RATE := 22050.0

var cyl := 6
var tone := 100.0
var noise_k := 0.2
var redline := 7000.0
var rpm := 800.0
var load := 0.0
var speed := 0.0
var slip := 0.0

var _pb: AudioStreamGeneratorPlayback
var _fire_ph := 0.0      # 0..1 between firings
var _pulse_t := 1.0      # seconds since the last firing
var _pulse_a := 0.0
var _tone_ph := 0.0
var _lp := 0.0           # one-pole low-pass state (exhaust muffling)
var _wind := 0.0
var _rng := RandomNumberGenerator.new()


func setup(engine: Dictionary) -> void:
	cyl = int(engine.get("cyl", 6))
	tone = float(engine.get("tone", 100.0))
	noise_k = float(engine.get("noise", 0.2))
	redline = float(engine.get("redline", 7000.0))
	rpm = float(engine.get("idle", 800.0))
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.12
	stream = gen
	volume_db = -6.0
	play()
	_pb = get_stream_playback()


func set_state(p_rpm: float, p_load: float, p_speed: float, p_slip: float) -> void:
	rpm = p_rpm
	load = clampf(p_load, 0.0, 1.0)
	speed = p_speed
	slip = clampf(p_slip, 0.0, 1.0)


func _process(_dt: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var fire_hz := maxf(5.0, rpm / 120.0 * cyl)          # firings per second (four-stroke)
	var r := clampf(rpm / redline, 0.0, 1.0)
	var decay := exp(-1.0 / (RATE * (0.012 + 0.02 * (1.0 - r))))
	var tone_hz := tone * (0.9 + 0.5 * r)
	var gain := 0.18 + 0.32 * load + 0.15 * r
	var cutoff := clampf(0.08 + 0.35 * load + 0.25 * r, 0.05, 0.9)
	var wind_g := clampf(speed / 70.0, 0.0, 1.0) * 0.12 + slip * 0.15
	for i in n:
		_fire_ph += fire_hz / RATE
		if _fire_ph >= 1.0:
			_fire_ph -= 1.0
			_pulse_a = 0.75 + _rng.randf() * 0.25 * (1.0 + noise_k)
			_tone_ph = 0.0
		_pulse_a *= decay
		_tone_ph += tone_hz / RATE
		var s := sin(TAU * _tone_ph) + 0.45 * sin(TAU * _tone_ph * 2.63) + noise_k * (_rng.randf() * 2.0 - 1.0)
		var raw := s * _pulse_a
		_lp += (raw - _lp) * cutoff
		_wind += ((_rng.randf() * 2.0 - 1.0) - _wind) * 0.08
		var v := clampf(_lp * gain + _wind * wind_g, -1.0, 1.0)
		_pb.push_frame(Vector2(v, v))
