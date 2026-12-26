extends Control
## Fullscreen plate viewer: 1x / 1.5x / 2x / 3x buttons, drag to pan, two-finger pinch.

signal closed()

const MIN_Z := 1.0
const MAX_Z := 4.0

var zoom := 1.0
var pan := Vector2.ZERO
var area: Control
var pic: TextureRect
var _touches := {}
var _pinch_dist := 0.0

func setup(texture: Texture2D, caption: String) -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.03)
	bg.set_anchors_preset(PRESET_FULL_RECT)
	add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_preset(PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 10)
	add_child(col)
	area = Control.new()
	area.clip_contents = true
	area.size_flags_vertical = SIZE_EXPAND_FILL
	area.resized.connect(_apply)
	col.add_child(area)
	pic = TextureRect.new()
	pic.texture = texture
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	pic.mouse_filter = MOUSE_FILTER_IGNORE
	area.add_child(pic)
	var cap := Label.new()
	cap.text = caption
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_override("font", preload("res://assets/fonts/Literata-Italic.ttf"))
	cap.add_theme_color_override("font_color", Color(0.9, 0.87, 0.82))
	col.add_child(cap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	for z in [1.0, 1.5, 2.0, 3.0]:
		_button(row, str(z).trim_suffix(".0") + "x", func(): set_zoom(z))
	_button(row, "Close", func(): closed.emit())

func _button(row: Control, text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 100)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.pressed.connect(action)
	row.add_child(b)

func set_zoom(z: float, focus := Vector2.INF) -> void:
	var old := zoom
	zoom = clampf(z, MIN_Z, MAX_Z)
	if focus != Vector2.INF:
		var from_center := focus - area.size / 2.0
		pan = from_center - (from_center - pan) * (zoom / old)
	_apply()

func pan_by(delta: Vector2) -> void:
	pan += delta
	_apply()

func _apply() -> void:
	if pic == null or pic.texture == null:
		return
	var tex := pic.texture.get_size()
	var fit := minf(area.size.x / tex.x, area.size.y / tex.y)
	var shown := tex * fit * zoom
	var limit := ((shown - area.size) / 2.0).max(Vector2.ZERO)
	pan = pan.clamp(-limit, limit)
	pic.size = shown
	pic.position = (area.size - shown) / 2.0 + pan

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed and area.get_global_rect().has_point(event.position):
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		_pinch_dist = _distance()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = event.position
		if _touches.size() >= 2:
			var d := _distance()
			if _pinch_dist > 0.0 and d > 0.0:
				var keys := _touches.keys()
				var mid: Vector2 = (_touches[keys[0]] + _touches[keys[1]]) / 2.0
				set_zoom(zoom * d / _pinch_dist, mid - area.global_position)
			_pinch_dist = d
		else:
			pan_by(event.relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMagnifyGesture:
		set_zoom(zoom * event.factor, event.position - area.global_position)
		get_viewport().set_input_as_handled()

func _distance() -> float:
	if _touches.size() < 2:
		return 0.0
	var keys := _touches.keys()
	return (_touches[keys[0]] as Vector2).distance_to(_touches[keys[1]])
