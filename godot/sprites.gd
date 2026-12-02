extends Node

var _textures: Dictionary = {}
var _pending: Dictionary = {}

func show_sprite(origin: String, id: String, sprite: Sprite3D, fallback: MeshInstance3D) -> void:
	if not RegEx.create_from_string("^[a-z0-9-]{1,64}$").search(id):
		return
	sprite.set_meta("sprite_key", id)
	load_texture(origin, ["/sprites/" + id + ".png", "/sprites/file/" + id + ".png"], sprite,
		func(texture: Texture2D, target: Sprite3D) -> void:
			if target.get_meta("sprite_key", "") != id:
				return
			target.texture = texture
			target.pixel_size = 0.95 * float(target.get_meta("size", 1.0)) / float(texture.get_height())
			target.offset.y = texture.get_height() * 0.5
			target.show()
			fallback.hide()
	)

func load_texture(origin: String, paths: Array[String], target: Sprite3D, apply: Callable) -> void:
	if origin.is_empty() or paths.is_empty():
		return
	var key := origin + "|".join(paths)
	if _textures.has(key):
		apply.call(_textures[key], target)
		return
	if _pending.has(key):
		_pending[key].append([weakref(target), apply])
		return
	_pending[key] = [[weakref(target), apply]]
	_download(origin, paths, key, 0)

func _download(origin: String, paths: Array[String], key: String, index: int) -> void:
	if index >= paths.size():
		_pending.erase(key)
		return
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 8
	request.body_size_limit = 4 * 1024 * 1024
	add_child(request)
	request.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			request.queue_free()
			var image := Image.new()
			if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() >= 8 \
				and body[0] == 137 and body[1] == 80 and body[2] == 78 and body[3] == 71 \
				and image.load_png_from_buffer(body) == OK:
				var texture := ImageTexture.create_from_image(image)
				_textures[key] = texture
				var recipients: Array = _pending[key]
				_pending.erase(key)
				for recipient in recipients:
					var target: Sprite3D = recipient[0].get_ref()
					if is_instance_valid(target) and target.is_inside_tree():
						recipient[1].call(texture, target)
			else:
				_download(origin, paths, key, index + 1)
	)
	if request.request(origin + paths[index]) != OK:
		request.queue_free()
		_download(origin, paths, key, index + 1)
