extends Button


func _ready() -> void:
	mouse_entered.connect(_on_mouse_entered)
	pressed.connect(_on_pressed)


func _on_pressed() -> void:
	AudioManager.play_ui_confirm()

func _on_mouse_entered() -> void:
	AudioManager.play_ui_tick()
