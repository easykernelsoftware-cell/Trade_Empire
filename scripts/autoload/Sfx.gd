extends Node
## One-shot sound effects (assets/audio/sfx/<name>.ogg). A small player pool, a per-sound minimum gap,
## and a click on every button in every scene. Ported from Infinity Balls; sounds missing on disk are skipped.

const DIR := "res://assets/audio/sfx/"
# name -> [volume dB, min seconds between plays of this sound]
const SOUNDS := {
	"click": [-8.0, 0.05],
	"coin": [-8.0, 0.08],
}
const POOL := 10

var _streams: Dictionary = {}
var _last: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # clicks and jingles must work while the tree is paused
	Music.ensure_buses()
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = Music.BUS_SFX
		add_child(p)
		_players.append(p)
	for n in SOUNDS:
		var path: String = DIR + n + ".ogg"
		if ResourceLoader.exists(path):
			_streams[n] = load(path)
		elif FileAccess.file_exists(path):   # not imported yet (editor has not rescanned): read the raw ogg so the sound still plays
			var raw := AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))
			if raw != null:
				_streams[n] = raw
	get_tree().node_added.connect(_on_node_added)


func play(sound: String, pitch: float = 1.0) -> void:
	if not _streams.has(sound):
		return
	var now := Time.get_ticks_msec() * 0.001
	if now - float(_last.get(sound, -10.0)) < float(SOUNDS[sound][1]):
		return
	_last[sound] = now
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = _streams[sound]
	p.volume_db = float(SOUNDS[sound][0])
	p.pitch_scale = pitch
	p.play()


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		(n as BaseButton).pressed.connect(play.bind("click"))
