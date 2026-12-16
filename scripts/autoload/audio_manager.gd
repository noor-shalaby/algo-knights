extends Node

const SAMPLE_RATE: float = 22050.0
const POOL_SIZE: int = 8

var _sfx_pool: Array[AudioStreamPlayer] = []
var _pool_index: int = 0
var _proc_player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback

# Preload or assign your external SFX here as you add them
var sfx_library: Dictionary[StringName, AudioStream] = {
	&"match_start": preload("uid://cpo5sya5lcc0h"),
	&"sword_clash": preload("uid://bbu8cohtnectc"),
	&"unit_pain": preload("uid://q7ayavj208xg"),
	&"unit_death": preload("uid://bv05v3wa7ddtx"),
	&"victory": preload("uid://xvf1h3hgqeko"),
	&"defeat": preload("uid://biy1bfyc24ag2"),
	# &"step": preload("res://assets/audio/sfx/step.ogg"),
	&"unit_select": preload("uid://b62pp848nx83i"),
	&"ui_select": preload("uid://30sgiqitimae")
}


func _ready() -> void:
	_setup_pool()
	_setup_procedural_synth()
	get_tree().node_added.connect(_on_node_added)
	_scan_existing_nodes(get_tree().root)


func _setup_pool() -> void:
	for i: int in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.bus = &"SFX"
		add_child(player)
		_sfx_pool.append(player)


func _setup_procedural_synth() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.15

	_proc_player = AudioStreamPlayer.new()
	_proc_player.stream = gen
	_proc_player.bus = &"SFX"
	_proc_player.volume_db = -8.0
	add_child(_proc_player)
	_proc_player.play()
	_playback = _proc_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _scan_existing_nodes(node: Node) -> void:
	_connect_ui_node(node)
	for child: Node in node.get_children():
		_scan_existing_nodes(child)


func _on_node_added(node: Node) -> void:
	_connect_ui_node(node)


func _connect_ui_node(node: Node) -> void:
	# Covers Button, TextureButton, CheckButton, CheckBox, OptionButton, and MenuButton
	if node is BaseButton:
		var btn := node as BaseButton
		if not btn.pressed.is_connected(_on_ui_click):
			btn.pressed.connect(_on_ui_click)

	# Covers selecting an item inside an OptionButton dropdown
	if node is OptionButton:
		var opt := node as OptionButton
		if not opt.item_selected.is_connected(_on_ui_click):
			opt.item_selected.connect(_on_ui_click.unbind(1))

	# Covers MenuButton popups and standalone PopupMenu dropdowns
	if node is MenuButton:
		var menu_btn := node as MenuButton
		var popup: PopupMenu = menu_btn.get_popup()
		if popup != null and not popup.id_pressed.is_connected(_on_ui_click):
			popup.id_pressed.connect(_on_ui_click.unbind(1))
	elif node is PopupMenu:
		var popup_menu := node as PopupMenu
		if not popup_menu.id_pressed.is_connected(_on_ui_click):
			popup_menu.id_pressed.connect(_on_ui_click.unbind(1))


func _on_ui_click() -> void:
	play_sfx(&"ui_select", 0.03, 1.0)


## Play a loaded .ogg/.wav sound with optional pitch randomization
func play_sfx(sfx_name: StringName, pitch_variance: float = 0.05, base_pitch: float = 1.0) -> void:
	var stream: AudioStream = sfx_library.get(sfx_name)
	if stream == null:
		return

	var player: AudioStreamPlayer = _sfx_pool[_pool_index]
	_pool_index = (_pool_index + 1) % POOL_SIZE

	player.stream = stream
	player.pitch_scale = base_pitch + randf_range(-pitch_variance, pitch_variance)
	player.play()


## Procedural UI / Menu Hover Tick (crisp mechanical click)
func play_ui_tick(pitch_mult: float = 1.0) -> void:
	_push_tone(880.0 * pitch_mult, 440.0 * pitch_mult, 0.028, 0.35, true)


## Procedural UI Confirm (two-step ascending crystal lock)
func play_ui_confirm() -> void:
	_push_tone(523.25, 1046.5, 0.085, 0.4, false)


## Procedural Pathfinding Step (call per tile with step_index = 0, 1, 2...)
func play_path_step(step_index: int) -> void:
	var freq: float = 440.0 * pow(1.045, clampi(step_index, 0, 24))
	_push_tone(freq, freq * 1.02, 0.035, 0.25, false)


## Procedural Invalid / Blocked Node Buzz
func play_invalid() -> void:
	_push_tone(155.0, 110.0, 0.09, 0.35, true)


func _push_tone(start_freq: float, end_freq: float, duration: float, gain: float, square_wave: bool) -> void:
	if _playback == null:
		return

	var total_frames: int = int(SAMPLE_RATE * duration)
	if _playback.get_frames_available() < total_frames:
		_playback.clear_buffer()

	var phase: float = 0.0
	for i: int in range(total_frames):
		var t: float = float(i) / float(total_frames)
		var freq: float = lerpf(start_freq, end_freq, t)
		var env: float = (1.0 - t) * (1.0 - t) # Exponential decay

		var sample: float = sin(phase * TAU)
		if square_wave:
			sample = 1.0 if sample >= 0.0 else -1.0

		var val: float = sample * env * gain
		_playback.push_frame(Vector2(val, val))
		phase = fmod(phase + freq / SAMPLE_RATE, 1.0)
