extends SceneTree
## Headless verification suite for the Moonlit Reader public showcase.

const Store := preload("res://scripts/store.gd")
const Sync := preload("res://scripts/content_sync.gd")

var passed := 0
var failed := 0

func check(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)

func frames(n: int) -> void:
	for i in n:
		await process_frame

func _initialize() -> void:
	var dir := "user://showcase_test_%s/" % Store.random_id()
	var a = load("res://scenes/main.tscn").instantiate()
	a.data_dir = dir
	root.add_child(a)
	await frames(4)

	# 1. Sample volume loads and opens on shelf
	check(a.screen == "shelf", "starts on shelf")
	var vols: Array = a.library.volumes()
	check(vols.size() == 1 and str(vols[0]["id"]) == "vol1", "loads sample volume")

	# 2. Open volume, check chapters and spoiler-safe cast filtering
	a.open_volume("vol1")
	await frames(4)
	check(a.screen == "reader" and a.chapter_index == 0, "opens chapter 1")
	var cast_ch1: Array = a.library.cast("vol1", 1)
	var cast_ch2: Array = a.library.cast("vol1", 2)
	check(cast_ch1.size() == 1 and str(cast_ch1[0]["name"]) == "Linnea", "ch1 hides ch2 character")
	check(cast_ch2.size() == 2, "ch2 unlocks ch2 character")

	# 3. Themes and font sizing
	a.set_theme_name("paper")
	check(a.store.theme_name() == "paper", "paper theme saved")
	var sz0: int = a.store.font_size()
	a.step_font(1)
	check(a.store.font_size() > sz0, "A+ increases font size")

	# 4. Offline note queue
	var item: Dictionary = a.notes.add_note("vol1", "ch01", "Sample quote", "Sample note")
	check(a.notes.pending_count() == 1 and str(item["volume_id"]) == "vol1", "offline note queued")

	# 5. App update manifest validation (accepts https, rejects http/javascript)
	var good := Sync.parse_app_update(JSON.stringify({"version_code": 9, "version_name": "0.2.0", "notes": "Demo", "download_url": "https://example.com/app.apk"}))
	var bad := Sync.parse_app_update(JSON.stringify({"version_code": 9, "version_name": "0.2.0", "notes": "Demo", "download_url": "http://insecure.example.com/app.apk"}))
	check(not good.is_empty(), "valid https update notice accepted")
	check(str(bad.get("download_url", "x")) == "", "non-https update url stripped")

	# 6. Clean stub carries zero tokens
	check(Sync.load_token() == "", "public template has empty token stub")

	a.save_position()
	root.remove_child(a)
	a.free()
	print("SHOWCASE CHECK: %d PASS, %d FAIL" % [passed, failed])
	quit(0 if failed == 0 else 1)
