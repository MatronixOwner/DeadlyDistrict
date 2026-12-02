class_name Sound
extends RefCounted
## Звуки игры.  Пока это синтезированные звуки первой части (их делает программа tools/gen_sounds.py
## в корне репозитория); записи с настоящих машин и улиц — дело следующих версий.

const DIR := "res://assets/audio/"

static var _cache := {}


static func stream(name: String, loop: bool = false) -> AudioStream:
	var key := name + ("#loop" if loop else "")
	if _cache.has(key):
		return _cache[key]
	var path := DIR + name + ".wav"
	if not ResourceLoader.exists(path):
		_cache[key] = null
		return null
	var st := load(path) as AudioStreamWAV
	if st != null and loop:
		st = st.duplicate() as AudioStreamWAV
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		var frame := (2 if st.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if st.stereo else 1)
		st.loop_end = st.data.size() / frame
	_cache[key] = st
	return st


static func player3d(parent: Node3D, name: String, loop: bool, volume_db: float = 0.0, max_distance: float = 60.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(name, loop)
	p.volume_db = volume_db
	p.max_distance = max_distance
	p.unit_size = 6.0
	p.attenuation_filter_cutoff_hz = 9000.0
	parent.add_child(p)
	return p


static func one_shot(parent: Node3D, name: String, volume_db: float = 0.0, max_distance: float = 80.0, pitch: float = 1.0) -> void:
	## Разовый звук: проиграть и освободить плеер.
	var p := player3d(parent, name, false, volume_db, max_distance)
	p.pitch_scale = pitch
	p.finished.connect(p.queue_free)
	p.play()


static func player(parent: Node, name: String, loop: bool, volume_db: float = 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream(name, loop)
	p.volume_db = volume_db
	parent.add_child(p)
	return p
