extends SceneTree

const Updates := preload("res://updates.gd")

func _initialize() -> void:
	var archive := OS.get_environment("WANDERPAWS_MAC_ARCHIVE")
	var destination := OS.get_environment("WANDERPAWS_MAC_INSTALL")
	if archive.is_empty() or destination.is_empty():
		printerr("Missing macOS installation fixtures")
		quit(1)
		return
	var digest := FileAccess.get_sha256(archive)
	var bad := Updates.unpack_mac_verified(archive, "invalid", destination)
	var installed := Updates.unpack_mac_verified(archive, digest, destination)
	if bad.is_empty() or not installed.is_empty():
		printerr("macOS installation verification failed: ", bad, " / ", installed)
		quit(1)
		return
	print("Verified and installed the universal macOS game bundle.")
	quit()
