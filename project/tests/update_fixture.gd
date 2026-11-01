class_name UpdateFixture
extends RefCounted
## Synthetic release pieces for the updater tests: a small player tree as a zip, its manifest and a release listing.
## Everything is made by the test itself in user://; nothing is read from a real install.

const TOP: String = "eaw-revised-0.3.2-windows-x64-player"
const ARCHIVE: String = "eaw-revised-0.3.2-windows-x64-player.zip"


static func files() -> Dictionary:
	return {
		"EAWR.exe": "exe bytes",
		"launcher/project.godot": "config/version=\"0.1.18\"",
		"launcher/src/main.gd": "extends Control",
		"eawr_mods_service.exe": "service bytes",
		"Revised/Data/XML/GameObjects.xml": "<Objects/>",
		"SHA256SUMS": "sums",
	}


static func component_of(path: String) -> String:
	if path.begins_with("launcher/"):
		return "launcher"
	if path.begins_with("Revised/"):
		return "layers"
	if path.begins_with("eawr_mods_service"):
		return "service"
	return "game"


## Writes the zip (optionally with extra raw entries or a changed file) and returns {"path", "bytes_sha256"}.
static func write_zip(path: String, tree: Dictionary, top: String = TOP) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var packer: ZIPPacker = ZIPPacker.new()
	packer.open(path)
	for name: String in tree:
		packer.start_file(top + "/" + name if not top.is_empty() else name)
		packer.write_file(str(tree[name]).to_utf8_buffer())
		packer.close_file()
	packer.close()


static func manifest(tree: Dictionary, zip_path: String, version: String = "0.3.2", channel: String = "stable") -> Dictionary:
	var entries: Array[Dictionary] = []
	for name: String in tree:
		var bytes: PackedByteArray = str(tree[name]).to_utf8_buffer()
		entries.append({"path": name, "size": bytes.size(), "sha256": str(tree[name]).sha256_text(), "component": component_of(name)})
	var size: int = 0
	var file: FileAccess = FileAccess.open(zip_path, FileAccess.READ)
	if file != null:
		size = file.get_length()
		file.close()
	return {
		"schema": 1, "project": "eaw-revised", "tag": "v" + version, "version": version, "channel": channel,
		"build_id": "build-abc", "min_updater": 1, "signature": "",
		"archive": {"name": ARCHIVE, "size": size, "sha256": FileAccess.get_sha256(zip_path) if size > 0 else "0".repeat(64)},
		"files": entries, "notes": "Release notes.",
	}


static func listing(tag: String, prerelease: bool = false, base: String = "https://github.com/EaW-Revised/EaW-Revised/releases/download") -> Dictionary:
	return {
		"tag_name": tag, "draft": false, "prerelease": prerelease, "body": "notes for " + tag,
		"assets": [
			{"name": "update-manifest.json", "browser_download_url": "%s/%s/update-manifest.json" % [base, tag]},
			{"name": ARCHIVE, "browser_download_url": "%s/%s/%s" % [base, tag, ARCHIVE]},
		],
	}


static func temp_dir(name: String) -> String:
	var path: String = ProjectSettings.globalize_path("user://updater-test-" + name)
	UpdateStore.remove_tree(path)
	DirAccess.make_dir_recursive_absolute(path)
	return path
