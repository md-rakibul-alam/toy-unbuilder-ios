class_name UI
extends CanvasLayer
## Everything flat: boxes, slots, buttons, menus, the shelf and messages. It holds no game rules.

signal act(id: String)   ## a button was pressed
signal pick(n: int)      ## a surprise on the shelf was pressed

const INK := Art.INK
const SOFT := Color("efe8f8")
var top := 0.0           ## space kept free for the notch
var bottom := 0.0        ## and for the home bar
var size := Vector2(390, 844)
var width := 390.0       ## of the column that holds all controls

var root := Control.new()
var hud: Control; var tools: Control; var home: Control; var shelf: Control
var boxes: Array[BoxView] = []; var slots: SlotsView; var fly_layer: Control
var win: PanelContainer; var lose: PanelContainer; var ads: Ads
var progress: Panel; var wallet: PanelContainer; var coins: Label; var snd: Button; var hint: Button; var extra: Button; var cont: Button
var finger: TextureRect
var w := {}              ## the other widgets, by name
var pictures := {}       ## shelf pictures by level: Array[TextureRect]
var _bubble_time := 0.0
var _anims := {}

## ---------------------------------------------------------------- building blocks
static func text(s: String, px: int, color := INK) -> Label:
	var l := Label.new()
	l.text = s; l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", px); l.add_theme_color_override("font_color", color); l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
static func style_button(b: Button, big: bool, soft := Color.WHITE) -> void:
	b.focus_mode = Control.FOCUS_NONE
	var fill := INK if big else soft; var ink := Color.WHITE if big else INK
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var down: bool = "pressed" in state
		var s := Art.panel(fill, 22 if big else 18, 1.0 if down else (6.0 if big else 4.0), Vector4(14, 15, 14, 15) if big else Vector4(14, 11, 14, 11))
		if state == "disabled": s.bg_color.a = 0.45
		if down: s.expand_margin_top = -3; s.expand_margin_bottom = 3
		b.add_theme_stylebox_override(state, s)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]: b.add_theme_color_override(c, ink)
	b.add_theme_color_override("font_disabled_color", Color(ink, 0.45))
	b.add_theme_font_size_override("font_size", 22 if big else 16)
static func ad_tag(s := "Ad", light := false) -> Label:
	var l := text(s, 13, INK if light else Color.WHITE)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.add_theme_stylebox_override("normal", Art.panel(Color.WHITE if light else INK, 8, 0, Vector4(8, 3, 8, 3)))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l
func _button(id: String, label: String, big := false, soft := Color.WHITE) -> Button:
	var b := Button.new(); b.text = label; style_button(b, big, soft)
	b.pressed.connect(func(): act.emit(id))
	w[id] = b
	return b
func _round(id: String, icon: String, d := 46.0) -> Button:
	var b := _button(id, "")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]: b.add_theme_stylebox_override(state, Art.panel(Color.WHITE, d / 2, 1.0 if "pressed" in state else 4.0))
	b.size = Vector2(d, d); b.custom_minimum_size = b.size
	b.icon = Art.ui(icon); b.expand_icon = true; b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 24)
	return b
static func _pic(t: Texture2D, d: float) -> TextureRect:
	var r := TextureRect.new(); r.texture = t; r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(d, d); r.size = r.custom_minimum_size; r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return r
## A button holding an icon, words, and a price: either coins or an "Ad" tag.
func _priced(id: String, icon: String, label: String, price: int, big := false) -> Button:
	var b := _button(id, "", big); var ink := Color.WHITE if big else INK
	var mid := CenterContainer.new(); mid.set_anchors_preset(Control.PRESET_FULL_RECT); mid.mouse_filter = Control.MOUSE_FILTER_IGNORE; b.add_child(mid)
	var row := HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_theme_constant_override("separation", 6); mid.add_child(row)
	if icon != "": row.add_child(_pic(Art.ui(icon), 22))
	var t := text(label, 22 if big else 14, ink); t.autowrap_mode = TextServer.AUTOWRAP_OFF; row.add_child(t)
	var coin := _pic(Art.coin(), 19); row.add_child(coin)
	var n := text(str(price), 22 if big else 14, ink); n.autowrap_mode = TextServer.AUTOWRAP_OFF; row.add_child(n)
	var tag := ad_tag("Ad", big); tag.hide(); row.add_child(tag)
	b.set_meta("price", [coin, n, tag])
	b.custom_minimum_size.y = 60 if big else 54
	return b
