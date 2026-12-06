extends Node3D

const PATH_PATTERN := "^(/items/nugget\\.png|/cfg/items/files/[a-f0-9]{64}\\.png)$"
var valid_path := RegEx.create_from_string(PATH_PATTERN)
var textures := {}
var pending := {}
var retry_at := {}
var ground := {}
var ground_materials := {}
var mouths := {}
var origin := ""

func texture_for(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if textures.has(path):
		return textures[path]
	if pending.size() < 8 and not pending.has(path) and Time.get_ticks_msec() >= int(retry_at.get(path, 0)) and valid_path.search(path) != null:
		var request := HTTPRequest.new()
		request.max_redirects = 0
		request.timeout = 8.0
		request.body_size_limit = 2 * 1024 * 1024
		add_child(request)
		pending[path] = request
		request.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			var texture: Texture2D
			if result == HTTPRequest.RESULT_SUCCESS and code == 200:
				var image := Image.new()
				if image.load_png_from_buffer(body) == OK and image.get_width() <= 2048 and image.get_height() <= 2048:
					var longest := maxi(image.get_width(), image.get_height())
					if longest > 256:
						var size := Vector2(image.get_size()) * (256.0 / longest)
						image.resize(maxi(1, roundi(size.x)), maxi(1, roundi(size.y)), Image.INTERPOLATE_LANCZOS)
					texture = ImageTexture.create_from_image(image)
			if texture:
				textures[path] = texture
				retry_at.erase(path)
			else:
				retry_at[path] = Time.get_ticks_msec() + 15000
			pending.erase(path)
			request.queue_free())
		if request.request(origin + path) != OK:
			retry_at[path] = Time.get_ticks_msec() + 15000
			pending.erase(path)
			request.queue_free()
	return null

func sync(rows: Array, actors: Array, definitions: Dictionary, room: CanvasLayer) -> void:
	var present := {}
	for row: Dictionary in rows:
		var id := str(row.id)
		var point := Vector2(float(row.x), float(row.y))
		if not room.terrain.supports(point):
			continue
		present[id] = true
		if not ground.has(id):
			var sprite := _sprite()
			add_child(sprite)
			sprite.position = surface_position(room.terrain, point) + Vector3.UP * 0.15
			ground[id] = sprite
		_set_texture(ground[id], definitions, str(row.itemId), 0.29)
		var item: Sprite3D = ground[id]
		if item.texture:
			item.material_override = _ground_material(item.texture)
	_remove_missing(ground, present)

	present.clear()
	for actor: Dictionary in actors:
		var id := str(actor.id)
		if not actor.get("mouth") is Dictionary:
			continue
		var model: Node3D = room.player.cat_visual if id == room.own_id else null
		if model == null and room.peers.has(id):
			model = room.peers[id].get_node_or_null("CatModel")
		if not is_instance_valid(model):
			continue
		present[id] = true
		if not mouths.has(id) or not is_instance_valid(mouths[id]):
			var sprite := _sprite()
			model.add_child(sprite)
			sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			mouths[id] = sprite
		_set_texture(mouths[id], definitions, str(actor.mouth.itemId), 0.11)
	_remove_missing(mouths, present)

func surface_position(terrain: Node3D, point: Vector2) -> Vector3:
	var position: Vector3 = terrain.position_at(point)
	if terrain.depth_at(point) > 0:
		position.y = maxf(position.y, terrain.water_height(point))
	return position

func _sprite() -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.shaded = true
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.alpha_scissor_threshold = 0.12
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sprite

func _set_texture(sprite: Sprite3D, definitions: Dictionary, id: String, size: float) -> void:
	var texture := texture_for(str(definitions.get(id, {}).get("sprite", "")))
	if texture != sprite.texture:
		sprite.texture = texture
		if texture:
			sprite.pixel_size = size / maxf(texture.get_width(), texture.get_height())

func _ground_material(texture: Texture2D) -> StandardMaterial3D:
	if not ground_materials.has(texture):
		var material := StandardMaterial3D.new()
		material.albedo_texture = texture
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.12
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.emission_enabled = true
		material.emission_texture = texture
		material.emission_energy_multiplier = 0.38
		ground_materials[texture] = material
	return ground_materials[texture]

func _remove_missing(sprites: Dictionary, present: Dictionary) -> void:
	for id in sprites.keys():
		if not present.has(id):
			if is_instance_valid(sprites[id]):
				sprites[id].queue_free()
			sprites.erase(id)

func _process(delta: float) -> void:
	for sprite: Sprite3D in ground.values():
		sprite.rotate_y(delta * 1.35)
	for sprite in mouths.values():
		if is_instance_valid(sprite):
			var model: Node3D = sprite.get_parent()
			sprite.global_position = model.mouth_point() if model.has_method("mouth_point") else model.to_global(Vector3(0.0, 0.34, -0.3))

func clear() -> void:
	_remove_missing(ground, {})
	_remove_missing(mouths, {})
