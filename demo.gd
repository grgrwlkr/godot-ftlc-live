extends Node3D
## A runtime hint for people who press Play instead of opening the editor dock.
## This demo never launches a compiler in a running game.

func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var center := CenterContainer.new()
	layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var guide := Label.new()
	guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide.add_theme_font_size_override("font_size", 18)
	if OS.get_locale_language() == "ru":
		guide.text = "FTLC Live работает в редакторе Godot.\n\nОстанови игру и открой вкладку FTLC Live.\nВыбери beacon.cpp и нажми «Старт»."
	else:
		guide.text = "FTLC Live runs in the Godot editor.\n\nStop the game and open the FTLC Live tab.\nSelect beacon.cpp and press Start."
	center.add_child(guide)