func set_price(b: Button, by_coins: bool) -> void:
	var p: Array = b.get_meta("price")
	p[0].visible = by_coins; p[1].visible = by_coins; p[2].visible = not by_coins
func _group() -> Control:
	var c := Control.new(); c.mouse_filter = Control.MOUSE_FILTER_IGNORE; c.set_anchors_preset(Control.PRESET_FULL_RECT); root.add_child(c)
	return c

## One box with its three holes.
class BoxView extends Control:
	var color := -1
	var filled := [-1, -1, -1]
	var pop := [1.0, 1.0, 1.0]
	var lid := 0.0
	func _init() -> void:
		custom_minimum_size = Vector2(138, 66); size = custom_minimum_size; pivot_offset = size / 2; mouse_filter = MOUSE_FILTER_IGNORE
		texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	func hole(k: int) -> Vector2: return Vector2(28 + 41 * k, 32)
	func reset(c: int) -> void:
		color = c; filled = [-1, -1, -1]; lid = 0.0; position.y = 0; rotation = 0; scale = Vector2.ONE; visible = c >= 0; queue_redraw()
	func _draw() -> void:
		if color < 0: return
		var c: Color = Art.COLORS[color]
		draw_style_box(Art.panel(c.darkened(0.14), 18, 5), Rect2(Vector2.ZERO, size))
		draw_style_box(Art.panel(c, 18), Rect2(0, 0, size.x, size.y - 7))
		for k in 3:
			var p := hole(k)
			draw_circle(p, 17, Color(0, 0, 0, 0.24), true, -1, true)
			if filled[k] < 0: draw_texture_rect(Art.ghost(color), Rect2(p - Vector2(11, 11), Vector2(22, 22)), false)
			else:
				var r: float = 17.0 * pop[k]
				draw_texture_rect(Art.icon(filled[k]), Rect2(p - Vector2(r, r), Vector2(r, r) * 2), false)
		if lid > 0.0: draw_style_box(Art.panel(c.lightened(0.14), 18), Rect2(-4, -4, size.x + 8, 74 * lid))

## The row of spare slots.
class SlotsView extends Control:
	var items: Array = []     ## colour, or -1
	var pop: Array = []
	var grow: Array = []
	var tight := false
	func _init() -> void: mouse_filter = MOUSE_FILTER_IGNORE; texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	func reset(colors: Array) -> void:
		items = colors; pop = colors.map(func(_c): return 1.0); grow = pop.duplicate(); _fit()
	func add() -> void: items.append(-1); pop.append(1.0); grow.append(0.0); _fit()
	func _fit() -> void:
		var mid := position.x + size.x / 2
		size = Vector2(18 + items.size() * 42 - 6, 54); position.x = mid - size.x / 2; queue_redraw()
	func slot(k: int) -> Vector2: return Vector2(9 + 18 + 42 * k, 27)
	func _process(_d: float) -> void:
		if tight: queue_redraw()
	func _draw() -> void:
		var bg := Color(Art.INK, 0.7)
		if tight: bg = bg.lerp(Color("e5383bdd"), 0.5 - 0.5 * cos(Time.get_ticks_msec() / 1000.0 * TAU))
		draw_style_box(Art.panel(bg, 18), Rect2(Vector2.ZERO, size))
		for k in items.size():
			var p := slot(k); var r: float = 17.0 * grow[k]
			draw_circle(p, r, Color(1, 1, 1, 0.13), true, -1, true)
			for d in 12: draw_arc(p, r, d * TAU / 12, (d + 0.55) * TAU / 12, 5, Color(1, 1, 1, 0.47), 2.0, true)
			if items[k] >= 0:
				var s: float = 18.0 * pop[k]
				draw_texture_rect(Art.icon(items[k]), Rect2(p - Vector2(s, s), Vector2(s, s) * 2), false)

