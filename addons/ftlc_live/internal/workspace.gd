@tool
extends VBoxContainer

const Session := preload("session.gd")
const Stage := preload("stage.gd")
const EXAMPLE := "res://addons/ftlc_live/examples/beacon.cpp"

var session := Session.new()
var preview := Stage.new()
var source := ""
var compiler := ""
var start_button: Button
var rebuild_button: Button
var mirror: CheckButton
var output := TextEdit.new()
var controls := {}
var _source_button: Button
var _compiler_button: Button
var _fit: Button
var _status := Label.new()
var _timing := Label.new()
var _body := HSplitContainer.new()
var _params := VBoxContainer.new()
var _side := VBoxContainer.new()
var _intro := CenterContainer.new()
var _intro_title := Label.new()
var _intro_text := Label.new()
var _hint := Label.new()
var _source_dialog: EditorFileDialog
var _compiler_dialog: EditorFileDialog
var _overrides := {}
var _definitions := {}
var _last_file := ""
var _has_result := false
var _last_text := ""
var _has_error := false
var _scale := 1.0
var _ru := false


func initialize() -> void:
	name = "LiveWorkspace"
	_scale = EditorInterface.get_editor_scale()
	var settings := EditorInterface.get_editor_settings()
	_ru = str(settings.get_setting("interface/editor/editor_language")).begins_with("ru")
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var saved: String = settings.get_project_metadata("ftlc_live", "source", "")
	source = ProjectSettings.globalize_path(saved if FileAccess.file_exists(saved) else EXAMPLE)
	compiler = settings.get_project_metadata("ftlc_live", "compiler", "")
	if not FileAccess.file_exists(compiler):
		compiler = Session.find_compiler()
	_build_toolbar()
	_build_view()
	_build_footer()
	_show_source()
	on_scene_changed(EditorInterface.get_edited_scene_root())
	session.status_changed.connect(_on_phase)
	session.completed.connect(_on_success)
	session.failed.connect(_on_error)
	resized.connect(_layout)
	_on_phase(Session.Phase.STOPPED)
	_layout()


func _t(english: String, russian: String) -> String:
	return russian if _ru else english


