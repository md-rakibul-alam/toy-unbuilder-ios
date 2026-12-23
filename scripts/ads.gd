class_name Ads
extends Control
## Rewarded adverts. The game only ever calls watch().
## For now it shows a built-in test advert. To earn from real ones, replace the body of watch() with the ad
## plugin's "rewarded" call, and keep the answer: true only if the player watched to the end, false if they
## skipped it or no advert was available.

signal closed
const SECONDS := 5
var _left := 0
var _count := Label.new()
var _button := Button.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT); hide()
	var shade := ColorRect.new(); shade.color = Color(Art.INK, 0.9); shade.set_anchors_preset(PRESET_FULL_RECT); add_child(shade)
	var mid := CenterContainer.new(); mid.set_anchors_preset(PRESET_FULL_RECT); add_child(mid)
	var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", Art.panel(Color.WHITE, 30, 0, Vector4(26, 26, 26, 26))); mid.add_child(card)
	var col := VBoxContainer.new(); col.custom_minimum_size.x = 290; col.add_theme_constant_override("separation", 14); card.add_child(col)
	var tag := UI.ad_tag("Test ad", false); tag.size_flags_horizontal = SIZE_SHRINK_CENTER; col.add_child(tag)
	_count.custom_minimum_size = Vector2(110, 110); _count.size_flags_horizontal = SIZE_SHRINK_CENTER
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count.add_theme_font_size_override("font_size", 54); _count.add_theme_stylebox_override("normal", Art.panel(Color("ffd66b"), 55)); col.add_child(_count)
	col.add_child(UI.text("A real ad will play here", 25)); col.add_child(UI.text("Watch to the end to get 1 extra slot.", 17))
	_button.pressed.connect(func(): closed.emit()); col.add_child(_button)

func _draw_state() -> void:
	_count.text = str(_left) if _left else "OK"
	_button.text = "Skip, no extra slot" if _left else "Get my extra slot"
	UI.style_button(_button, _left == 0, Color("efe8f8"))

func watch() -> bool:
	_left = SECONDS; _draw_state(); show()
	var t := Timer.new(); add_child(t); t.start(1.0)
	t.timeout.connect(func():
		_left -= 1; _draw_state()
		if _left == 0: t.stop())
	await closed
	t.queue_free(); hide()
	return _left == 0