## ---------------------------------------------------------------- all screens
func _ready() -> void:
	var th := Theme.new(); th.default_font = Art.font(); th.default_font_size = 16; th.set_color("font_color", "Label", INK)
	root.theme = th; root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(root)

	home = _group()
	w.title = Control.new(); w.title.mouse_filter = Control.MOUSE_FILTER_IGNORE; home.add_child(w.title)
	for k in 2:
		var l := text(["Toy", "Unbuilder"][k], 60, Color.WHITE); l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.add_theme_color_override("font_outline_color", INK); l.add_theme_constant_override("outline_size", 18)
		l.size = Vector2(360, 70); l.position = Vector2(-180, 52 * k); l.pivot_offset = l.size / 2; l.rotation_degrees = [-5, 2][k]
		w.title.add_child(l)
	w.foot = VBoxContainer.new(); w.foot.add_theme_constant_override("separation", 13); w.foot.mouse_filter = Control.MOUSE_FILTER_IGNORE; home.add_child(w.foot)
	w.who = text("", 18); w.who.autowrap_mode = TextServer.AUTOWRAP_OFF; w.who.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	w.who.add_theme_stylebox_override("normal", Art.panel(Color(1, 1, 1, 0.8), 16, 0, Vector4(14, 8, 14, 8))); w.foot.add_child(w.who)
	w.foot.add_child(_button("play", "Take it apart", true)); w.foot.add_child(_button("shelf", "My shelf"))

	hud = _group()
	hud.add_child(_round("back", "back")); hud.add_child(_round("again", "again"))
	w.track = Panel.new(); w.track.add_theme_stylebox_override("panel", Art.panel(Color(1, 1, 1, 0.53), 11)); w.track.mouse_filter = Control.MOUSE_FILTER_IGNORE; hud.add_child(w.track)
	progress = Panel.new(); progress.add_theme_stylebox_override("panel", Art.panel(Color.WHITE, 11)); progress.mouse_filter = Control.MOUSE_FILTER_IGNORE; w.track.add_child(progress)
	w.secret = text("?", 22, Color.WHITE); w.secret.add_theme_stylebox_override("normal", Art.panel(INK, 12)); w.secret.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	w.secret.size = Vector2(40, 40); w.secret.pivot_offset = Vector2(20, 20); w.secret.rotation_degrees = 8; hud.add_child(w.secret)
	w.boxrow = Control.new(); w.boxrow.mouse_filter = Control.MOUSE_FILTER_IGNORE; hud.add_child(w.boxrow)
	for k in 2:
		var b := BoxView.new(); b.position.x = -144 + 150 * k; w.boxrow.add_child(b); boxes.append(b)
	slots = SlotsView.new(); hud.add_child(slots)

	tools = _group()
	hint = _priced("hint", "find", "Find a screw", 10); extra = _priced("extra", "plus", "Extra slot", 100)
	tools.add_child(hint); tools.add_child(extra)

	wallet = PanelContainer.new(); wallet.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(wallet)
	wallet.add_theme_stylebox_override("panel", Art.panel(Color.WHITE, 22, 4, Vector4(12, 6, 16, 6)))
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 6); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; wallet.add_child(row); row.add_child(_pic(Art.coin(), 22))
	coins = text("0", 18); coins.autowrap_mode = TextServer.AUTOWRAP_OFF; row.add_child(coins)
	snd = _round("snd", "sound"); root.add_child(snd)

	w.tip = text("", 17, Color.WHITE); w.tip.add_theme_stylebox_override("normal", Art.panel(INK, 18, 0, Vector4(18, 10, 18, 10))); w.tip.hide(); root.add_child(w.tip)
	w.bubble = text("", 17); w.bubble.add_theme_stylebox_override("normal", Art.panel(Color.WHITE, 20, 4, Vector4(18, 10, 18, 10))); w.bubble.hide(); root.add_child(w.bubble)
	w.bubble.draw.connect(func():
		var m: Vector2 = w.bubble.size; w.bubble.draw_colored_polygon(PackedVector2Array([Vector2(m.x / 2 - 9, m.y - 1), Vector2(m.x / 2 + 9, m.y - 1), Vector2(m.x / 2, m.y + 9)]), Color.WHITE))
	w.combo = text("", 40, Color.WHITE); w.combo.autowrap_mode = TextServer.AUTOWRAP_OFF; w.combo.add_theme_color_override("font_outline_color", INK); w.combo.add_theme_constant_override("outline_size", 14)
	w.combo.modulate.a = 0; root.add_child(w.combo)
	finger = _pic(Art.finger(), 48); finger.size = Vector2(48, 60); finger.pivot_offset = Vector2(12, 0); finger.hide(); root.add_child(finger)
	fly_layer = _group()

	win = _sheet(); var v: VBoxContainer = win.get_child(0)
	w.stars = Control.new(); w.stars.mouse_filter = Control.MOUSE_FILTER_IGNORE; w.stars.custom_minimum_size.y = 24; v.add_child(w.stars)
	w.lead = text("", 17); w.prize = text("", 31); w.story = text("", 17); w.gain = text("", 16)
	for l in [w.lead, w.prize, w.story, w.gain]: v.add_child(l)
	v.add_child(_button("next", "Next toy", true)); v.add_child(_button("replay", "Try for 3 stars", false, SOFT))
	for k in 3:
		var s := _pic(Art.star(false), 72 if k != 1 else 86); s.pivot_offset = s.size / 2; w.stars.add_child(s); w["star%d" % k] = s
	lose = _sheet(); v = lose.get_child(0)
	w.near = text("", 17); v.add_child(text("All jammed up!", 31)); v.add_child(w.near)
	cont = _priced("cont", "", "Add 1 slot", 100, true); v.add_child(cont); v.add_child(_button("retry", "Start this toy again", false, SOFT))

	_make_shelf()
	ads = Ads.new(); root.add_child(ads)

