@tool
extends SubViewportContainer
## Editor-only orbit camera. Geometry can be mirrored into the current 3D scene.

const Geometry := preload("geometry.gd")

var viewport := SubViewport.new()
var _camera := Camera3D.new()
var _subject: Node3D
var _overlay: Node3D
var _bounds := AABB()
var _center := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _zoom := 1.0
var _armed := false
var _fit_span := Vector2.ONE
var _auto_frame := true


func initialize() -> void:
	stretch = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#192937")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d4e2fc")
	environment.ambient_light_energy = 0.45
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.95
	world.environment = environment
	viewport.add_child(world)
	_light(Vector3(-43, -36, 0), Color("#ffeedb"), 0.59, true)
	_light(Vector3(-28, 146, 0), Color("#bde0ff"), 0.25, false)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport.add_child(_camera)
	_camera.current = true
	resized.connect(_position_camera)
	reset_view()


func _light(degrees: Vector3, color: Color, energy: float, shadows: bool) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = degrees
	light.light_color = color
	light.light_energy = energy
	light.shadow_enabled = shadows
	light.directional_shadow_max_distance = 120.0
	viewport.add_child(light)


func present(frame: Dictionary, reset: bool) -> void:
	var next := Geometry.build_frame(frame)
	var initial := not is_instance_valid(_subject)
	_clear_subject()
	_subject = next
	_bounds = _subject.get_meta("preview_bounds")
	viewport.add_child(_subject)
	if initial or reset or _auto_frame:
		reset_view()
	else:
		_position_camera()
	mirror_into_scene(_armed)


func clear() -> void:
	_clear_subject()
	_bounds = AABB()


func _clear_subject() -> void:
	_clear_overlay()
	if is_instance_valid(_subject):
		_subject.free()
	_subject = null


func mirror_into_scene(enabled: bool) -> void:
	_armed = enabled
	_clear_overlay()
	if not enabled or not is_instance_valid(_subject):
		return
	var root := EditorInterface.get_edited_scene_root()
	if root is Node3D:
		_overlay = _subject.duplicate(0) as Node3D
		# Internal and ownerless: the overlay neither appears in the tree nor serializes.
		root.add_child(_overlay, false, Node.INTERNAL_MODE_BACK)


func _clear_overlay() -> void:
	if is_instance_valid(_overlay):
		_overlay.free()
	_overlay = null


func _exit_tree() -> void:
	_clear_overlay()


func reset_view() -> void:
	_yaw = deg_to_rad(30.0)
	_pitch = deg_to_rad(24.0)
	_center = _bounds.get_center()
	_zoom = 1.0
	_auto_frame = true
	_fit_span = Vector2.ONE * maxf(1.0, _bounds.size.length())
	if is_instance_valid(_subject) and _subject.has_meta("fit_span") and _subject.get_child_count() > 0:
		_fit_span = _subject.get_meta("fit_span")
		_center = _subject.get_meta("fit_center")
		_position_camera()
		return
	_position_camera()
	if is_instance_valid(_subject) and _subject.get_child_count() > 0:
		var rect := _projected_bounds()
		_fit_span = rect.size
		var middle := rect.get_center()
		_center += _camera.basis * Vector3(middle.x, middle.y, 0)
		_position_camera()


# Use the actual primitive silhouettes. The eight corners of a single world
# AABB waste most of the view around a tall building on a wide circular base.
func _projected_bounds() -> Rect2:
	var rect := Rect2()
	var first := true
	var to_screen := _camera.basis.inverse()
	for batch in _subject.get_children():
		var data: MultiMesh = batch.multimesh
		var mesh := data.mesh
		for i in data.instance_count:
			var item := data.get_instance_transform(i)
			var center := to_screen * (item.origin - _center)
			var basis := to_screen * item.basis
			var p := Vector2(center.x, center.y)
			if first:
				rect = Rect2(p, Vector2.ZERO)
				first = false
			if mesh is CylinderMesh:
				var width := Vector2(Vector2(basis.x.x, basis.z.x).length(), Vector2(basis.x.y, basis.z.y).length())
				var delta := Vector2(basis.y.x, basis.y.y) * 0.5
				rect = rect.expand(p - delta - width * mesh.bottom_radius).expand(p - delta + width * mesh.bottom_radius)
				rect = rect.expand(p + delta - width * mesh.top_radius).expand(p + delta + width * mesh.top_radius)
			elif mesh is SphereMesh:
				var extent := Vector2.ONE * basis.x.length()
				rect = rect.expand(p - extent).expand(p + extent)
			elif mesh is BoxMesh:
				var extent := (basis.x.abs() + basis.y.abs() + basis.z.abs()) * 0.5
				var half := Vector2(extent.x, extent.y)
				rect = rect.expand(p - half).expand(p + half)
			else:
				rect = rect.expand(p).expand(p + Vector2(basis.x.x, basis.x.y)).expand(p + Vector2(basis.y.x, basis.y.y))
	return rect


func _position_camera() -> void:
	if not _camera.is_inside_tree():
		return
	var span := maxf(_bounds.size.length(), 1.0)
	var aspect := maxf(size.x, 1.0) / maxf(size.y, 1.0)
	var offset := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch))
	_camera.far = span * 6.0
	_camera.near = maxf(0.001, span * 0.001)
	_camera.position = _center + offset * span * 2.0
	_camera.look_at(_center)
	_camera.size = maxf(0.01, maxf(_fit_span.y, _fit_span.x / aspect) * 1.15 * _zoom)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_auto_frame = false
		grab_focus()
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom *= 0.89
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom /= 0.89
		elif event.double_click:
			reset_view()
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_auto_frame = false
			_yaw -= event.relative.x * 0.009
			_pitch += event.relative.y * 0.009
		elif event.button_mask & (MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT):
			_auto_frame = false
			var scale_per_pixel := _camera.size / maxf(size.y, 1.0)
			_center += _camera.basis * Vector3(-event.relative.x, event.relative.y, 0) * scale_per_pixel
		else:
			return
	elif event is InputEventMagnifyGesture:
		_auto_frame = false
		_zoom /= maxf(event.factor, 0.01)
	elif event is InputEventKey and event.pressed:
		_auto_frame = false
		match event.keycode:
			KEY_F: reset_view()
			KEY_LEFT: _yaw -= 0.15
			KEY_RIGHT: _yaw += 0.15
			KEY_UP: _pitch += 0.15
			KEY_DOWN: _pitch -= 0.15
			KEY_EQUAL, KEY_PLUS: _zoom *= 0.89
			KEY_MINUS: _zoom /= 0.89
			_: return
	else:
		return
	_pitch = clampf(_pitch, -1.48, 1.48)
	_zoom = clampf(_zoom, 0.03, 24.0)
	_position_camera()
	accept_event()
