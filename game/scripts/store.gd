extends RefCounted
## JSON helpers (atomic write: .tmp then rename) and the reader's saved state (user://reader/state.json).

const FONT_MIN := 24
const FONT_MAX := 58
const FONT_DEFAULT := 34
const FONT_STEP := 3
const THEMES := ["dark", "paper", "light"]

var base := "user://"
var data := {}

static func read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK:
		return null
	return j.data

static func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	var ok := f.get_error() == OK
	f.close()
	if not ok:
		DirAccess.remove_absolute(path + ".tmp")
		return false
	return DirAccess.rename_absolute(path + ".tmp", path) == OK   # rename replaces the old file in one step

static func write_json(path: String, value, indent := "") -> bool:
	return write_bytes(path, JSON.stringify(value, indent).to_utf8_buffer())

static func iso_utc() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"

static func random_id() -> String:
	return Crypto.new().generate_random_bytes(5).hex_encode()

func _init(base_dir := "user://") -> void:
	base = base_dir
	var d = read_json(path())
	data = d if typeof(d) == TYPE_DICTIONARY else {}

func path() -> String:
	return base + "reader/state.json"

func save() -> void:
	write_json(path(), data)

func get_value(key: String, fallback = null):
	return data.get(key, fallback)

func set_value(key: String, value) -> void:
	data[key] = value
	save()

# ---- appearance
func theme_name() -> String:
	var t := str(data.get("theme", "dark"))
	return t if t in THEMES else "dark"

func set_theme_name(t: String) -> void:
	if t in THEMES:
		set_value("theme", t)

func cycle_theme() -> String:
	set_theme_name(THEMES[(THEMES.find(theme_name()) + 1) % THEMES.size()])
	return theme_name()

func font_size() -> int:
	return clampi(int(data.get("font_size", FONT_DEFAULT)), FONT_MIN, FONT_MAX)

func step_font(dir: int) -> int:
	set_value("font_size", clampi(font_size() + dir * FONT_STEP, FONT_MIN, FONT_MAX))
	return font_size()

func cellular_ok() -> bool:
	return bool(data.get("cellular_ok", false))

# ---- reading positions: {chapter_id, chapter_number, block_id, block_index, block_text, frac, ratio}
func position(vol_id: String) -> Dictionary:
	var p = data.get("positions", {}).get(vol_id)
	return p if typeof(p) == TYPE_DICTIONARY else {}

func save_position(vol_id: String, pos: Dictionary) -> void:
	var all: Dictionary = data.get("positions", {})
	all[vol_id] = pos
	data["positions"] = all
	data["last_volume"] = vol_id
	save()

## Index of the saved block in a (possibly corrected) chapter: same text (nearest), then same id, then same index.
static func find_block(blocks: Array, pos: Dictionary) -> int:
	var idx := int(pos.get("block_index", -1))
	if idx < 0 or blocks.is_empty():
		return -1
	var want := str(pos.get("block_text", ""))
	var best := -1
	if want != "":
		for i in blocks.size():
			if block_key(blocks[i]) == want and (best < 0 or absi(i - idx) < absi(best - idx)):
				best = i
	if best >= 0:
		return best
	for i in blocks.size():
		if str(blocks[i].get("id", "")) == str(pos.get("block_id", "?")):
			return i
	return mini(idx, blocks.size() - 1)

static func block_key(b: Dictionary) -> String:
	match str(b.get("type", "")):
		"p": return str(b.get("text", "")).substr(0, 120)
		"plate": return "plate:" + str(b.get("image", ""))
	return ""

# ---- "Updated" badges
func badge(vol_id: String) -> String:
	return str(data.get("badges", {}).get(vol_id, ""))

func has_badge(vol_id: String) -> bool:
	return data.get("badges", {}).has(vol_id)

func set_badge(vol_id: String, note: String) -> void:
	var b: Dictionary = data.get("badges", {})
	b[vol_id] = note
	set_value("badges", b)

func clear_badge(vol_id: String) -> void:
	var b: Dictionary = data.get("badges", {})
	if b.erase(vol_id):
		set_value("badges", b)

# ---- app update notice (library/app_update.json from content sync, kept in state.json across restarts)
func save_app_update(u: Dictionary) -> void:
	set_value("app_update", u)

func app_update() -> Dictionary:
	var u = data.get("app_update", {})
	return u if typeof(u) == TYPE_DICTIONARY else {}