func _sheet() -> PanelContainer:
	var p := PanelContainer.new(); var s := Art.panel(Color.WHITE, 34, 0, Vector4(26, 24, 26, 28)); s.corner_radius_bottom_left = 0; s.corner_radius_bottom_right = 0
	s.expand_margin_bottom = 60 # so that the bounce never shows what is behind
	p.add_theme_stylebox_override("panel", s); p.hide(); root.add_child(p)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 11); p.add_child(v)
	return p

## Puts everything in place for this screen size.
func layout(screen: Vector2, notch: float, bar: float, playing: bool) -> void:
	size = screen; top = notch; bottom = bar; width = minf(size.x, 460)
	var mid := size.x / 2; var l := mid - width / 2; var r := mid + width / 2
	w.title.position = Vector2(mid, top + 74)
	w.foot.size = Vector2(minf(340, size.x - 40), 0); w.foot.position = Vector2(mid - w.foot.size.x / 2, size.y - bottom - 30 - w.foot.get_combined_minimum_size().y)
	w.back.position = Vector2(l + 12, top + 10); w.again.position = Vector2(r - 58, top + 10)
	w.track.position = Vector2(l + 68, top + 22); w.track.size = Vector2(width - 150, 22); progress.size.y = 22
	w.secret.position = Vector2(l + 68 + width - 150 - 28, top + 13)
	w.boxrow.position = Vector2(mid, top + 70); slots.position.x = mid - slots.size.x / 2; slots.position.y = top + 148
	for k in 2:
		var b: Button = [hint, extra][k]; b.size = Vector2((width - 34) / 2, 54); b.position = Vector2(l + 12 + k * (b.size.x + 10), size.y - bottom - 72)
	wallet.reset_size()
	wallet.position = Vector2(r - 12 - wallet.size.x, size.y - bottom - 128 if playing else top + 12)
	snd.position = Vector2(l + 12, size.y - bottom - 132 if playing else top + 10)
	w.shelf_box.offset_left = maxf(12, mid - 340); w.shelf_box.offset_right = -w.shelf_box.offset_left; w.shelf_box.offset_top = top + 12
	for p in [win, lose]:
		if p.visible: place_sheet(p)

