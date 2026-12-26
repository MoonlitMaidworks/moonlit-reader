extends Control
## Opening splash: Opening splash image (and the short clip over it, when assets/splash/splash_anim.ogv
## exists), the series title in the dark lower third, then a fade to the bookshelf. Tap to skip.

signal finished()

const PICTURE := preload("res://assets/splash/splash_1080x2400.png")
const ANIM_PATH := "res://assets/splash/splash_anim.ogv"
const SERIF := preload("res://assets/fonts/Literata.ttf")
const SERIF_ITALIC := preload("res://assets/fonts/Literata-Italic.ttf")
const BG := Color("#12141b")
const CREAM := Color("#f3e9d2")
const GOLD := Color("#b9a678")
const HOLD_S := 1.7
const FADE_S := 0.45
const CLIP_LIMIT_S := 12.0    # safety net if a clip never reports that it finished
const TEXT_TOP := 1490.0 / 2400.0

var anim_path := ANIM_PATH
var picture: TextureRect
var video: VideoStreamPlayer
var title_box: VBoxContainer
var _title: Label
var _mark: Label
var _age := 0.0
var _closing := false
var _done := false

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(bg)
	picture = TextureRect.new()
	picture.texture = PICTURE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(picture)
	_start_clip()
	title_box = VBoxContainer.new()
	title_box.mouse_filter = MOUSE_FILTER_IGNORE
	title_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(title_box)
	_title = _line("Moonlit\nReader", _bold(SERIF_ITALIC), CREAM)
	_mark = _line("MoonlitMaidworks", SERIF, GOLD)
	resized.connect(_layout)
	_layout()

static func _bold(font: Font) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = font
	v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 650}
	return v

func _line(text: String, font: Font, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = MOUSE_FILTER_IGNORE
	title_box.add_child(l)
	return l

func _start_clip() -> void:
	if not (ResourceLoader.exists(anim_path) or FileAccess.file_exists(anim_path)):
		return
	var stream := VideoStreamTheora.new()
	stream.file = anim_path
	video = VideoStreamPlayer.new()
	video.stream = stream
	video.expand = true
	video.mouse_filter = MOUSE_FILTER_IGNORE
	video.modulate.a = 0.0   # the still stays visible until the first frame is up
	video.finished.connect(close)
	add_child(video)
	video.play()
	if not video.is_playing():   # unreadable clip: behave as if there were none
		remove_child(video)
		video.queue_free()
		video = null

## The still, fitted to the screen without stretching.
func picture_rect() -> Rect2:
	return _fit(PICTURE.get_size())

func _fit(native: Vector2) -> Rect2:
	var k := minf(size.x / native.x, size.y / native.y)
	return Rect2((size - native * k) / 2.0, native * k)

func _layout() -> void:
	if title_box == null:
		return
	var r := picture_rect()
	picture.position = r.position
	picture.size = r.size
	var k := r.size.x / 720.0
	_title.add_theme_font_size_override("font_size", int(68 * k))
	_mark.add_theme_font_size_override("font_size", int(28 * k))
	title_box.add_theme_constant_override("separation", int(22 * k))
	title_box.position = Vector2(r.position.x, r.position.y + r.size.y * TEXT_TOP)
	title_box.size = Vector2(r.size.x, 0)

func _process(delta: float) -> void:
	# a slow first frame (app start-up) must not eat the hold time
	_age += minf(delta, 0.1)
	if video != null:
		var tex := video.get_video_texture()
		if tex != null and tex.get_width() > 0 and video.stream_position > 0.0:
			var r := _fit(tex.get_size())
			video.position = r.position
			video.size = r.size
			video.modulate.a = 1.0
		if _age >= CLIP_LIMIT_S:
			close()
	elif _age >= HOLD_S:
		close()

## Fade to the bookshelf.
func close() -> void:
	if _closing:
		return
	_closing = true
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_S)
	tween.tween_callback(skip)

## Gone right now.
func skip() -> void:
	if _done:
		return
	_done = true
	if video != null:
		video.stop()
	visible = false
	finished.emit()
	queue_free()

func _gui_input(event: InputEvent) -> void:
	# Act on the mouse release (touches are emulated as mouse) so the tap cannot reach the shelf.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if not event.pressed:
			skip()
