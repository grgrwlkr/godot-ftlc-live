@tool
extends EditorPlugin

const Workspace := preload("internal/workspace.gd")
var dock: EditorDock
var workspace: Workspace


func _enter_tree() -> void:
	dock = EditorDock.new()
	dock.name = "FTLCLive"
	dock.title = "FTLC Live"
	dock.layout_key = "FTLCLive"
	dock.icon_name = &"Terminal"
	dock.default_slot = EditorDock.DOCK_SLOT_MAIN_SCREEN
	dock.available_layouts = EditorDock.DOCK_LAYOUT_MAIN_SCREEN | EditorDock.DOCK_LAYOUT_FLOATING
	workspace = Workspace.new()
	dock.add_child(workspace)
	add_dock(dock)
	workspace.initialize()
	scene_changed.connect(workspace.on_scene_changed)
	dock.closed.connect(workspace.stop)
	add_to_group(&"ftlc_live_editor")


func _process(_delta: float) -> void:
	if is_instance_valid(workspace):
		workspace.session.tick()


func _exit_tree() -> void:
	remove_from_group(&"ftlc_live_editor")
	if is_instance_valid(workspace):
		workspace.shutdown()
	if is_instance_valid(dock):
		remove_dock(dock)
		dock.queue_free()
	workspace = null
	dock = null