func place_sheet(p: PanelContainer) -> void: # stands on the bottom edge and grows upwards as its words need
	(p.get_theme_stylebox("panel") as StyleBoxFlat).content_margin_bottom = 26 + bottom
	p.anchor_top = 1; p.anchor_bottom = 1; p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_left = size.x / 2 - width / 2; p.offset_right = p.offset_left + width; p.offset_top = 0; p.offset_bottom = 0
	if p == win:
		for k in 3: w["star%d" % k].position = Vector2(width / 2 - 26 + [-119, -43, 47][k], [-68, -86, -68][k])
func open_sheet(p: PanelContainer) -> float:
	p.modulate.a = 0; p.show(); place_sheet(p)
	for k in 3: await get_tree().process_frame # wrapped words need a moment before their height is right
	var h := p.size.y; p.modulate.a = 1
	_anim(p).tween_method(func(y): p.offset_top = y; p.offset_bottom = y, h, 0.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return h
func _anim(n: Object) -> Tween:
	if _anims.has(n) and _anims[n].is_valid(): _anims[n].kill()
	_anims[n] = create_tween()
	return _anims[n]

func star(k: int) -> void:
	var s: TextureRect = w["star%d" % k]; s.texture = Art.star(true); s.scale = Vector2.ZERO; s.rotation = -PI / 2
	var t := _anim(s).set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(s, "scale", Vector2.ONE, 0.5); t.tween_property(s, "rotation", 0.0, 0.5)
func clear_stars() -> void:
	for k in 3: w["star%d" % k].texture = Art.star(false)

func set_progress(part: float, now := false) -> void:
	var to: float = maxf(22, w.track.size.x * part)
	if now: _anim(progress).tween_property(progress, "size:x", to, 0.001)
	else: _anim(progress).tween_property(progress, "size:x", to, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _wrap(l: Label, s: String, most: float) -> void: # as narrow as the words allow
	var px := l.get_theme_font_size("font_size"); var wide := Art.font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 40
	l.text = s; l.size = Vector2(minf(most, wide), 0); l.size.y = l.get_minimum_size().y
func say(s: String, y: float) -> void:
	var b: Label = w.bubble; _wrap(b, s, minf(310, size.x * 0.82)); b.show(); b.queue_redraw()
	b.position = Vector2(size.x / 2 - b.size.x / 2, y); b.pivot_offset = b.size / 2; b.scale = Vector2.ONE * 0.4
	_anim(b).tween_property(b, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_bubble_time = 2.1
func tip(s: String) -> void:
	var t: Label = w.tip; t.visible = s != ""
	if s == "": return
	_wrap(t, s, minf(330, size.x * 0.74)); t.position = Vector2(size.x / 2 - t.size.x / 2, size.y - bottom - 146 - t.size.y)
func shout(s: String, big := false) -> void:
	var c: Label = w.combo; c.text = s; c.size = c.get_minimum_size(); c.pivot_offset = c.size / 2
	var at := Vector2(size.x / 2, size.y * 0.46) - c.size / 2; var k := 1.25 if big else 1.0
	c.position = at; c.scale = Vector2.ONE * 0.4; c.rotation_degrees = -8; c.modulate.a = 0
	var t := _anim(c)
	t.tween_property(c, "modulate:a", 1.0, 0.2); t.parallel().tween_property(c, "scale", Vector2.ONE * k, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT); t.parallel().tween_property(c, "rotation_degrees", -4.0, 0.2)
	t.tween_property(c, "position:y", at.y - 14, 0.42)
	t.tween_property(c, "position:y", at.y - 46, 0.28); t.parallel().tween_property(c, "modulate:a", 0.0, 0.28)
func shake_slots() -> void:
	var x := size.x / 2 - slots.size.x / 2; var t := _anim(slots)
	for d in [-7, 7, -4, 0]: t.tween_property(slots, "position:x", x + d, 0.055)
func bump_wallet() -> void:
	wallet.pivot_offset = wallet.size / 2; var t := _anim(wallet)
	t.tween_property(wallet, "scale", Vector2.ONE * 1.15, 0.1); t.tween_property(wallet, "scale", Vector2.ONE, 0.1)
func set_coins(n: int) -> void:
	coins.text = str(n); var r := wallet.position.x + wallet.size.x; wallet.reset_size(); wallet.position.x = r - wallet.size.x
func _process(dt: float) -> void:
	if _bubble_time > 0:
		_bubble_time -= dt
		if _bubble_time <= 0: w.bubble.hide()
	if finger.visible: finger.scale = Vector2.ONE * (1.04 + 0.04 * sin(Time.get_ticks_msec() / 111.0))

## ---------------------------------------------------------------- the shelf
func _make_shelf() -> void:
	shelf = _group(); shelf.hide()
	var bg := ColorRect.new(); bg.color = Color("ffcf87"); bg.set_anchors_preset(Control.PRESET_FULL_RECT); shelf.add_child(bg)
	var col := VBoxContainer.new(); col.set_anchors_preset(Control.PRESET_FULL_RECT); col.add_theme_constant_override("separation", 12); shelf.add_child(col); w.shelf_box = col
	var head := HBoxContainer.new(); head.add_theme_constant_override("separation", 14); col.add_child(head); head.add_child(_round("home", "back"))
	var t := text("My shelf", 30); t.autowrap_mode = TextServer.AUTOWRAP_OFF; head.add_child(t)
	w.scroll = ScrollContainer.new(); w.scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; w.scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	w.scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER; w.scroll.scroll_deadzone = 10; col.add_child(w.scroll)
	w.rows = VBoxContainer.new(); w.rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL; w.rows.add_theme_constant_override("separation", 4); w.scroll.add_child(w.rows)

## rows: [{title, items: [{n, picture, found, open, stars, label}]}]
func fill_shelf(rows: Array) -> void:
	for c in w.rows.get_children(): c.free()
	pictures.clear(); var pic := clampf(size.x / 4 - 12, 80, 150)
	for r in rows:
		var h := text(r.title, 18); h.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT; w.rows.add_child(h)
		var g := GridContainer.new(); g.columns = 4; g.size_flags_horizontal = Control.SIZE_EXPAND_FILL; w.rows.add_child(g)
		for it in r.items:
			var b := Button.new(); b.flat = true; b.focus_mode = Control.FOCUS_NONE; b.disabled = not it.open; b.mouse_filter = Control.MOUSE_FILTER_PASS
			b.custom_minimum_size.y = pic + (46 if it.found else 22); b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			b.pressed.connect(func(): pick.emit(it.n)); g.add_child(b)
			var v := VBoxContainer.new(); v.set_anchors_preset(Control.PRESET_FULL_RECT); v.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_theme_constant_override("separation", 0); b.add_child(v)
			var p := _pic(null, pic); v.add_child(p)
			if not it.found: p.modulate = Color(0, 0, 0, 0.22)
			if not pictures.has(it.picture): pictures[it.picture] = []
			pictures[it.picture].append(p)
			if it.found:
				var s := HBoxContainer.new(); s.alignment = BoxContainer.ALIGNMENT_CENTER; s.add_theme_constant_override("separation", 0); s.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(s)
				for k in 3: s.add_child(_pic(Art.star(k < it.stars), 17))
			var l := text(it.label, 12); l.add_theme_constant_override("line_spacing", -2); v.add_child(l)
		var plank := Panel.new(); plank.add_theme_stylebox_override("panel", Art.panel(Color("a8683a"), 6, 6)); plank.custom_minimum_size.y = 15; plank.mouse_filter = Control.MOUSE_FILTER_IGNORE; w.rows.add_child(plank)
		var gap := Control.new(); gap.custom_minimum_size.y = 18; gap.mouse_filter = Control.MOUSE_FILTER_IGNORE; w.rows.add_child(gap)
