class_name Art
## Every picture in the game is a small SVG drawn from code, so there are no image files to manage.

const INK := Color("2b2140")
const COLORS: Array[Color] = [Color("e5383b"), Color("2476ff"), Color("ffc400"), Color("1faa4f"), Color("8b3dff"), Color("ff6fb5"), Color("12c2d4")]
const SHAPES := [ # every colour also has its own shape
	"M-7 -26H7V-7H26V7H7V26H-7V7H-26V-7H-7Z", "M-28 -7H28V7H-28Z", "", "M0 -27L26 18L-26 18Z", "M-18 -18H18V18H-18Z",
	"M0 25C-46 -6 -18 -36 0 -14C18 -36 46 -6 0 25Z", "M25 0L12.500 21.650L-12.500 21.650L-25 0L-12.500 -21.650L12.500 -21.650Z"]
const BADGE := [["#ffffff", "#2b2140"], ["#2b2140", "#ffd23e"], ["#ffd23e", "#2b2140"]] # a lock and its key share a background
const ICONS := {
	back = "M15 5l-7 7 7 7", again = "M19 12a7 7 0 1 1-2.2-5.1M19 3v5h-5", plus = "M12 5v14M5 12h14", find = "M16.500 10.500a6 6 0 1 1-12 0a6 6 0 1 1 12 0M15 15l5 5",
	sound = "M4 9.500v5h3.500L12 18V6L7.500 9.500zM15.500 9a4 4 0 0 1 0 6M18 6.500a8 8 0 0 1 0 11", mute = "M4 9.500v5h3.500L12 18V6L7.500 9.500zM16 9.500l5 5M21 9.500l-5 5"}

static var _made := {}

static func svg(key: String, body: String, w := 128, h := 128, view := "0 0 128 128", scale := 1.0) -> ImageTexture:
	if not _made.has(key):
		var img := Image.new()
		var err := img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%s">%s</svg>' % [w, h, view, body], scale)
		assert(err == OK, "bad picture " + key)
		img.fix_alpha_edges()
		img.generate_mipmaps()
		_made[key] = ImageTexture.create_from_image(img)
	return _made[key]

static func shape_path(i: int) -> String:
	if i != 2: return SHAPES[i]
	var p := PackedStringArray()
	for k in 10:
		var r := 12.0 if k % 2 else 29.0; var a := k * PI / 5 - PI / 2
		p.append("%.2f %.2f" % [cos(a) * r, sin(a) * r])
	return "M" + "L".join(p) + "Z"

static func icon(i: int) -> Texture2D: # flat screw used in boxes and slots
	return svg("icon%d" % i, '<g transform="translate(64 64)"><circle r="62" fill="#2b2140"/><circle r="54" fill="#%s"/><ellipse cx="-14" cy="-30" rx="26" ry="13" transform="rotate(-28 -14 -30)" fill="#fff" fill-opacity=".33"/><path fill="#1f1733" d="%s"/></g>' % [COLORS[i].to_html(false), shape_path(i)])
static func ghost(i: int) -> Texture2D: # shows which screw belongs in a hole
	return svg("ghost%d" % i, '<g transform="translate(64 64)"><circle r="60" fill="#fff" fill-opacity=".42"/><path fill="#2b2140" fill-opacity=".5" d="%s"/></g>' % shape_path(i))
static func head(i: int) -> Texture2D: # top of the 3D screw
	return svg("head%d" % i, '<rect width="128" height="128" fill="#%s"/><g transform="translate(64 64) scale(1.25)"><path fill="#1f1733" d="%s"/></g>' % [COLORS[i].to_html(false), shape_path(i)])
static func mystery() -> Texture2D:
	return svg("mystery", '<rect width="128" height="128" fill="#8d88a6"/><path d="M44 50a20 20 0 1 1 29 18c-7 4-9 7-9 14" fill="none" stroke="#fff" stroke-width="13" stroke-linecap="round"/><circle cx="64" cy="100" r="8" fill="#fff"/>')
