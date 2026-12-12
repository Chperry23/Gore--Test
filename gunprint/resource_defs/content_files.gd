class_name ContentFiles
extends RefCounted
## The authored `.tres` pools (parts, filaments, ammo, blueprints, room
## templates, room blueprints and enemy archetypes) are directories of files,
## not a manifest, so every pool is found by listing its folder. Game code must
## list with this helper and never with [method DirAccess.get_files].
##
## A text resource in the default export ships as a binary resource plus a
## `<name>.tres.remap` stub, and only the stub keeps the authored name. A
## `.tres`-only directory walk therefore finds nothing in a shipped build and
## every pool silently falls back to its defaults: no rooms, no authored enemy
## archetypes, no fitted parts. [method ResourceLoader.list_directory] returns
## the names a pack actually resolves, so the same scan works from source and
## from an exported pack.
##
## The listing also includes subdirectories, which come back with a trailing
## `/`; the suffix test below drops them. A missing directory lists as empty.


static func load_all(path: String) -> Array[Resource]:
	var out: Array[Resource] = []
	var names := ResourceLoader.list_directory(path)
	names.sort()
	for name in names:
		if not name.ends_with(".tres"):
			continue
		var resource := ResourceLoader.load(path + "/" + name)
		if resource != null:
			out.append(resource)
	return out