func _button(parent: Control, label: String, icon_name: String, tip: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.tooltip_text = tip
	button.accessibility_name = tip
	button.custom_minimum_size.y = 30 * _scale
	button.focus_mode = Control.FOCUS_ALL
	if has_theme_icon(icon_name, &"EditorIcons"):
		button.icon = get_theme_icon(icon_name, &"EditorIcons")
	elif label.is_empty():
		button.text = tip
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _build_toolbar() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	_source_dialog = _file_dialog(_t("Choose C++ source", "Выбрать файл C++"))
	_source_dialog.add_filter("*.cpp,*.cc,*.cxx", "C++")
	_source_dialog.file_selected.connect(select_source)
	_compiler_dialog = _file_dialog(_t("Choose the FTLC executable", "Выбрать исполняемый файл FTLC"))
	_compiler_dialog.show_hidden_files = true
	_compiler_dialog.file_selected.connect(select_compiler)
	_source_button = _button(bar, "", "Folder", _source_dialog.title, _choose_source)
	_source_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_source_button.size_flags_horizontal = SIZE_EXPAND_FILL
	_source_button.clip_text = true
	_source_button.custom_minimum_size.x = 65 * _scale
	_button(bar, "", "Filesystem", _t("Reveal source in file manager", "Показать файл в папке"),
			func(): OS.shell_show_in_file_manager(source))
	_compiler_button = _button(bar, "FTLC", "Tools", _compiler_dialog.title, _choose_compiler)
	rebuild_button = _button(bar, "", "Reload", _t("Rebuild now", "Пересобрать сейчас"), session.rebuild)
	start_button = _button(bar, "", "Play", _t("Start or stop watching", "Запустить или остановить просмотр"), _toggle)
	start_button.custom_minimum_size.x = 94 * _scale


func _build_view() -> void:
	_body.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(_body)
	var surface := PanelContainer.new()
	surface.size_flags_horizontal = SIZE_EXPAND_FILL
	surface.size_flags_stretch_ratio = 3.0
	surface.custom_minimum_size = Vector2(120, 120) * _scale
	_body.add_child(surface)
	surface.add_child(preview)
	preview.initialize()
	preview.visible = false
	surface.add_child(_intro)
	var copy := VBoxContainer.new()
	copy.custom_minimum_size.x = 180 * _scale
	copy.add_theme_constant_override("separation", 10 * _scale)
	_intro.add_child(copy)
	_intro_title.add_theme_font_size_override("font_size", roundi(19 * _scale))
	_intro_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy.add_child(_intro_title)
	_intro_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro_text.custom_minimum_size.x = 245 * _scale
	copy.add_child(_intro_text)
	_side.custom_minimum_size.x = 162 * _scale
	_side.size_flags_horizontal = SIZE_EXPAND_FILL
	_side.visible = false
	_body.add_child(_side)
	var bar := HBoxContainer.new()
	_side.add_child(bar)
	var title := Label.new()
	title.text = _t("Parameters", "Параметры")
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(title)
	_button(bar, "", "Reload", _t("Restore C++ defaults", "Вернуть значения из C++"), _reset_controls)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_side.add_child(scroll)
	_params.size_flags_horizontal = SIZE_EXPAND_FILL
	_params.add_theme_constant_override("separation", roundi(10 * _scale))
	scroll.add_child(_params)


func _build_footer() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.custom_minimum_size.x = 52 * _scale
	bar.add_child(_status)
	bar.add_child(_timing)
	mirror = CheckButton.new()
	mirror.text = _t("In scene", "В сцене")
	mirror.tooltip_text = _t("Temporary overlay in the current Node3D scene. Never saved.",
			"Временный слой в открытой сцене Node3D. В файл сцены не попадёт.")
	mirror.toggled.connect(preview.mirror_into_scene)
	bar.add_child(mirror)
	_fit = _button(bar, "", "CenterView", _t("Frame all (F)", "Вписать в окно (F)"), preview.reset_view)
	_fit.disabled = true
	_hint.text = _t("Drag to orbit  ·  Right drag to pan  ·  Scroll to zoom  ·  F to frame",
			"Мышь — поворот   ·   Правая кнопка — сдвиг   ·   Колесо — масштаб   ·   F — вписать")
	_hint.clip_text = true
	_hint.visible = false
	add_child(_hint)
	output.editable = false
	output.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	output.scroll_fit_content_height = false
	output.accessibility_name = _t("Build and program output", "Вывод компилятора и программы")
	output.custom_minimum_size.y = 70 * _scale
	output.placeholder_text = _t("Compiler diagnostics and stdout", "Здесь появятся сообщения компилятора и программы")
	add_child(output)


func _layout() -> void:
	_compiler_button.text = "FTLC" if size.x >= 490 * _scale else ""
	_hint.visible = preview.visible and size.x >= 500 * _scale and size.y >= 400 * _scale
	_intro_text.custom_minimum_size.x = clampf(size.x - 64 * _scale, 175 * _scale, 380 * _scale)
	_intro_title.visible = size.y > 335 * _scale
	_timing.visible = not _has_error and size.x >= 400 * _scale


func _file_dialog(caption: String) -> EditorFileDialog:
	var dialog := EditorFileDialog.new()
	dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.title = caption
	add_child(dialog)
	return dialog


func _choose_source() -> void:
	_source_dialog.current_path = source
	_source_dialog.popup_file_dialog()


func _choose_compiler() -> void:
	if not compiler.is_empty():
		_compiler_dialog.current_path = compiler
	_compiler_dialog.popup_file_dialog()


func select_source(path: String) -> void:
	stop()
	source = ProjectSettings.globalize_path(path)
	EditorInterface.get_editor_settings().set_project_metadata("ftlc_live", "source", ProjectSettings.localize_path(source))
	_last_file = ""
	_has_result = false
	_last_text = ""
	preview.clear()
	preview.hide()
	_intro.show()
	_body.show()
	output.size_flags_vertical = SIZE_FILL
	output.custom_minimum_size.y = 70 * _scale
	_timing.text = ""
	_fit.disabled = true
	output.text = ""
	_set_controls({})
	_show_source()
	_layout()


func select_compiler(path: String) -> void:
	stop()
	compiler = path
	EditorInterface.get_editor_settings().set_project_metadata("ftlc_live", "compiler", compiler)
	_show_source()


func _show_source() -> void:
	_source_button.text = source.get_file()
	_source_button.tooltip_text = _source_dialog.title + "\n" + source
	_compiler_button.tooltip_text = _compiler_dialog.title + "\n" + compiler
	_intro_title.text = _t("Live C++ preview", "Предпросмотр C++")
	_intro_text.text = _t("Choose a trusted file and press Start. Save it in your editor to refresh the result.",
			"Нажми «Старт», если доверяешь коду.\nСохрани файл, чтобы увидеть изменения.")
	if compiler.is_empty():
		_intro_text.text = _t("Select the FTLC executable with the tools button, then press Start.",
			"Укажи путь к FTLC кнопкой с инструментами, затем нажми «Старт».")


func _toggle() -> void:
	if session.phase == Session.Phase.STOPPED:
		if compiler.is_empty():
			_choose_compiler()
			return
		_overrides.clear()
		session.start(source, compiler)
	else:
		stop()


func stop() -> void:
	mirror.button_pressed = false
	preview.mirror_into_scene(false)
	session.stop()


func shutdown() -> void:
	stop()
	preview.clear()


func on_scene_changed(root: Node) -> void:
	mirror.button_pressed = false
	preview.mirror_into_scene(false)
	mirror.disabled = not (root is Node3D and preview.visible and session.phase != Session.Phase.STOPPED)


func _on_phase(value: int) -> void:
	var active := value != Session.Phase.STOPPED
	if not active:
		_has_error = false
		_timing.text = ""
	var text := _t("Start", "Старт")
	if active:
		text = _t("Stop", "Стоп")
	start_button.text = text
	start_button.icon = get_theme_icon("Stop" if active else "Play", &"EditorIcons")
	start_button.tooltip_text = _t("Stop watching and cancel any running process", "Остановить слежение и текущий процесс") if active else _t("Compile and run this trusted C++ program on save", "Компилировать и запускать доверенную программу C++ после сохранения")
	start_button.accessibility_name = text
	rebuild_button.disabled = not active
	mirror.disabled = not (active and preview.visible and EditorInterface.get_edited_scene_root() is Node3D)
	for slider in controls.values():
		slider.editable = active
	match value:
		Session.Phase.STOPPED: _set_status(_t("Stopped", "Остановлено"))
		Session.Phase.PENDING: _set_status(_t("Changed", "Изменено"))
		Session.Phase.COMPILING: _set_status(_t("Compiling…", "Компиляция…"))
		Session.Phase.RUNNING: _set_status(_t("Running…", "Запуск…"))
		Session.Phase.WATCHING: _set_status(_t("Watching", "Слежение"))


func _set_status(message: String, color_name := "") -> void:
	_status.text = message
	_status.tooltip_text = message
	if color_name.is_empty():
		_status.remove_theme_color_override("font_color")
	else:
		_status.add_theme_color_override("font_color", get_theme_color(color_name, &"Editor"))


func _on_success(frame: Dictionary, elapsed_ms: int, built: bool) -> void:
	var started := Time.get_ticks_usec()
	var is_scene: bool = frame.geometry
	if is_scene:
		preview.present(frame, _last_file != source)
	else:
		preview.clear()
		mirror.button_pressed = false
	preview.visible = is_scene
	_intro.visible = false
	_body.visible = is_scene
	_fit.disabled = not is_scene
	mirror.disabled = not (is_scene and EditorInterface.get_edited_scene_root() is Node3D)
	_last_file = source
	_has_result = true
	_set_controls(frame.controls)
	output.size_flags_vertical = SIZE_FILL if is_scene else SIZE_EXPAND_FILL
	output.custom_minimum_size.y = 70 * _scale
	_last_text = frame.text
	output.text = ("%s\n%s" % [_limit_text(frame.text), _concise(frame.diagnostics)]).strip_edges()
	output.tooltip_text = ""
	output.scroll_vertical = 0
	_has_error = false
	var message := _t("Live", "Готово")
	if is_scene:
		message += "  ·  " + (_t("%d shapes", "Объектов — %d") % frame.count)
	_set_status(message, "success_color")
	_layout()
	var apply_ms := (Time.get_ticks_usec() - started) / 1000.0
	_timing.text = ("" if built else "↻ ") + str(elapsed_ms + roundi(apply_ms)) + _t(" ms", " мс")
	var run_label := _t("Build, run and validate", "Сборка, запуск и проверка") if built else _t("Run and validate", "Запуск и проверка")
	_timing.tooltip_text = "%s  %d%s\n%s  %.1f%s" % [run_label, elapsed_ms, _t(" ms", " мс"),
			_t("Apply in editor", "Обновление в редакторе"), apply_ms, _t(" ms", " мс")]
	if built and session.reused_program:
		_timing.tooltip_text += "\n" + _t("Reused an identical executable", "Повторный запуск идентичной сборки")
	if built and session.run_timing.first_us >= 0:
		_timing.tooltip_text += "\n" + _t("Run to first output  %.1f ms", "От запуска до первого вывода  %.1f мс") % (session.run_timing.first_us / 1000.0)


func _on_error(stage: String, detail: String) -> void:
	_has_error = true
	_timing.visible = false
	var info := _t("Error", "Ошибка")
	if _has_result:
		info += _t(" · Last valid result", " · Предыдущая версия")
	_set_status(info, "error_color")
	output.custom_minimum_size.y = 116 * _scale
	var diagnostic := _concise(detail)
	if diagnostic.begins_with("Exit ") and "\n" in diagnostic.strip_edges():
		diagnostic = diagnostic.substr(diagnostic.find("\n") + 1).strip_edges()
	output.text = diagnostic
	output.tooltip_text = stage
	if not preview.visible and not _last_text.is_empty():
		output.text += "\n\n" + _t("Last valid output", "Последний вывод") + "\n" + _limit_text(_last_text)
	output.scroll_vertical = 0


func _limit_text(message: String) -> String:
	if message.length() > 32768:
		return message.left(32768) + "\n" + _t("… output truncated", "… вывод сокращён")
	return message


func _concise(detail: String) -> String:
	return _limit_text(detail).replace(source, source.get_file()).replace(source.get_base_dir() + "/", "").replace(
			ProjectSettings.globalize_path(Session.INCLUDE_DIR) + "/", "")


func _reset_controls() -> void:
	_overrides.clear()
	session.set_parameters({})


func _set_controls(definitions: Dictionary) -> void:
	_side.visible = not definitions.is_empty()
	if _definitions.keys() != definitions.keys():
		for child in _params.get_children():
			child.free()
		controls.clear()
		for key in definitions:
			var row := VBoxContainer.new()
			_params.add_child(row)
			var caption := Label.new()
			caption.clip_text = true
			row.add_child(caption)
			var slider := HSlider.new()
			slider.accessibility_name = key.replace("_", " ")
			slider.custom_minimum_size.y = 23 * _scale
			row.add_child(slider)
			controls[key] = slider
			slider.value_changed.connect(_change.bind(key))
	_definitions = definitions.duplicate(true)
	for key in definitions:
		var spec: PackedFloat64Array = definitions[key]
		var slider: HSlider = controls[key]
		slider.set_block_signals(true)
		slider.min_value = spec[1]
		slider.max_value = spec[2]
		slider.step = spec[3]
		slider.value = spec[0]
		slider.set_block_signals(false)
		_caption(key, slider.value)
	for key in _overrides.keys():
		if not controls.has(key):
			_overrides.erase(key)


func _change(value: float, key: String) -> void:
	_caption(key, value)
	_overrides[key] = value
	session.set_parameters(_overrides)


func _caption(key: String, value: float) -> void:
	var slider: HSlider = controls[key]
	var label: Label = slider.get_parent().get_child(0)
	var shown := str(int(value)) if value == floor(value) else String.num(value, 4)
	label.text = "%s   %s" % [key.replace("_", " "), shown]
	label.tooltip_text = label.text
