extends RefCounted
## Colors and the shared Theme for Dark, Warm Paper and Light.

const SERIF := preload("res://assets/fonts/Literata.ttf")
const SERIF_ITALIC := preload("res://assets/fonts/Literata-Italic.ttf")

const PALETTES := {
	"dark": {"bg": Color("#161412"), "surface": Color("#23201d"), "text": Color("#e9e2d8"), "muted": Color("#a89f93"),
		"accent": Color("#6fb8a8"), "on_accent": Color("#10211d"), "border": Color("#3a352f"), "alert": Color("#3a2f1c"), "amber": Color("#e0b060")},
	"paper": {"bg": Color("#f4ead6"), "surface": Color("#fbf4e4"), "text": Color("#3b2f22"), "muted": Color("#7a6a55"),
		"accent": Color("#2f6f62"), "on_accent": Color("#fbf4e4"), "border": Color("#ddccab"), "alert": Color("#f0dcae"), "amber": Color("#8a5a12")},
	"light": {"bg": Color("#fafaf8"), "surface": Color("#ffffff"), "text": Color("#1d1c1a"), "muted": Color("#66625c"),
		"accent": Color("#24685b"), "on_accent": Color("#ffffff"), "border": Color("#dedbd5"), "alert": Color("#fdf0cc"), "amber": Color("#8a5a00")},
}
const NAMES := {"dark": "Dark", "paper": "Warm Paper", "light": "Light"}

static func weight(font: Font, wght: int) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = font
	v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): wght}
	return v

static func box(color: Color, border := Color(0, 0, 0, 0), radius := 16, pad := 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	if border.a > 0:
		s.border_color = border
		s.set_border_width_all(2)
	return s

static func build(name: String) -> Theme:
	var c: Dictionary = PALETTES[name]
	var t := Theme.new()
	t.default_font = SERIF
	t.default_font_size = 28
	t.set_color("font_color", "Label", c["text"])
	t.set_color("default_color", "RichTextLabel", c["text"])
	t.set_font("normal_font", "RichTextLabel", SERIF)
	t.set_font("italics_font", "RichTextLabel", SERIF_ITALIC)
	t.set_font("bold_font", "RichTextLabel", weight(SERIF, 700))
	t.set_font("bold_italics_font", "RichTextLabel", weight(SERIF_ITALIC, 700))
	for type in ["Button", "LineEdit", "TextEdit"]:
		for n in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			t.set_color(n, type, c["text"])
	t.set_stylebox("normal", "Button", box(c["surface"], c["border"], 14, 12))
	t.set_stylebox("hover", "Button", box(c["surface"], c["border"], 14, 12))
	t.set_stylebox("pressed", "Button", box(c["border"], c["accent"], 14, 12))
	t.set_stylebox("disabled", "Button", box(c["bg"], c["border"], 14, 12))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_disabled_color", "Button", c["muted"])
	for type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, box(c["surface"], c["border"], 12, 14))
		t.set_stylebox("focus", type, box(Color(0, 0, 0, 0), c["accent"], 12, 14))
		t.set_color("caret_color", type, c["accent"])
		t.set_color("font_placeholder_color", type, c["muted"])
		t.set_color("selection_color", type, Color(c["accent"], 0.35))
	var bar := box(Color(c["muted"], 0.45), Color(0, 0, 0, 0), 4, 0)
	bar.content_margin_left = 4
	bar.content_margin_right = 4
	for n in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(n, "VScrollBar", bar)
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	t.set_stylebox("background", "ProgressBar", box(c["border"], Color(0, 0, 0, 0), 5, 0))
	t.set_stylebox("fill", "ProgressBar", box(c["accent"], Color(0, 0, 0, 0), 5, 0))
	return t
