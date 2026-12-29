extends Node3D
## The editor tab and this opt-in game example are independent.
const Runtime := preload("res://addons/ftlc_live/runtime.gd")
const SOURCE := "res://addons/ftlc_live/examples/motion.cpp"
const PAPER := Color("eaf6f9")
const MINT := Color("60e1c5")
const FAINT := Color("98b3c1")

var host := Runtime.new()
var button := Button.new()
var canvas := Control.new()
var angle := 0.0
var builds := 0
var armed := false
var status := ""
var error := ""
var pending := 0.0
var ru := OS.get_locale_language() == "ru"


func _ready() -> void:
	add_child(host)
	host.activated.connect(_activated)
	host.reply.connect(_advance)
	host.failed.connect(_failed)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.draw.connect(_draw_demo)
	canvas.add_child(button)
	button.custom_minimum_size = Vector2(244, 46)
	button.pressed.connect(_toggle)
	button.grab_focus()
	_stopped()


func _stopped() -> void:
	armed = false
	status = "Готово к запуску" if ru else "Ready to run"
	button.text = "Запустить motion.cpp" if ru else "Start motion.cpp"


func _toggle() -> void:
	error = ""
	if armed:
		host.stop()
		_stopped()
		return
	armed = true
	button.text = "Остановить" if ru else "Stop"
	status = "Сборка…" if ru else "Compiling…"
	pending = 0
	host.start_source(SOURCE, "0 0.01", _decode)


func _decode(text: String) -> Variant:
	if not text.is_valid_float():
		return null
	var number := text.to_float()
	return number if is_finite(number) else null


func _advance(value: float) -> void:
	angle = value


func _activated() -> void:
	builds += 1
	error = ""
	status = ("Сборка %d" if ru else "Build %d") % builds


func _failed(stage: String, detail: String) -> void:
	if host.child_pid() == 0:
		if stage in ["Compile", "Watch", "Probe"]:
			status = "Ожидание правок" if ru else "Watching"
		else:
			host.stop()
			_stopped()
	error = ("%s · %s" % [stage, Runtime.summary(detail)]).left(150)


func _process(delta: float) -> void:
	host.poll()
	if armed and builds:
		pending = minf(pending + delta, 0.1)
		if host.available() and host.submit("%.12f %.9f" % [angle, pending]):
			pending = 0
	button.position = Vector2((canvas.size.x - button.size.x) / 2, canvas.size.y - 77)
	canvas.queue_redraw()


func _label(y: float, text: String, px: int, color: Color) -> void:
	canvas.draw_multiline_string(
		ThemeDB.fallback_font,
		Vector2(18, y),
		text,
		HORIZONTAL_ALIGNMENT_CENTER,
		canvas.size.x - 36,
		px,
		3,
		color
	)


func _draw_demo() -> void:
	var size := canvas.size
	var mid := Vector2(size.x / 2, size.y * 0.45)
	var radius := clampf(minf(size.x * 0.26, (size.y - 300) * 0.40), 24, 176)
	var center := mid + Vector2.from_angle(angle) * radius
	canvas.draw_rect(Rect2(Vector2.ZERO, size), Color("09151e"))
	_label(39, "FTLC LIVE    /    C++", 16, MINT)
	_label(78, "Измени скорость на ходу" if ru else "Change speed in play", 26, PAPER)
	canvas.draw_arc(mid, radius, 0, TAU, 180, Color("365263"), 2, true)
	for i in 36:
		var n := Vector2.from_angle(TAU * i / 36)
		canvas.draw_line(
			mid + n * (radius + 6),
			mid + n * (radius + (14 if i % 3 == 0 else 9)),
			FAINT if i % 3 == 0 else Color("385567"),
			1.3,
			true
		)
	canvas.draw_circle(center, 16, Color("60e1c52c"), true, -1, true)
	canvas.draw_circle(center, 8, MINT, true, -1, true)
	_label(mid.y + 5, status, 16, PAPER)
	var tip := (
		"В строке Speed замени 2.0 на -3.0 и сохрани motion.cpp."
		if ru
		else "Change 2.0 to -3.0 on the Speed line and save motion.cpp."
	)
	if not armed:
		tip = (
			"Вкладка FTLC Live — для 3D. Эта кнопка запустит локальный C++."
			if ru
			else "Use the FTLC Live tab for 3D. This button runs local C++."
		)
	_label(
		size.y - 142, error if error != "" else tip, 16, Color("ffb697") if error != "" else PAPER
	)
	if error == "":
		_label(size.y - 110, SOURCE, 14, FAINT)
