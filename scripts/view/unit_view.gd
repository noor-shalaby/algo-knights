class_name UnitView
extends Node2D

const HIT_FLASH_SHADER_AND_DISSOLVE: Shader = preload("res://shaders/hit_flash_and_dissolve.gdshader")
const TEAM_0_FRAMES: SpriteFrames = preload("res://assets/sprites/team0_frames.tres")
const TEAM_1_FRAMES: SpriteFrames = preload("res://assets/sprites/team1_frames.tres")

const HP_FULL_COLOR: Color = Color(0.20, 0.85, 0.30, 1.0)
const HP_MID_COLOR: Color = Color(0.95, 0.82, 0.15, 1.0)
const HP_LOW_COLOR: Color = Color(0.90, 0.22, 0.22, 1.0)
const DEFAULT_ACTIVE_COLOR: Color = Color(0.30, 0.90, 1.0, 0.95)

@onready var anim_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hp_bar: ProgressBar = $HPBar

var unit_id: int = -1
var is_dying: bool = false
var _flash_mat: ShaderMaterial
var _hp_fill_style: StyleBoxFlat
var _hp_tween: Tween
var _active_tween: Tween

var _is_active_unit: bool = false
var _active_ring_color: Color = DEFAULT_ACTIVE_COLOR
var _ring_pulse: float = 0.0

func _ready() -> void:
	_flash_mat = ShaderMaterial.new()
	_flash_mat.shader = HIT_FLASH_SHADER_AND_DISSOLVE
	_flash_mat.set_shader_parameter("flash_amount", 0.0)
	_flash_mat.set_shader_parameter("dissolve_progress", 0.0)
	anim_sprite.material = _flash_mat

	if hp_bar != null:
		var base_fill: StyleBox = hp_bar.get_theme_stylebox("fill")
		if base_fill is StyleBoxFlat:
			_hp_fill_style = (base_fill as StyleBoxFlat).duplicate() as StyleBoxFlat
		else:
			_hp_fill_style = StyleBoxFlat.new()
		hp_bar.add_theme_stylebox_override("fill", _hp_fill_style)
		if not hp_bar.value_changed.is_connected(_on_hp_bar_value_changed):
			hp_bar.value_changed.connect(_on_hp_bar_value_changed)

func _process(delta: float) -> void:
	if _is_active_unit and not is_dying:
		_ring_pulse += delta * 5.0
		queue_redraw()

func _draw() -> void:
	if not _is_active_unit or is_dying:
		return

	var pulse_offset: float = sin(_ring_pulse) * 0.75
	var center := Vector2(0.0, 5.0)
	var radius: float = 6.5 + pulse_offset
	var alpha: float = 0.75 + 0.20 * sin(_ring_pulse)

	var ring_col := Color(_active_ring_color.r, _active_ring_color.g, _active_ring_color.b, alpha)
	var fill_col := Color(_active_ring_color.r, _active_ring_color.g, _active_ring_color.b, 0.18)

	draw_set_transform(center, 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, radius, fill_col)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24, ring_col, 1.25)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func set_active_highlight(active: bool, color: Color = DEFAULT_ACTIVE_COLOR) -> void:
	_is_active_unit = active
	_active_ring_color = color
	if active:
		_ring_pulse = 0.0
	queue_redraw()

func _exit_tree() -> void:
	_kill_tweens()

func _kill_tweens() -> void:
	if _hp_tween != null and _hp_tween.is_valid():
		_hp_tween.kill()
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()

func _on_hp_bar_value_changed(new_val: float) -> void:
	_apply_hp_gradient(new_val)

func _apply_hp_gradient(current_val: float) -> void:
	if _hp_fill_style == null or hp_bar == null:
		return
	var max_val: float = maxf(1.0, float(hp_bar.max_value))
	var ratio: float = clampf(current_val / max_val, 0.0, 1.0)

	var col: Color
	if ratio >= 0.5:
		var t_high: float = (ratio - 0.5) / 0.5
		col = HP_MID_COLOR.lerp(HP_FULL_COLOR, t_high)
	else:
		var t_low: float = ratio / 0.5
		col = HP_LOW_COLOR.lerp(HP_MID_COLOR, t_low)

	_hp_fill_style.bg_color = col

func setup(unit_data: Dictionary, world_pos: Vector2) -> void:
	_kill_tweens()
	unit_id = unit_data["id"]
	is_dying = false
	_is_active_unit = false
	position = world_pos
	anim_sprite.position = Vector2.ZERO
	modulate = Color.WHITE
	anim_sprite.modulate = Color.WHITE
	hp_bar.visible = true
	hp_bar.max_value = max(1, unit_data.get("max_hp", unit_data["hp"]))
	update_from_data(unit_data)
	queue_redraw()

	if unit_data["team"] == 0:
		anim_sprite.sprite_frames = TEAM_0_FRAMES
		anim_sprite.flip_h = false
	else:
		anim_sprite.sprite_frames = TEAM_1_FRAMES
		anim_sprite.flip_h = true

	if _flash_mat != null:
		_flash_mat.set_shader_parameter("flash_amount", 0.0)
		_flash_mat.set_shader_parameter("dissolve_progress", 0.0)

	play_idle()

