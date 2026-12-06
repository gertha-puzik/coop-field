extends RefCounted

static func reconstruct(package: String, base_path: String, limit: int) -> PackedByteArray:
	var archive := ZIPReader.new()
	if archive.open(package) != OK:
		return PackedByteArray()
	var manifest: Variant = JSON.parse_string(archive.read_file("manifest.json").get_string_from_utf8())
	var literals := archive.read_file("literal.bin")
	archive.close()
	if not manifest is Dictionary or not manifest.get("edits") is Array:
		return PackedByteArray()
	var size := int(manifest.get("size", 0))
	if size <= 0 or size > limit:
		return PackedByteArray()
	if FileAccess.get_sha256(base_path) != manifest.get("base_sha256", ""):
		return PackedByteArray()
	var base := FileAccess.get_file_as_bytes(base_path)
	var binary := PackedByteArray()
	for edit in manifest.edits:
		if not edit is Array or edit.size() != 3 or edit[0] not in ["base", "literal"]:
			return PackedByteArray()
		var source := base if edit[0] == "base" else literals
		var offset := int(edit[1])
		var length := int(edit[2])
		if offset < 0 or length <= 0 or offset > source.size() - length or length > size - binary.size():
			return PackedByteArray()
		binary.append_array(source.slice(offset, offset + length))
	if binary.size() != size:
		return PackedByteArray()
	var checksum := HashingContext.new()
	checksum.start(HashingContext.HASH_SHA256)
	checksum.update(binary)
	return binary if checksum.finish().hex_encode() == manifest.get("target_sha256", "") else PackedByteArray()