static func badge(kind: String, k := 0) -> Texture2D:
	if kind == "ice": return svg("bice", '<circle cx="64" cy="64" r="62" fill="#1d6fc4"/><circle cx="64" cy="64" r="52" fill="#e9f8ff"/>')
	if kind == "chain": return svg("bchain", '<circle cx="64" cy="64" r="62" fill="#2b2140"/><circle cx="64" cy="64" r="53" fill="#fff"/><g transform="translate(64 64) rotate(-40)" fill="none" stroke="#2b2140" stroke-width="11"><ellipse cx="-17" rx="25" ry="15"/><ellipse cx="17" rx="25" ry="15"/></g>')
	var c: Array = BADGE[k % 3]
	var disc := '<circle cx="64" cy="64" r="62" fill="#2b2140"/><circle cx="64" cy="64" r="53" fill="%s"/>' % c[0]
	if kind == "lock": return svg("lock%d" % (k % 3), disc + '<path d="M47 66V54A17 17 0 0 1 81 54V66" fill="none" stroke="%s" stroke-width="11"/><rect x="37" y="60" width="54" height="38" fill="%s"/><circle cx="64" cy="78" r="7" fill="%s"/>' % [c[1], c[1], c[0]])
	return svg("key%d" % (k % 3), disc + '<circle cx="44" cy="64" r="15" fill="none" stroke="%s" stroke-width="11"/><path fill="%s" d="M58 58H106V82H96V70H90V85H80V70H58Z"/>' % [c[1], c[1]])
static func ui(name: String, size := 24, color := "#2b2140") -> Texture2D: # button icons, drawn at 3x for sharp screens
	return svg("ui%s%d%s" % [name, size, color], '<path d="%s" fill="none" stroke="%s" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>' % [ICONS[name], color], 24, 24, "0 0 24 24", size / 24.0 * 3.0)
static func coin() -> Texture2D:
	return svg("coin", '<circle cx="64" cy="64" r="52" fill="#ffc91f" stroke="#e39a00" stroke-width="22"/>')
static func star(got: bool) -> Texture2D:
	return svg("star%s" % got, '<path d="M12 2.500l2.900 6 6.600.800-4.900 4.500 1.300 6.500L12 17.100l-5.900 3.200 1.300-6.500L2.500 9.300l6.600-.800z" fill="%s" stroke="#2b2140" stroke-width="1.500" stroke-linejoin="round"/>' % ("#ffc91f" if got else "#d9d4e3"), 24, 24, "0 0 24 24", 9.0)
static func finger() -> Texture2D:
	return svg("finger", '<path d="M17 33V9a5 5 0 0 1 10 0v15l11 3c4 1 6 4 5 8l-3 14c-1 5-4 8-9 8h-7c-4 0-7-2-9-5L5 38c-2-4 3-8 7-5z" fill="#fff" stroke="#2b2140" stroke-width="3.500" stroke-linejoin="round"/>', 48, 60, "0 0 48 60", 3.0)

## The letters: a rounded system font, so nothing has to be bundled or licensed.
static func font() -> Font:
	if not _made.has("font"):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Arial Rounded MT Bold", "ArialRoundedMTBold", "Trebuchet MS", "Avenir Next", "sans-serif"])
		f.font_weight = 800
		_made.font = f
	return _made.font

static func panel(color: Color, radius: float, drop := 0.0, pad := Vector4.ZERO) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color; s.set_corner_radius_all(int(radius)); s.corner_detail = 10
	if drop > 0.0: s.shadow_color = Color(0, 0, 0, 0.15); s.shadow_size = 1; s.shadow_offset = Vector2(0, drop)
	s.content_margin_left = pad.x; s.content_margin_top = pad.y; s.content_margin_right = pad.z; s.content_margin_bottom = pad.w
	return s
