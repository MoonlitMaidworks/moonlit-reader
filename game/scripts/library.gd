extends RefCounted
## Volumes, plates, cast and questions. A synced copy in user://reader/ wins over the bundled one
## unless a newer app ships a higher version.

const Store := preload("res://scripts/store.gd")

var base := "user://"

func _init(base_dir := "user://") -> void:
	base = base_dir

func dir() -> String:
	return base + "reader/"

static func version_cmp(a: String, b: String) -> int:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var m := int(x[i]) if i < x.size() else 0
		var n := int(y[i]) if i < y.size() else 0
		if m != n:
			return 1 if m > n else -1
	return 0

static func valid_volume(v) -> bool:
	if typeof(v) != TYPE_DICTIONARY or typeof(v.get("chapters")) != TYPE_ARRAY or v["chapters"].is_empty():
		return false
	if str(v.get("id", "")) == "" or str(v.get("title", "")) == "" or str(v.get("version", "")) == "":
		return false
	for c in v["chapters"]:
		if typeof(c) != TYPE_DICTIONARY or str(c.get("id", "")) == "" or typeof(c.get("blocks")) != TYPE_ARRAY:
			return false
		for blk in c["blocks"]:
			if typeof(blk) != TYPE_DICTIONARY or not str(blk.get("type", "")) in ["p", "break", "plate"]:
				return false
			if blk["type"] == "p" and typeof(blk.get("text")) != TYPE_STRING:
				return false
			if blk["type"] == "plate" and typeof(blk.get("image")) != TYPE_STRING:
				return false
	return true

func bundled_ids() -> Array:
	var m = Store.read_json("res://data/library_manifest.json")
	var out := []
	if typeof(m) == TYPE_DICTIONARY:
		for v in m.get("volumes", []):
			out.append(str(v["id"]))
	return out

func volume_ids() -> Array:
	var ids := bundled_ids()
	var d := dir() + "volumes/"
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".json") and not f.get_basename() in ids:
				ids.append(f.get_basename())
	ids.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return ids

func load_volume(vol_id: String) -> Dictionary:
	var bundled = Store.read_json("res://data/%s.json" % vol_id)
	var synced = Store.read_json(dir() + "volumes/%s.json" % vol_id)
	if valid_volume(synced) and (not valid_volume(bundled) or version_cmp(str(synced["version"]), str(bundled["version"])) >= 0):
		return synced
	return bundled if valid_volume(bundled) else {}

func volumes() -> Array:
	var out := []
	for id in volume_ids():
		var v := load_volume(id)
		if not v.is_empty():
			out.append(v)
	return out

## Synced picture first, else bundled. Bundled JPGs are shipped unmodified ("keep" importer).
func image_path(kind: String, name: String) -> String:
	if name != name.get_file() or name == "":
		return ""
	var u := dir() + kind + "/" + name
	if FileAccess.file_exists(u):
		return u
	var r := "res://assets/%s/%s" % [kind, name]
	return r if FileAccess.file_exists(r) else ""

func load_texture(kind: String, name: String) -> Texture2D:
	var p := image_path(kind, name)
	if p == "":
		return null
	var bytes := FileAccess.get_file_as_bytes(p)
	var img := Image.new()
	var err := img.load_png_from_buffer(bytes) if p.ends_with(".png") else img.load_jpg_from_buffer(bytes)
	return ImageTexture.create_from_image(img) if err == OK else null

static func _cast_rows(path: String, vol_id: String) -> Array:
	var c = Store.read_json(path)
	if typeof(c) != TYPE_DICTIONARY or typeof(c.get("volumes")) != TYPE_DICTIONARY:
		return []
	var rows = c["volumes"].get(vol_id)
	if typeof(rows) != TYPE_ARRAY:
		return []
	return rows.filter(func(r): return typeof(r) == TYPE_DICTIONARY and str(r.get("name", "")) != "")

## Cast for one volume (synced list, else bundled), limited to people met by "chapter".
func cast(vol_id: String, chapter := 9999) -> Array:
	var rows := _cast_rows(dir() + "cast.json", vol_id)
	if rows.is_empty():
		rows = _cast_rows("res://data/cast.json", vol_id)
	return rows.filter(func(r): return int(r.get("first_chapter", 0)) <= chapter)

func open_questions(store) -> Array:
	var q = Store.read_json(dir() + "questions.json")
	if typeof(q) != TYPE_DICTIONARY or typeof(q.get("questions")) != TYPE_ARRAY:
		return []
	var done: Array = store.get_value("answered", [])
	return q["questions"].filter(func(x): return typeof(x) == TYPE_DICTIONARY and str(x.get("text", "")) != "" \
		and not bool(x.get("answered", false)) and not str(x.get("id", "")) in done)

func mark_answered(store, ids: Array) -> void:
	var done: Array = store.get_value("answered", [])
	for i in ids:
		if not str(i) in done:
			done.append(str(i))
	store.set_value("answered", done)
