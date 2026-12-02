extends Node

var _textures: Dictionary = {}
var _pending: Dictionary = {}

func show_sprite(origin: String, id: String, sprite: Sprite3D, fallback: MeshInstance3D) -> void:
	if not RegEx.create_from_string("^[a-z0-9-]{1,64}$").search(id):
		return
	var key := origin + "|" + id
	sprite.set_meta("sprite_key", key)
	if _textures.has(key):
		_apply(sprite, fallback, _textures[key])
		return
	if _pending.has(key):
		_pending[key].append([weakref(sprite), weakref(fallback)])
		return
	_pending[key] = [[weakref(sprite), weakref(fallback)]]
	_download(origin, id, key, false)

func _download(origin: String, id: String, key: String, custom: bool) -> void:
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 8
	request.body_size_limit = 2 * 1024 * 1024
	add_child(request)
	request.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			request.queue_free()
			if result == HTTPRequest.RESULT_SUCCESS and code == 404 and not custom:
				_download(origin, id, key, true)
				return
			if result == HTTPRequest.RESULT_SUCCESS and code == 200:
				var image := Image.new()
				if image.load_png_from_buffer(body) == OK:
					var texture := ImageTexture.create_from_image(image)
					_textures[key] = texture
					for target: Array in _pending[key]:
						var sprite: Sprite3D = target[0].get_ref()
						var fallback: MeshInstance3D = target[1].get_ref()
						if sprite and fallback and sprite.get_meta("sprite_key", "") == key:
							_apply(sprite, fallback, texture)
			_pending.erase(key)
	)
	var prefix := "/sprites/file/" if custom else "/sprites/"
	if request.request(origin + prefix + id + ".png") != OK:
		request.queue_free()
		_pending.erase(key)

func _apply(sprite: Sprite3D, fallback: MeshInstance3D, texture: Texture2D) -> void:
	sprite.texture = texture
	sprite.pixel_size = 0.8 / float(texture.get_height())
	sprite.position.y = 0.4
	sprite.show()
	fallback.hide()
