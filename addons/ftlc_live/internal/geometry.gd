@tool
extends RefCounted
## Build off-tree first. Repeated geometry shares GPU resources and draw calls.

const Protocol := preload("protocol.gd")
const TINTED_GLOW := preload("tinted_glow.gdshader")


static func build_frame(frame: Dictionary) -> Node3D:
	if not frame.has("batches"):
		return build(frame.shapes)
	var group := Node3D.new()
	group.name = "FTLCLivePreview"
	group.set_meta("preview_bounds", frame.bounds)
	group.set_meta("shape_count", frame.count)
	group.set_meta("fit_center", frame.center)
	group.set_meta("fit_span", frame.span)
	var meshes := {}
	var materials := {}
	for batch in frame.batches:
		var key := [batch.kind, batch.pair]
		if not meshes.has(key):
			meshes[key] = _mesh(batch.kind, batch.pair)
		var paint := [batch.rgb, batch.glow, batch.tinted]
		if not materials.has(paint):
			materials[paint] = _batch_material(batch.rgb, batch.glow, batch.tinted)
		var data := MultiMesh.new()
		data.transform_format = MultiMesh.TRANSFORM_3D
		data.use_colors = batch.tinted
		data.mesh = meshes[key]
		data.instance_count = batch.count
		data.buffer = batch.values
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = data
		instance.material_override = materials[paint]
		group.add_child(instance)
	return group


static func _batch_material(rgb: int, glow: float, tinted: bool) -> Material:
	if tinted and glow > 0:
		# StandardMaterial3D cannot tint emission with an instance color.
		var shader := ShaderMaterial.new()
		shader.shader = TINTED_GLOW
		shader.set_shader_parameter("glow", glow)
		return shader
	var material := _material(rgb, glow)
	material.vertex_color_use_as_albedo = tinted
	material.vertex_color_is_srgb = tinted
	return material


static func build(shapes: Array) -> Node3D:
	var group := Node3D.new()
	group.name = "FTLCLivePreview"
	var batches := {}
	var materials := {}
	var bounds := AABB()
	var first := true
	for shape in shapes:
		var kind: String = shape[0]
		var v: PackedFloat64Array = shape[1]
		var p := Protocol.point(v, 0)
		var transform := Transform3D(Basis.IDENTITY, p)
		var pair := Vector2.ONE
		match kind:
			"box":
				transform.basis = Basis(Vector3.UP, deg_to_rad(v[7])).scaled_local(Protocol.point(v, 3))
			"sphere":
				transform.basis = Basis.from_scale(Vector3.ONE * v[3])
			"cylinder":
				var end := Protocol.point(v, 3)
				var axis := end - p
				var radius := maxf(v[6], v[7])
				pair = Vector2(v[6], v[7]) / radius
				transform.origin = (p + end) * 0.5
				transform.basis = Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(radius, axis.length(), radius))
			"triangle":
				# The unit triangle maps (0,0), (1,0), (0,1) to a, b, c.
				var ab := Protocol.point(v, 3) - p
				var ac := Protocol.point(v, 6) - p
				transform.basis = Basis(ab, ac, ab.cross(ac).normalized())
		var paint := Vector2(int(v[Protocol.COLOR_INDEX[kind]]), v[-1])
		var key := [kind, pair, paint]
		if not batches.has(key):
			if not materials.has(paint):
				materials[paint] = _material(int(paint.x), paint.y)
			var mesh := _mesh(kind, pair)
			batches[key] = {"mesh": mesh, "material": materials[paint], "instances": []}
		var batch: Dictionary = batches[key]
		batch.instances.append(transform)
		var box: AABB = transform * batch.mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	for batch in batches.values():
		var instance := MultiMeshInstance3D.new()
		var data := MultiMesh.new()
		data.transform_format = MultiMesh.TRANSFORM_3D
		data.mesh = batch.mesh
		data.instance_count = batch.instances.size()
		for index in range(data.instance_count):
			data.set_instance_transform(index, batch.instances[index])
		instance.multimesh = data
		instance.material_override = batch.material
		group.add_child(instance)
	group.set_meta("preview_bounds", bounds)
	group.set_meta("shape_count", shapes.size())
	return group


static func _material(rgb: int, glow: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.hex((rgb << 8) | 255)
	material.roughness = 0.78
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow > 0:
		material.emission_enabled = true
		material.emission = material.albedo_color
		material.emission_energy_multiplier = glow
	return material


static func _mesh(kind: String, pair: Vector2) -> Mesh:
	match kind:
		"box":
			return BoxMesh.new()
		"sphere":
			var ball := SphereMesh.new()
			ball.radius = 1.0
			ball.height = 2.0
			ball.radial_segments = 24
			ball.rings = 12
			return ball
		"cylinder":
			var cylinder := CylinderMesh.new()
			cylinder.bottom_radius = pair.x
			cylinder.top_radius = pair.y
			cylinder.height = 1.0
			cylinder.radial_segments = 32
			cylinder.rings = 0
			return cylinder
		_:
			var triangle := ArrayMesh.new()
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
			arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
			triangle.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			return triangle
