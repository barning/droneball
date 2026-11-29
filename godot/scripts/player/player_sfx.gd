class_name PlayerSfx
## Procedurally generated player sounds (no asset files). Safe with the Dummy audio driver.

const MIX_RATE := 22050

static var _whoosh: AudioStreamWAV


## Short airy swoosh: band-passed noise with a rising-then-falling centre and a fast envelope.
static func whoosh() -> AudioStreamWAV:
	if _whoosh != null:
		return _whoosh
	var length := 0.3
	var n := int(MIX_RATE * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var lp1 := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / float(MIX_RATE)
		var u := t / length
		# Envelope: quick swell, peak at ~35 %, smooth tail.
		var env := pow(sin(PI * pow(u, 0.6)), 2.0)
		# Sweep the band from ~500 Hz to ~2.4 kHz and back down.
		var fc := 500.0 + 1900.0 * sin(PI * clampf(u * 1.2, 0.0, 1.0))
		var a := clampf(TAU * fc / float(MIX_RATE), 0.0, 1.0)
		var noise := rng.randf_range(-1.0, 1.0)
		lp1 += a * (noise - lp1)
		lp2 += a * 0.5 * (lp1 - lp2)
		var band := lp1 - lp2
		var v := clampf(band * env * 2.6, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = MIX_RATE
	s.stereo = false
	s.data = data
	_whoosh = s
	return s
