class_name CaseDatabase
extends RefCounted
## Loads case files (JSON) from data/cases. One file = one case.
##
## Required keys: "id", "title". Everything else is optional so case files can grow
## (suspects, evidence, ground truth) in Phase 5 without breaking older ones.
## Note for exporting the game later: add "data/*" to the export's non-resource file filter.

const CASE_DIR := "res://data/cases"


static func load_all(dir_path: String = CASE_DIR) -> Array[Dictionary]:
	var cases: Array[Dictionary] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_warning("Case folder not found: %s" % dir_path)
		return cases
	var files := dir.get_files()
	files.sort()
	for file in files:
		if not file.ends_with(".json"):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir_path.path_join(file)))
		if typeof(data) == TYPE_DICTIONARY and data.has("id") and data.has("title"):
			cases.append(data)
		else:
			push_warning("Skipping invalid case file: %s" % file)
	return cases


static func find(case_id: String) -> Dictionary:
	for entry in load_all():
		if entry.id == case_id:
			return entry
	return {}
