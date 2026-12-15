extends Node
## Background music. One looping player that survives scene changes; a track id without a file is silent.
## Ported from Infinity Balls (buses, volumes, looping); the track list is Trade Empire's own.
## Add a track by dropping the file in assets/audio and listing it in TRACKS.

## track id -> path. Empty in M1 (no audio assets yet); add tracks here.
const TRACKS := {}
const GAIN_DB := {}   # per-track offset so every track sounds equally loud
const VOLUME_DB := -12.0

const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"

var _player: AudioStreamPlayer
var _current: String = ""


## Creates the Music / SFX buses (once) and applies the saved volumes. Safe to call from any autoload.
static func ensure_buses() -> void:
	var cfg := ConfigFile.new()
	cfg.load(Loc.CFG_PATH)
	for bus in [BUS_MUSIC, BUS_SFX]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
			var v: Variant = cfg.get_value("options", "vol_" + bus, 1.0)
			var ok := (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v))   # a damaged options.cfg must not stop audio setup
			set_volume(bus, clampf(float(v), 0.0, 1.0) if ok else 1.0, false)


## Linear 0..1 per bus. 0 mutes. Saved with the other options.
static func get_volume(bus: String) -> float:
	var i := AudioServer.get_bus_index(bus)
	return 1.0 if i < 0 else db_to_linear(AudioServer.get_bus_volume_db(i))


static func set_volume(bus: String, v: float, save: bool = true) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	v = clampf(v, 0.0, 1.0)
	AudioServer.set_bus_volume_db(i, linear_to_db(v))
	AudioServer.set_bus_mute(i, v <= 0.001)
	if save:
		var cfg := ConfigFile.new()
		cfg.load(Loc.CFG_PATH)
		cfg.set_value("options", "vol_" + bus, v)
		cfg.save(Loc.CFG_PATH)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps playing while the tree is paused (popups, card picker)
	ensure_buses()
	_player = AudioStreamPlayer.new()
	_player.bus = BUS_MUSIC
	_player.volume_db = VOLUME_DB
	add_child(_player)


## Starts the theme's track; does nothing if it is already playing, stops music if the theme has none.
func play_theme(theme_id: String) -> void:
	if theme_id == _current and _player.playing:
		return
	_current = theme_id
	if not TRACKS.has(theme_id) or not ResourceLoader.exists(TRACKS[theme_id]):
		_player.stop()
		return
	var stream: AudioStream = load(TRACKS[theme_id])
	if stream is AudioStreamMP3 or stream is AudioStreamOggVorbis:
		stream.loop = true
	_player.stream = stream
	_player.volume_db = VOLUME_DB + float(GAIN_DB.get(theme_id, 0.0))
	_player.play()


func stop() -> void:
	_current = ""
	_player.stop()
