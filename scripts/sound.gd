class_name Sound
extends Node
## Plays the effects and the quiet toy-box tune. The files are made by tools/export-data.mjs.

var on := true: set = _set_on
var _players: Array[AudioStreamPlayer] = []
var _music := AudioStreamPlayer.new()
var _next := 0
var _streams := {}

func _ready() -> void:
	for k in 14:
		var p := AudioStreamPlayer.new(); add_child(p); _players.append(p)
	var tune: AudioStreamWAV = load("res://sounds/music.wav").duplicate()
	tune.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tune.loop_end = int(tune.get_length() * tune.mix_rate)
	_music.stream = tune; _music.volume_db = linear_to_db(0.16); add_child(_music)

func play(what: String) -> void:
	if not on: return
	if not _streams.has(what): _streams[what] = load("res://sounds/%s.wav" % what)
	_next = (_next + 1) % _players.size()
	_players[_next].stream = _streams[what]
	_players[_next].play()
func plink(n: int) -> void: play("plink%d" % clampi(n, 0, 20))

func _set_on(v: bool) -> void:
	on = v
	if not is_inside_tree(): return
	if v: _music.play()
	else:
		_music.stop()
		for p in _players: p.stop()
