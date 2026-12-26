extends Control
## Moonlit Reader - offline illustrated book reader. Screens (shelf, reader, settings) and overlays built in code.

const Store := preload("res://scripts/store.gd")
const Library := preload("res://scripts/library.gd")
const Sync := preload("res://scripts/content_sync.gd")
const Notes := preload("res://scripts/note_queue.gd")
const Kit := preload("res://scripts/theme_kit.gd")
const ZoomView := preload("res://scripts/zoom_view.gd")
const Splash := preload("res://scripts/splash.gd")

const APP_VERSION := "0.1.1"
const APP_VERSION_CODE := 2       # keep in step with export_presets.cfg
const TOUCH := 96                 # logical px on a 720-wide screen (about 48 dp)
const TAP_SLOP := 18.0
const RESUME_SYNC_MS := 600000
const ROMAN := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]

var data_dir := "user://"         # tests point this at a throwaway folder
var force_splash := false         # tests: show the opening splash even with a throwaway folder
var splash_anim_path := Splash.ANIM_PATH
var splash: Control
var store
var library
var sync
var notes
var C: Dictionary

var screen := ""                  # "shelf" | "reader" | "settings"
var volume := {}
var chapter_index := 0
var scroll: ScrollContainer
var content: VBoxContainer
var block_nodes: Array = []
var overlay: Control
var overlay_kind := ""
var restoring := false

var _bg: ColorRect
var _safe: MarginContainer
var _root: VBoxContainer
var _overlay_layer: MarginContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_timer: Timer
var _save_timer: Timer
var _render_gen := 0
var _press := {}
var _last_scroll_ms := 0
var _last_sync_ms := -RESUME_SYNC_MS
var _covers := {}
var _status_label: Label
var _pending_label: Label
var link_opener := func(url: String): return OS.shell_open(url)
var clipboard_setter := func(text: String): DisplayServer.clipboard_set(text)   # tests capture it
var _return_to := "shelf"
var _quote_box: TextEdit
var _stale := false
var _inset_bottom := 0
var _note_box: TextEdit

func _ready() -> void:
	store = Store.new(data_dir)
	library = Library.new(data_dir)
	sync = Sync.new()
	sync.store = store
	sync.library = library
	add_child(sync)
	notes = Notes.new()
	notes.store = store
	notes.sync = sync
	add_child(notes)
	sync.sync_done.connect(_on_sync_done)
	notes.queue_changed.connect(_on_queue_changed)

	_bg = ColorRect.new()
	_bg.set_anchors_preset(PRESET_FULL_RECT)
	_bg.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_bg)
	_safe = _full_margin()
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 0)
	_safe.add_child(_root)
	_overlay_layer = _full_margin()
	_overlay_layer.mouse_filter = MOUSE_FILTER_IGNORE
	_build_toast()
	_save_timer = _timer(0.5, false, save_position)
	_timer(60.0, true, _retry_notes).start()
	_apply_theme()
	show_shelf()
	if data_dir == "user://" or force_splash:
		_show_splash()
	if data_dir == "user://":
		_launch_sync.call_deferred()

func _show_splash() -> void:
	splash = Splash.new()
	splash.anim_path = splash_anim_path
	splash.finished.connect(func(): splash = null)
	add_child(splash)

func _full_margin() -> MarginContainer:
	var m := MarginContainer.new()
	m.set_anchors_preset(PRESET_FULL_RECT)
	add_child(m)
	return m

func _timer(wait: float, repeat: bool, action: Callable) -> Timer:
	var t := Timer.new()
	t.wait_time = wait
	t.one_shot = not repeat
	t.timeout.connect(action)
	add_child(t)
	return t

func _launch_sync() -> void:
	_apply_safe_area()
	_last_sync_ms = Time.get_ticks_msec()
	sync.run_sync()
	notes.flush()

func _retry_notes() -> void:
	if data_dir == "user://" and notes.pending_count() > 0:
		notes.flush()

func _notification(what: int) -> void:
	if store == null:
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			save_position()
		NOTIFICATION_APPLICATION_RESUMED:
			if data_dir == "user://":
				_apply_safe_area()
				notes.flush()
				if Time.get_ticks_msec() - _last_sync_ms >= RESUME_SYNC_MS:
					_last_sync_ms = Time.get_ticks_msec()
					sync.run_sync()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			go_back()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		go_back()

func go_back() -> void:
	if splash != null:
		splash.skip()
	elif overlay != null:
		close_overlay()
	elif screen == "settings" and _return_to == "reader":
		open_volume(str(volume["id"]))
	elif screen != "shelf":
		show_shelf()
	else:
		save_position()
		get_tree().quit()