func update_from_data(unit_data: Dictionary) -> void:
	if not is_instance_valid(self):
		return

	var target_hp: float = float(max(0, unit_data["hp"]))
	if hp_bar != null and not is_equal_approx(hp_bar.value, target_hp):
		if _hp_tween != null and _hp_tween.is_valid():
			_hp_tween.kill()
		_hp_tween = create_tween()
		_hp_tween.tween_property(hp_bar, "value", target_hp, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	if is_dying or unit_data["hp"] <= 0:
		_is_active_unit = false
		if hp_bar != null:
			hp_bar.visible = false
		queue_redraw()
		return

	visible = true

func play_hit_impact(strength: float = 1.5, duration: float = 0.14) -> void:
	if not is_instance_valid(self) or anim_sprite == null:
		return
	anim_sprite.position = Vector2.ZERO
	
	AudioManager.play_sfx(&"unit_pain", 0.08, 1.0)
	
	var tween := create_tween()
	tween.set_parallel(true)

	if _flash_mat != null:
		tween.tween_method(
			func(val: float) -> void:
				if is_instance_valid(self) and _flash_mat != null:
					_flash_mat.set_shader_parameter("flash_amount", val),
			1.0,
			0.0,
			duration
		)

	var shake_tween := create_tween()
	var step_time: float = duration / 4.0
	shake_tween.tween_property(anim_sprite, "position:x", strength, step_time * 0.5)
	shake_tween.tween_property(anim_sprite, "position:x", -strength, step_time)
	shake_tween.tween_property(anim_sprite, "position:x", strength * 0.5, step_time)
	shake_tween.tween_property(anim_sprite, "position:x", 0.0, step_time * 1.5)

	await tween.finished
	if not is_instance_valid(self) or anim_sprite == null:
		return
	anim_sprite.position = Vector2.ZERO

func play_idle() -> void:
	if not is_instance_valid(self) or is_dying or anim_sprite == null:
		return
	if anim_sprite.sprite_frames != null and anim_sprite.sprite_frames.has_animation("idle"):
		anim_sprite.play("idle")

func play_attack() -> void:
	if not is_instance_valid(self) or is_dying or anim_sprite == null:
		return
	if anim_sprite.sprite_frames != null and anim_sprite.sprite_frames.has_animation("attack"):
		AudioManager.play_sfx("sword_clash")
		anim_sprite.play("attack")
		await anim_sprite.animation_finished
		if not is_instance_valid(self):
			return
		play_idle()

func play_disintegrate(duration: float = 0.2) -> void:
	if not is_instance_valid(self) or anim_sprite == null or not (anim_sprite.material is ShaderMaterial):
		if is_instance_valid(self):
			visible = false
		return

	var mat := anim_sprite.material as ShaderMaterial
	mat.set_shader_parameter("flash_amount", 0.0)
	mat.set_shader_parameter("dissolve_progress", 0.0)

	if hp_bar != null:
		hp_bar.visible = false

	_active_tween = create_tween()
	_active_tween.tween_method(
		func(v: float) -> void:
			if is_instance_valid(self):
				mat.set_shader_parameter("dissolve_progress", v),
		0.0,
		1.0,
		duration
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await _active_tween.finished

	if not is_instance_valid(self):
		return
	visible = false

func play_die() -> void:
	if not is_instance_valid(self) or is_dying:
		return
	AudioManager.play_sfx(&"unit_death", 0.06, 0.95)
	is_dying = true
	_is_active_unit = false
	queue_redraw()
	if hp_bar != null:
		hp_bar.visible = false
	if anim_sprite != null:
		anim_sprite.position = Vector2.ZERO
		if anim_sprite.sprite_frames != null and anim_sprite.sprite_frames.has_animation("die"):
			anim_sprite.play("die")
			await anim_sprite.animation_finished
			if not is_instance_valid(self):
				return

	if not is_instance_valid(self):
		return
	modulate.a = 1.0
	await play_disintegrate()

func move_along_path(path: Array, layer: TileMapLayer, step_duration: float = 0.12) -> void:
	if not is_instance_valid(self) or path.size() <= 1 or is_dying or layer == null:
		return

	if anim_sprite != null and anim_sprite.sprite_frames != null and anim_sprite.sprite_frames.has_animation("walk"):
		anim_sprite.play("walk")

	_active_tween = create_tween()
	for i: int in range(1, path.size()):
		var grid_pos: Vector2i = path[i]
		var target_px: Vector2 = layer.map_to_local(grid_pos)
		_active_tween.tween_property(self, "position", target_px, step_duration)

	await _active_tween.finished
	if not is_instance_valid(self):
		return
	play_idle()

func reset_visuals(unit_data: Dictionary) -> void:
	if not is_instance_valid(self):
		return
	_kill_tweens()

	is_dying = false
	_is_active_unit = false
	modulate = Color(1.0, 1.0, 1.0, 1.0)
	visible = unit_data.get("hp", 0) > 0
	queue_redraw()

	if anim_sprite != null:
		anim_sprite.position = Vector2.ZERO
		anim_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
		if anim_sprite.sprite_frames != null and anim_sprite.sprite_frames.has_animation("idle"):
			anim_sprite.play("idle")

	if anim_sprite != null and anim_sprite.material is ShaderMaterial:
		var mat := anim_sprite.material as ShaderMaterial
		mat.set_shader_parameter("flash_amount", 0.0)
		mat.set_shader_parameter("dissolve_progress", 0.0)

	if hp_bar != null:
		var max_hp: float = float(unit_data.get("max_hp", unit_data.get("hp", 100)))
		hp_bar.max_value = max_hp
		hp_bar.value = float(max(0, unit_data.get("hp", 0)))
		_apply_hp_gradient(hp_bar.value)
		hp_bar.visible = visible
