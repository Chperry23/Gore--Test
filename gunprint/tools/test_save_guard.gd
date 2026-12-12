class_name TestSaveGuard
extends RefCounted
## Shared guard for harnesses that boot the real main scene. It snapshots the
## player's meta and checkpoint bytes before a test and restores them afterwards,
## including the "file did not exist" case.
##
## Persistence is a special case: its `save` phase must leave a test checkpoint
## on disk for the next OS process, while still restoring the player's real meta
## immediately. The backup therefore lives in sidecar files, so a later `load`
## process can restore the original files without trusting its own in-memory
## snapshot (which is the test checkpoint by then).

const SAVE_PATH := "user://gunprint_run.json"
const META_PATH := "user://gunprint_meta.json"
const SAVE_BACKUP_PATH := "user://gunprint_test_save.bak"
const META_BACKUP_PATH := "user://gunprint_test_meta.bak"
const MANIFEST_PATH := "user://gunprint_test_guard.json"

var _had_save := false
var _had_meta := false
var _save_backup := PackedByteArray()
var _meta_backup := PackedByteArray()
var _using_sidecar := false


func backup() -> void:
	# A save phase writes the persistent fixture. Later phases must not replace
	# the original player's backup with the test checkpoint.
	_using_sidecar = FileAccess.file_exists(MANIFEST_PATH)
	if _using_sidecar:
		return
	_had_save = FileAccess.file_exists(SAVE_PATH)
	_had_meta = FileAccess.file_exists(META_PATH)
	if _had_save:
		_save_backup = FileAccess.get_file_as_bytes(SAVE_PATH)
	if _had_meta:
		_meta_backup = FileAccess.get_file_as_bytes(META_PATH)
	var manifest := FileAccess.open(MANIFEST_PATH, FileAccess.WRITE)
	if manifest != null:
		manifest.store_string(JSON.stringify({"had_save": _had_save, "had_meta": _had_meta}))
		manifest.close()
	if _had_save:
		_write_bytes(SAVE_BACKUP_PATH, _save_backup)
	if _had_meta:
		_write_bytes(META_BACKUP_PATH, _meta_backup)


## Restore both files. With `keep_save`, restore the player's meta but leave the
## test checkpoint (and its sidecar) in place for the next persistence process.
func restore(keep_save := false) -> void:
	if keep_save:
		_restore_meta()
		return
	_restore_save()
	_restore_meta()
	_clear_backups()


func _restore_save() -> void:
	var existed := _had_save
	var bytes := _save_backup
	if _using_sidecar and FileAccess.file_exists(MANIFEST_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			existed = bool(parsed.get("had_save", false))
		if existed and FileAccess.file_exists(SAVE_BACKUP_PATH):
			bytes = FileAccess.get_file_as_bytes(SAVE_BACKUP_PATH)
	_restore_file(SAVE_PATH, existed, bytes)


func _restore_meta() -> void:
	var existed := _had_meta
	var bytes := _meta_backup
	if _using_sidecar and FileAccess.file_exists(MANIFEST_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			existed = bool(parsed.get("had_meta", false))
		if existed and FileAccess.file_exists(META_BACKUP_PATH):
			bytes = FileAccess.get_file_as_bytes(META_BACKUP_PATH)
	_restore_file(META_PATH, existed, bytes)


func _restore_file(path: String, existed: bool, bytes: PackedByteArray) -> void:
	if existed:
		_write_bytes(path, bytes)
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_buffer(bytes)
		file.close()


func _clear_backups() -> void:
	for path in [SAVE_BACKUP_PATH, META_BACKUP_PATH, MANIFEST_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