func _apply_safe_area() -> void:
	var top := 0
	var bottom := 0
	if OS.get_name() == "Android":
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		var k := get_viewport_rect().size.y / maxf(win.y, 1.0)
		top = int(maxf(safe.position.y, 0) * k)
		bottom = int(maxf(win.y - safe.end.y, 0) * k)
	_inset_bottom = bottom
	for m in [_safe, _overlay_layer]:
		m.add_theme_constant_override("margin_top", top)
		m.add_theme_constant_override("margin_bottom", bottom)

func _process(_delta: float) -> void:
	# keep text fields above the on-screen keyboard
	if OS.get_name() == "Android" and (overlay_kind == "note" or screen == "settings"):
		var kb := DisplayServer.virtual_keyboard_get_height()
		var k := get_viewport_rect().size.y / maxf(DisplayServer.window_get_size().y, 1.0)
		var m: MarginContainer = _overlay_layer if overlay_kind == "note" else _safe
		m.add_theme_constant_override("margin_bottom", maxi(int(kb * k), _inset_bottom))

# ---------------------------------------------------------------- small builders
func _apply_theme() -> void:
	C = Kit.PALETTES[store.theme_name()]
	theme = Kit.build(store.theme_name())
	_bg.color = C["bg"]
	RenderingServer.set_default_clear_color(C["bg"])
	_toast.add_theme_stylebox_override("panel", Kit.box(C["accent"]))
	_toast_label.add_theme_color_override("font_color", C["on_accent"])

func _label(text: String, size := 28, color = null, italic := false) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	if color != null:
		l.add_theme_color_override("font_color", color)
	if italic:
		l.add_theme_font_override("font", Kit.SERIF_ITALIC)
	l.mouse_filter = MOUSE_FILTER_IGNORE
	return l

func _button(text: String, action: Callable, size := 28, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(TOUCH, TOUCH)
	b.add_theme_font_size_override("font_size", size)
	b.mouse_filter = MOUSE_FILTER_PASS
	b.focus_mode = FOCUS_NONE
	if primary:
		for n in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(n, Kit.box(C["accent"], Color(0, 0, 0, 0), 14, 12))
		for n in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(n, C["on_accent"])
	b.pressed.connect(action)
	return b

func _hbox(sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

func _vbox(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	return v

func _pad(child: Control, side: int, vert: int) -> MarginContainer:
	var m := MarginContainer.new()
	for n in ["margin_left", "margin_right"]:
		m.add_theme_constant_override(n, side)
	for n in ["margin_top", "margin_bottom"]:
		m.add_theme_constant_override(n, vert)
	m.size_flags_horizontal = SIZE_EXPAND_FILL
	m.mouse_filter = MOUSE_FILTER_PASS
	m.add_child(child)
	return m

func _panel(child: Control, color: Color, border := Color(0, 0, 0, 0), pad := 20) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Kit.box(color, border, 18, pad))
	p.mouse_filter = MOUSE_FILTER_PASS
	p.add_child(child)
	return p

func _scroller(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = SIZE_EXPAND_FILL
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.scroll_deadzone = 16
	child.size_flags_horizontal = SIZE_EXPAND_FILL
	s.add_child(child)
	return s

func _build_toast() -> void:
	_toast_label = Label.new()
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.custom_minimum_size = Vector2(600, 0)
	_toast = PanelContainer.new()
	_toast.add_child(_toast_label)
	_toast.mouse_filter = MOUSE_FILTER_IGNORE
	_toast.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM, PRESET_MODE_MINSIZE, 140)
	_toast.grow_horizontal = GROW_DIRECTION_BOTH
	_toast.grow_vertical = GROW_DIRECTION_BEGIN
	_toast.visible = false
	add_child(_toast)
	_toast_timer = _timer(3.0, false, func(): _toast.visible = false)

func toast(text: String, seconds := 3.0) -> void:
	_toast_label.text = text
	_toast.visible = true
	move_child(_toast, -1)
	_toast_timer.start(seconds)

func _clear_screen(name: String) -> void:
	_render_gen += 1
	restoring = false
	screen = name
	scroll = null
	content = null
	block_nodes = []
	_status_label = null
	_pending_label = null
	for c in _root.get_children():
		_root.remove_child(c)
		c.queue_free()
	_apply_safe_area()

# ---------------------------------------------------------------- shelf
func show_shelf() -> void:
	save_position()
	close_overlay()
	var keep := 0
	if screen == "shelf" and scroll != null:
		keep = scroll.scroll_vertical
	_clear_screen("shelf")
	var head := _vbox(14)
	var title := _label("Moonlit Reader", 40, C["text"], true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(title)
	var row := _hbox()
	for b in [_button("Sync Now", sync_now, 28)]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(b)
	head.add_child(row)
	var row2 := _hbox()
	for it in [["Theme: " + Kit.NAMES[store.theme_name()], cycle_theme], ["Settings", show_settings]]:
		var b := _button(it[0], it[1], 26)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		row2.add_child(b)
	head.add_child(row2)
	_root.add_child(_pad(head, 24, 18))

	var list := _vbox(20)
	if not app_update().is_empty():
		list.add_child(_update_banner(app_update()))
	var questions: Array = library.open_questions(store)
	if not questions.is_empty():
		list.add_child(_question_banner(questions))
	var waiting: int = notes.pending_count()
	if waiting > 0:
		list.add_child(_button("%d note%s waiting to send · tap to retry" % [waiting, "" if waiting == 1 else "s"], retry_notes, 26))
	for v in library.volumes():
		list.add_child(_volume_card(v))
	scroll = _scroller(_pad(list, 24, 8))
	_root.add_child(scroll)
	if keep > 0:
		scroll.set_deferred("scroll_vertical", keep)

## The newer app announced by sync, or {} when this one is current (APP_VERSION_CODE >= remote hides it).
func app_update() -> Dictionary:
	var u: Dictionary = store.app_update()
	if int(u.get("version_code", 0)) <= APP_VERSION_CODE or str(u.get("version_name", "")) == "":
		return {}
	var url := str(u.get("download_url", u.get("url", "")))
	u = u.duplicate()
	u["download_url"] = url if Sync.safe_download_url(url) else ""
	return u

## settings_style: the button reads "Update App (vX.Y.Z)".
func _update_banner(u: Dictionary, settings_style := false) -> Control:
	var box := _vbox(12)
	box.add_child(_label("Update Available: v%s" % u["version_name"], 32, C["amber"]))
	var note := str(u.get("notes", ""))
	if note != "":
		box.add_child(_label(note, 26))
	var label := "Update App (v%s)" % u["version_name"] if settings_style else "Update App"
	box.add_child(_button(label, open_app_update, 28, true))
	return box

## Opens the https download link; if that fails, copies it so the user can paste it in a browser.
## With no link, prompts the user to download the latest build.
func open_app_update() -> void:
	var u := app_update()
	if u.is_empty():
		return
	var url := str(u.get("download_url", ""))
	if not url.begins_with("https://"):
		toast("A newer build is available from your configured release folder.", 6.0)
		return
	var err = link_opener.call(url)
	if err != null and err != OK:
		clipboard_setter.call(url)
		toast("Couldn't open the download. The link was copied — paste it into your browser.", 6.0)

func check_for_app_update() -> void:
	toast("Checking for an app update…")
	var r: Dictionary = await sync.check_app_update()
	if screen == "settings":
		show_settings()
	elif screen == "shelf":
		show_shelf()
	match str(r["status"]):
		"off": toast("Sync is off in this build.")
		"busy": toast("Already checking.")
		"offline": toast("No connection right now.")
		"error": toast("Couldn't check for an app update. Try again later.")
		"invalid": toast("The app update notice couldn't be read.")
		_:
			var u := app_update()
			toast("Update available: v%s" % u["version_name"] if not u.is_empty() else "You're on the latest version (v%s)." % APP_VERSION)

func _question_banner(questions: Array) -> Control:
	var box := _vbox(12)
	var n := questions.size()
	box.add_child(_label("New reader note" if n == 1 else "%d reader notes" % n, 32, C["amber"]))
	var text := str(questions[0]["text"])
	box.add_child(_label(text if text.length() <= 180 else text.substr(0, 180).strip_edges() + "…", 26))
	if text.length() > 180 or n > 1:
		box.add_child(_button("Read all", show_questions, 26))
	var row := _hbox()
	var done := _button("Mark Answered", func():
		library.mark_answered(store, [str(questions[0].get("id", ""))])
		show_shelf())
	done.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(done)
	box.add_child(row)
	return _panel(box, C["alert"], C["amber"])


func _cover(name: String) -> Texture2D:
	var p: String = library.image_path("covers", name)
	if not _covers.has(p):
		_covers[p] = library.load_texture("covers", name)
	return _covers[p]

static func volume_label(v: Dictionary) -> String:
	var n := int(v.get("number", 0))
	return "Volume " + (ROMAN[n] if n > 0 and n < ROMAN.size() else str(n))

## {text, percent, started}
func progress(v: Dictionary) -> Dictionary:
	var pos: Dictionary = store.position(str(v["id"]))
	var total: int = v["chapters"].size()
	if pos.is_empty():
		return {"text": "%d chapters · not started" % total, "percent": 0, "started": false}
	var i := _chapter_of(v, pos)
	var pct := clampi(int(round((i + float(pos.get("ratio", 0.0))) / total * 100.0)), 0, 100)
	return {"text": "Chapter %d · %d of %d · %d%% read" % [int(v["chapters"][i]["number"]), i + 1, total, pct], "percent": pct, "started": true}

func _volume_card(v: Dictionary) -> Control:
	var id := str(v["id"])
	var row := _hbox(20)
	var cover := TextureButton.new()
	cover.texture_normal = _cover(str(v.get("cover", "")))
	cover.ignore_texture_size = true
	cover.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	cover.custom_minimum_size = Vector2(176, 264)
	cover.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	cover.mouse_filter = MOUSE_FILTER_PASS
	cover.pressed.connect(open_volume.bind(id))
	row.add_child(cover)
	var col := _vbox(8)
	col.add_child(_label(volume_label(v), 26, C["muted"]))
	col.add_child(_label(str(v["title"]), 32))
	var p := progress(v)
	col.add_child(_label(p["text"], 24, C["muted"]))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 10)
	bar.value = p["percent"]
	col.add_child(bar)
	col.add_child(_button("Continue Reading" if p["started"] else "Start Reading", open_volume.bind(id), 28, true))
	row.add_child(col)
	var box := _vbox(10)
	box.add_child(row)
	if store.has_badge(id):
		var up := _hbox()
		var note := _label("Updated · " + store.badge(id), 24, C["amber"])
		note.size_flags_horizontal = SIZE_EXPAND_FILL
		note.max_lines_visible = 2
		note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		up.add_child(note)
		up.add_child(_button("Dismiss", func():
			store.clear_badge(id)
			show_shelf(), 24))
		box.add_child(up)
	return _panel(box, C["surface"], C["border"])

# ---------------------------------------------------------------- reader
func _chapter_of(v: Dictionary, pos: Dictionary) -> int:
	var chs: Array = v["chapters"]
	for i in chs.size():
		if str(chs[i]["id"]) == str(pos.get("chapter_id", "")):
			return i
	for i in chs.size():
		if int(chs[i].get("number", -1)) == int(pos.get("chapter_number", -2)):
			return i
	return 0

func open_volume(id: String) -> void:
	var v: Dictionary = library.load_volume(id)
	if v.is_empty():
		toast("That volume could not be opened.")
		return
	close_overlay()
	volume = v
	store.clear_badge(id)
	var pos: Dictionary = store.position(id)
	chapter_index = _chapter_of(v, pos) if not pos.is_empty() else 0
	_render_reader(pos)

## Chapter change from the drawer or the Previous / Next buttons: start at the top.
func go_chapter(i: int) -> void:
	save_position()
	close_overlay()
	chapter_index = clampi(i, 0, volume["chapters"].size() - 1)
	var ch: Dictionary = volume["chapters"][chapter_index]
	store.save_position(str(volume["id"]), {"chapter_id": ch["id"], "chapter_number": ch.get("number", 0),
		"block_index": -1, "block_id": "", "block_text": "", "frac": 0.0, "ratio": 0.0})
	_render_reader({})

func _render_reader(pos: Dictionary) -> void:
	_stale = false
	_clear_screen("reader")
	restoring = true
	var ch: Dictionary = volume["chapters"][chapter_index]
	var top := _vbox(10)
	var r1 := _hbox()
	r1.add_child(_button("‹ Shelf", show_shelf, 28))
	var t := _button("%s  (chapters)" % ch.get("title", ""), show_chapters, 26)
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.name = "ChapterTitle"
	r1.add_child(t)
	top.add_child(r1)
	var r2 := _hbox()
	for it in [["A-", step_font.bind(-1)], ["A+", step_font.bind(1)], ["Cast", show_cast], ["Theme", cycle_theme]]:
		var b := _button(it[0], it[1], 28)
		b.custom_minimum_size = Vector2(TOUCH, 80)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		r2.add_child(b)
	top.add_child(r2)
	_root.add_child(_pad(top, 16, 10))
	var line := ColorRect.new()
	line.color = C["border"]
	line.custom_minimum_size = Vector2(0, 2)
	_root.add_child(line)

	var fs: int = store.font_size()
	content = _vbox(int(fs * 0.7))
	content.mouse_filter = MOUSE_FILTER_PASS
	var num := _label("%s · Chapter %d" % [volume_label(volume), int(ch.get("number", chapter_index + 1))], 24, C["muted"])
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(num)
	var head := _label(str(ch.get("title", "")), fs + 12, C["text"], true)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(head)
	var plates := []
	for i in ch["blocks"].size():
		var node := _block_node(ch["blocks"][i], i, fs, plates)
		content.add_child(node)
		block_nodes.append(node)
	var nav := _hbox()
	var prev := _button("‹ Previous", go_chapter.bind(chapter_index - 1))
	prev.disabled = chapter_index == 0
	var last: bool = chapter_index >= volume["chapters"].size() - 1
	var next := _button("Back to Shelf" if last else "Next Chapter ›", show_shelf if last else go_chapter.bind(chapter_index + 1), 28, true)
	prev.size_flags_horizontal = SIZE_EXPAND_FILL
	next.size_flags_horizontal = SIZE_EXPAND_FILL
	nav.add_child(prev)
	nav.add_child(next)
	content.add_child(nav)
	var tail := Control.new()
	tail.custom_minimum_size = Vector2(0, 80)
	content.add_child(tail)
	content.resized.connect(func():
		for p in plates:
			p.custom_minimum_size.y = roundf(content.size.x * p.get_meta("aspect")))
	scroll = _scroller(_pad(content, 32, 24))
	_root.add_child(scroll)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scrolled)
	_restore(pos)

func _block_node(b: Dictionary, i: int, fs: int, plates: Array) -> Control:
	match str(b["type"]):
		"break":
			var sep := _label("⁂", fs, C["muted"])
			sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			return sep
		"plate":
			var box := _vbox(8)
			box.mouse_filter = MOUSE_FILTER_PASS
			var tex: Texture2D = library.load_texture("plates", str(b["image"]))
			if tex == null:
				box.add_child(_label("[illustration not downloaded yet]", 24, C["muted"]))
			else:
				var pic := TextureRect.new()
				pic.texture = tex
				pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				pic.set_meta("aspect", float(tex.get_height()) / tex.get_width())
				pic.custom_minimum_size = Vector2(0, 656 * float(tex.get_height()) / tex.get_width())
				pic.mouse_filter = MOUSE_FILTER_PASS
				pic.gui_input.connect(_on_tap_input.bind(i))
				plates.append(pic)
				box.add_child(pic)
			var cap := _label(str(b.get("caption", "")), maxi(fs - 8, 22), C["muted"], true)
			cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(cap)
			return box
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = MOUSE_FILTER_PASS
	r.shortcut_keys_enabled = false
	var style := str(b.get("style", ""))
	var size := fs
	var color: Color = C["text"]
	var text := str(b.get("bb", str(b["text"]).replace("[", "[lb]")))
	if style == "part":
		size = fs + 2
		color = C["accent"]
		text = "[center][b]%s[/b][/center]" % text
	elif style in ["series", "endnote"]:
		size = maxi(fs - 6, 22)
		color = C["muted"]
		text = "[center][i]%s[/i][/center]" % text
	for n in ["normal_font_size", "italics_font_size", "bold_font_size", "bold_italics_font_size"]:
		r.add_theme_font_size_override(n, size)
	r.add_theme_color_override("default_color", color)
	r.add_theme_constant_override("line_separation", int(fs * 0.22))
	r.text = text
	r.gui_input.connect(_on_tap_input.bind(i))
	return r

## A tap (not a scroll) on a paragraph opens the note sheet; on a plate, the zoom view.
func _on_tap_input(event: InputEvent, i: int) -> void:
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var now := Time.get_ticks_msec()
	if event.pressed:
		_press = {"at": event.global_position, "y": scroll.scroll_vertical, "t": now, "i": i, "moving": now - _last_scroll_ms < 150}
		return
	var p := _press
	_press = {}
	if p.is_empty() or p["i"] != i or p["moving"] or now - p["t"] > 600:
		return
	if event.global_position.distance_to(p["at"]) > TAP_SLOP or absi(scroll.scroll_vertical - p["y"]) > 4:
		return
	var b: Dictionary = volume["chapters"][chapter_index]["blocks"][i]
	if b["type"] == "plate":
		show_zoom(b)
	else:
		show_note(i)

func _on_scrolled(_v: float) -> void:
	_last_scroll_ms = Time.get_ticks_msec()
	if not restoring:
		_save_timer.start()

func _block_top(i: int) -> float:
	return content.position.y + block_nodes[i].position.y

func _max_scroll() -> float:
	var bar := scroll.get_v_scroll_bar()
	return maxf(bar.max_value - bar.page, 0.0)

## Where the reader is now, in a form that survives font changes and corrected text.
func capture_position() -> Dictionary:
	if screen != "reader" or content == null or volume.is_empty():
		return {}
	var ch: Dictionary = volume["chapters"][chapter_index]
	var y := float(scroll.scroll_vertical)
	var max_y := _max_scroll()
	var pos := {"chapter_id": ch["id"], "chapter_number": ch.get("number", 0), "block_index": -1, "block_id": "",
		"block_text": "", "frac": 0.0, "ratio": clampf(y / max_y, 0.0, 1.0) if max_y > 0 else 0.0}
	if y < 1.0:
		return pos
	for i in block_nodes.size():
		var top := _block_top(i)
		var h: float = block_nodes[i].size.y
		if top + h > y:
			var b: Dictionary = ch["blocks"][i]
			pos["block_index"] = i
			pos["block_id"] = b.get("id", "")
			pos["block_text"] = Store.block_key(b)
			pos["frac"] = clampf((y - top) / maxf(h, 1.0), -1.0, 1.0)
			return pos
	pos["block_index"] = block_nodes.size() - 1
	pos["block_id"] = ch["blocks"][-1].get("id", "")
	pos["block_text"] = Store.block_key(ch["blocks"][-1])
	pos["frac"] = 1.0
	return pos

func save_position() -> void:
	if restoring or screen != "reader":
		return
	var pos := capture_position()
	if not pos.is_empty():
		store.save_position(str(volume["id"]), pos)

## Waits for layout to settle, then puts the saved line back at the top.
func _restore(pos: Dictionary) -> void:
	var gen := _render_gen
	var last := -1.0
	var stable := 0
	for n in 40:
		await get_tree().process_frame
		if gen != _render_gen:
			return
		var h := content.size.y
		stable = stable + 1 if absf(h - last) < 0.5 else 0
		last = h
		if stable >= 3:
			break
	var y := 0.0
	var ch: Dictionary = volume["chapters"][chapter_index]
	if not pos.is_empty() and (str(pos.get("chapter_id", "")) == str(ch["id"]) or int(pos.get("chapter_number", -1)) == int(ch.get("number", -2))):
		var i := Store.find_block(ch["blocks"], pos)
		if i >= 0:
			var frac := float(pos.get("frac", 0.0))
			y = _block_top(i) + frac * block_nodes[i].size.y
	scroll.scroll_vertical = int(round(y))
	await get_tree().process_frame
	if gen != _render_gen:
		return
	restoring = false
	if not pos.is_empty():
		save_position()

func rerender_keeping_place() -> void:
	# while a restore is still in flight the on-screen position is not real yet
	var pos: Dictionary = store.position(str(volume["id"])) if restoring else capture_position()
	if not pos.is_empty():
		store.save_position(str(volume["id"]), pos)
	chapter_index = _chapter_of(volume, pos)
	_render_reader(pos)

func step_font(dir: int) -> void:
	if screen == "reader" and not restoring:
		save_position()
	var size: int = store.step_font(dir)
	toast("Text size %d" % size)
	if screen == "reader":
		var pos: Dictionary = store.position(str(volume["id"]))
		_render_reader(pos)
	elif screen == "settings":
		show_settings()

func set_theme_name(name: String) -> void:
	if screen == "reader" and not restoring:
		save_position()
	store.set_theme_name(name)
	_apply_theme()
	match screen:
		"reader": _render_reader(store.position(str(volume["id"])))
		"settings": show_settings()
		_: show_shelf()

func cycle_theme() -> void:
	set_theme_name(Store.THEMES[(Store.THEMES.find(store.theme_name()) + 1) % Store.THEMES.size()])

# ---------------------------------------------------------------- overlays
func _open_overlay(kind: String, node: Control) -> void:
	close_overlay()
	overlay_kind = kind
	overlay = node
	_overlay_layer.add_child(node)

func close_overlay() -> void:
	if overlay != null:
		_overlay_layer.remove_child(overlay)
		overlay.queue_free()
		overlay = null
		overlay_kind = ""
		_quote_box = null
		_note_box = null
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()
		_apply_safe_area()
		if _stale and screen == "reader":
			_apply_update.call_deferred()

func _card_overlay(title: String, body: Control, side: int, vert: int) -> Control:
	var root := Control.new()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(PRESET_FULL_RECT)
	root.add_child(dim)
	var col := _vbox(14)
	var head := _hbox()
	var t := _label(title, 30)
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(_button("Close", close_overlay, 26))
	col.add_child(head)
	col.add_child(_scroller(body))
	var m := _pad(_panel(col, C["bg"], C["border"]), side, vert)
	m.set_anchors_preset(PRESET_FULL_RECT)
	root.add_child(m)
	return root

func show_chapters() -> void:
	save_position()
	var list := _vbox(10)
	var current: Button
	for i in volume["chapters"].size():
		var ch: Dictionary = volume["chapters"][i]
		var b := _button("%d.  %s" % [int(ch.get("number", i + 1)), ch.get("title", "")], go_chapter.bind(i), 28, i == chapter_index)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		list.add_child(b)
		if i == chapter_index:
			current = b
	_open_overlay("chapters", _card_overlay("%s · Chapters" % volume_label(volume), list, 24, 40))
	_reveal.call_deferred(current)

func _reveal(node: Control) -> void:
	await get_tree().process_frame
	if is_instance_valid(node) and node.is_inside_tree():
		(node.get_parent().get_parent() as ScrollContainer).ensure_control_visible(node)

func cast_rows() -> Array:
	return library.cast(str(volume["id"]), int(volume["chapters"][chapter_index].get("number", 9999)))

func show_cast() -> void:
	var list := _vbox(12)
	list.add_child(_label("Only people you have met by this chapter.", 22, C["muted"], true))
	var rows := cast_rows()
	for p in rows:
		var box := _vbox(4)
		box.add_child(_label(str(p["name"]), 32, C["accent"]))
		box.add_child(_label(str(p.get("role", "")), 22, C["muted"], true))
		box.add_child(_label(str(p.get("bio", "")), 26))
		list.add_child(_panel(box, C["surface"]))
	if rows.is_empty():
		list.add_child(_label("No cast list for this volume yet.", 28))
	_open_overlay("cast", _card_overlay("Cast · " + volume_label(volume), list, 32, 80))

func show_questions() -> void:
	var list := _vbox(12)
	for q in library.open_questions(store):
		list.add_child(_panel(_label(str(q["text"]), 28), C["surface"]))
	_open_overlay("questions", _card_overlay("Author Questions", list, 32, 80))

func show_zoom(b: Dictionary) -> void:
	var tex: Texture2D = library.load_texture("plates", str(b["image"]))
	if tex == null:
		return
	var z := ZoomView.new()
	z.setup(tex, str(b.get("caption", "")))
	z.closed.connect(close_overlay)
	_open_overlay("zoom", z)

func show_note(i: int) -> void:
	save_position()
	var ch: Dictionary = volume["chapters"][chapter_index]
	var para := str(ch["blocks"][i].get("text", ""))
	var root := ColorRect.new()
	root.color = C["bg"]
	var col := _vbox(14)
	var head := _hbox()
	head.add_child(_button("Cancel", close_overlay, 28))
	var t := _label("Save Reader Note", 28)
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(t)
	head.add_child(_button("Send", submit_note, 28, true))
	col.add_child(head)
	col.add_child(_label("%s · Chapter %d · %s" % [volume_label(volume), int(ch.get("number", 0)), ch.get("title", "")], 22, C["muted"]))
	col.add_child(_label("Quoted excerpt (trim it if you like)", 24))
	_quote_box = _text_box(para, 340)
	col.add_child(_quote_box)
	col.add_child(_label("Your edit or margin note", 24))
	_note_box = _text_box("", 340)
	_note_box.placeholder_text = "What should change?"
	col.add_child(_note_box)
	var m := _pad(_scroller(col), 24, 16)
	m.set_anchors_preset(PRESET_FULL_RECT)
	root.add_child(m)
	_open_overlay("note", root)

func _text_box(text: String, height: int) -> TextEdit:
	var e := TextEdit.new()
	e.text = text
	e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	e.custom_minimum_size = Vector2(0, height)
	e.add_theme_font_size_override("font_size", 28)
	return e

func submit_note() -> void:
	var ch: Dictionary = volume["chapters"][chapter_index]
	var result: String = notes.add_note(str(volume["id"]), str(ch["id"]), _quote_box.text, _note_box.text)
	match result:
		"empty":
			toast("Write your note first.")
			return
		"error":
			toast("Could not save the note. Please try again.")
			return
		"duplicate":
			close_overlay()
			toast("That note is already saved.")
			return
	close_overlay()
	toast("Note saved to offline queue.")
	var sent: int = await notes.flush()
	if sent > 0:
		toast("Note uploaded.")
	elif notes.pending_count() > 0:
		toast("Note saved. It will send when it can.")

func retry_notes() -> void:
	toast("Sending notes…")
	await notes.flush()
	var left: int = notes.pending_count()
	toast("All notes sent." if left == 0 else "%d still waiting." % left)

func _on_queue_changed() -> void:
	if screen == "shelf" and overlay == null:
		show_shelf()

# ---------------------------------------------------------------- sync
func sync_now() -> void:
	toast("Syncing…")
	_last_sync_ms = Time.get_ticks_msec()
	await notes.flush()
	var r: Dictionary = await sync.run_sync()
	match str(r["index"]):
		"off": toast("Sync is off in this build.")
		"busy": toast("Already syncing.")
		"offline": toast("No connection right now.")
		"error", "bad index": toast("Sync had a problem. Try again later.")
		"none yet": toast("Nothing new yet.")
		_:
			if r["rejected"] > 0:
				toast("Some files did not check out. Your copy is unchanged.")
			elif r["waiting_wifi"] > 0:
				toast("Update waiting for Wi-Fi.")
			elif not r["updated"].is_empty():
				toast("Updated: " + ", ".join(r["updated"]))
			else:
				toast("Everything is up to date.")

func _on_sync_done(r: Dictionary) -> void:
	_covers.clear()
	if screen == "shelf":
		show_shelf()
	elif screen == "reader" and str(volume["id"]) in r["updated"]:
		_stale = true
		# never swap text under an open note sheet; it is applied when the sheet closes
		if overlay_kind != "note":
			if overlay != null:
				close_overlay()   # which applies the update
			else:
				_apply_update()
	elif screen == "settings" and _status_label != null:
		_status_label.text = sync.status_text()

## Reloads the open volume after a sync, staying on the same line.
func _apply_update() -> void:
	if not _stale or screen != "reader":
		return
	_stale = false
	var pos: Dictionary = store.position(str(volume["id"])) if restoring else capture_position()
	volume = library.load_volume(str(volume["id"]))
	chapter_index = _chapter_of(volume, pos)
	_render_reader(pos)
	toast("This volume was just updated.")

# ---------------------------------------------------------------- settings
func show_settings() -> void:
	if screen != "settings":
		save_position()
		_return_to = screen
	close_overlay()
	_clear_screen("settings")
	var list := _vbox(16)
	var head := _hbox()
	head.add_child(_button("‹ Back", go_back))
	var t := _label("Settings", 36)
	t.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(t)
	_root.add_child(_pad(head, 24, 16))

	list.add_child(_label("Theme", 30, C["accent"]))
	var row := _hbox()
	for n in Store.THEMES:
		var b := _button(Kit.NAMES[n], set_theme_name.bind(n), 26, n == store.theme_name())
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(b)
	list.add_child(row)

	list.add_child(_label("Text size: %d" % store.font_size(), 30, C["accent"]))
	var size_row := _hbox()
	for it in [["A-", -1], ["A+", 1]]:
		var b := _button(it[0], step_font.bind(it[1]))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		size_row.add_child(b)
	list.add_child(size_row)
	list.add_child(_label("The lamps were lit along the cliff path.", store.font_size()))

	list.add_child(_label("Sync", 30, C["accent"]))
	list.add_child(_button("Allow cellular sync: " + ("On" if store.cellular_ok() else "Off (Wi-Fi only)"), func():
		store.set_value("cellular_ok", not store.cellular_ok())
		show_settings()))
	list.add_child(_button("Sync Now", sync_now, 28))
	_status_label = _label(sync.status_text(), 24, C["muted"])
	list.add_child(_status_label)

	_pending_label = _label("Notes waiting to send: %d" % notes.pending_count(), 30, C["accent"])
	list.add_child(_pending_label)
	for it in notes.pending():
		var p: Dictionary = it["payload"]
		list.add_child(_label("%s %s: %s" % [p["volume_id"], p["chapter_id"], str(p["note"]).substr(0, 90)], 22, C["muted"]))
	list.add_child(_button("Retry Notes", func():
		await retry_notes()
		if screen == "settings":
			show_settings()))


	list.add_child(_label("App Updates", 30, C["accent"]))
	list.add_child(_button("Check for App Update", check_for_app_update, 28))
	if not app_update().is_empty():
		list.add_child(_update_banner(app_update(), true))
	else:
		list.add_child(_label("You're on the latest version.", 24, C["muted"]))
	list.add_child(_label("Moonlit Reader v%s" % APP_VERSION, 24, C["muted"]))
	scroll = _scroller(_pad(list, 24, 8))
	_root.add_child(scroll)
