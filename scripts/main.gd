extends Node
## The game itself: the 3D toy, touch, animations and the flow between screens.
## Rules are in rules.gd, flat graphics in ui.gd, toys and levels in data/.

const SCREW_R := 0.2
const SLOT_COINS := 100
const HINT_COINS := 10
const WORDS := ["Nice!", "Smooth!", "Screwtastic!", "Unstoppable!", "Toy wizard!"]
const NEW := { # shown once, when a twist first turns up
	locks = "Take out the screw with the key to open the lock.", mystery = "Take a screw from the same part to reveal the ? colours.",
	ice = "Frozen screws melt after you take out enough other screws.", chains = "Chained screws come out together, so make room for two.",
	snaps = "Lids open and shut each time you take a screw.", slots = "Careful, there are only 4 spare slots here.", stack = "Some screws sit on top of another screw."}

## Something that will be finished later, and that several things can wait for.
class Job:
	signal fired
	var done := false
	var value: Variant = null
	func finish(v: Variant = null) -> void:
		if done: return
		done = true; value = v; fired.emit()
	func wait() -> Variant:
		if not done: await fired
		return value

var save := {level = 0, coins = 60, stars = {}, sound = true, seen = {}}
var save_file := "user://save.json"
var ui := UI.new()
var sound := Sound.new()
var cam := Camera3D.new()
var pivot := Node3D.new()
var back := ShaderMaterial.new()

# the toy being played
var run := 0                 ## goes up with every toy, so that old animations know they are over
var mode := "home"           ## home, play, ending, reveal, won, shelf
var n := 0
var def: Dictionary; var lv: Dictionary; var game: Rules
var root: Node3D; var prize: Node3D
var parts := {}              ## id -> {node, out}
var heads: Array = []        ## one dictionary per screw
var meshes: Array = []       ## everything a tap can hit
var badges: Array = []; var worn: Array = []; var links: Array = []; var eyes: Array = []
var cy := 0.0
var combo := 0; var last_tap := -99.0; var earned := 0
var coin_slot := false; var ad_slot := false; var busy := false; var ad_on := false
var box_ready: Array = []; var slot_ready := {}; var in_box: Array = []; var jobs: Array = []

# camera and motion
var yaw := 0.5; var pitch := 0.18; var vy := 0.0; var vp := 0.0; var zoom := 1.0
var dist := 0.0; var want := 10.0; var shift := 0.0; var shake := 0.0; var clock := 0.0; var blink := 2.0; var idle := 0.0
var tweens: Array = []; var loose: Array = []
var pointing := -1; var lesson := 0
var ptr := {}; var moved := 0.0; var pinch := 0.0
var size := Vector2(390, 844); var slow := 0
var thumbs := {}; var drawing := false

var steel := _mat(Color("d8d5e6"), 0.3, 0.8)
var washer_mat := _mat(Art.INK, 0.6)
var head_mats: Array = range(7).map(func(i): return [_mat(Art.COLORS[i], 0.3), _mat(Color.WHITE, 0.35, 0.0, Art.head(i))])
var secret_mats := [_mat(Color("8d88a6"), 0.3), _mat(Color.WHITE, 0.35, 0.0, Art.mystery())]
var ice_mat := _mat(Color("a6e6ff9e"), 0.05)
var lid_mat := _mat(Color("3a3552c7"), 0.25, 0.3)
var geo := {washer = Shapes.mesh("cyl", [SCREW_R * 1.22, SCREW_R * 1.22, 0.05]), head = Shapes.mesh("cyl", [SCREW_R * 0.9, SCREW_R, 0.12]), top = Shapes.disc(SCREW_R * 0.9),
	rod = Shapes.mesh("cyl", [0.07, 0.05, 0.6]), ice = Shapes.crystal(SCREW_R * 1.75), link = Shapes.mesh("tor", [0.095, 0.032, TAU])}

func _mat(c: Color, rough: float, metal := 0.0, tex: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal; m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if c.a < 1.0: m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m

func _ready() -> void:
	load_save()
	var lid := SphereMesh.new(); lid.radius = SCREW_R * 1.45; lid.height = lid.radius; lid.is_hemisphere = true; lid.radial_segments = 20; lid.rings = 8; geo.lid = lid
	_make_world()
	add_child(sound); sound.on = save.sound
	add_child(ui)
	ui.act.connect(_on_button)
	ui.pick.connect(func(k): sound.play("click"); play(k))
	get_viewport().size_changed.connect(layout)
	go_home()

## ---------------------------------------------------------------- saved progress
func load_save() -> void:
	if not FileAccess.file_exists(save_file): return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_file))
	if not d is Dictionary: return
	d = Data.ints(d)
	for k in save: if d.has(k) and typeof(d[k]) == typeof(save[k]): save[k] = d[k]
	var stars := {}
	for k in save.stars: stars[int(k)] = int(save.stars[k])
	save.stars = stars
func store() -> void: # written to the side first, so that a crash cannot leave half a file
	var f := FileAccess.open(save_file + ".new", FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(save)); f.close()
	DirAccess.rename_absolute(save_file + ".new", save_file)
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST: store()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED: ptr.clear()

## ---------------------------------------------------------------- 3D world
static func add_lights(to: Node, shadows: bool) -> void:
	var sky := Sky.new(); var s := ProceduralSkyMaterial.new() # a soft bright room for reflections
	s.sky_top_color = Color(1, 1, 1); s.sky_horizon_color = Color(0.78, 0.76, 0.8); s.ground_horizon_color = Color(0.62, 0.55, 0.54); s.ground_bottom_color = Color(0.5, 0.4, 0.36)
	s.sun_angle_max = 0; sky.sky_material = s; sky.radiance_size = Sky.RADIANCE_SIZE_128
	var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0, 0, 0, 0); e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY; e.ambient_light_energy = 0.72
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new(); we.environment = e; to.add_child(we)
	var sun := DirectionalLight3D.new(); sun.light_color = Color("fff4e2"); sun.light_energy = 0.72; sun.position = Vector3(-3.5, 7, 6); to.add_child(sun)
	sun.basis = Basis.looking_at(-sun.position.normalized()); sun.shadow_enabled = shadows
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL; sun.directional_shadow_max_distance = 40; sun.shadow_blur = 1.6; sun.shadow_bias = 0.04; sun.shadow_normal_bias = 1.2

func _make_world() -> void:
	add_lights(self, true)
	cam.projection = Camera3D.PROJECTION_FRUSTUM; cam.near = 0.5; cam.far = 60; add_child(cam); add_child(pivot)
	var sh := Shader.new()
	sh.code = "shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 a : source_color; uniform vec3 b : source_color; uniform float rays = 0.0; uniform float shape = 0.5;
void vertex() { POSITION = vec4(VERTEX.xy, 0.00001, 1.0); }
void fragment() {
	vec2 p = (SCREEN_UV - vec2(0.5, 0.55)) * vec2(shape, 1.0);
	vec3 c = mix(a, b, clamp(length(p) / (0.85 * length(vec2(shape * 0.5, 0.55))), 0.0, 1.0));
	vec2 q = (SCREEN_UV - vec2(0.5, 0.36)) * vec2(shape, 1.0);
	float s = sin((atan(q.y, q.x) + TIME * 0.157) * 15.0);
	ALBEDO = mix(c, vec3(1.0), rays * 0.3 * smoothstep(-0.05, 0.05, s) * (1.0 - smoothstep(0.1, 0.75, length(q))));
}"
	back.shader = sh; back.render_priority = -100
	var quad := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(2, 2); quad.mesh = qm; quad.material_override = back
	quad.extra_cull_margin = 16000; quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(quad)
	var gs := Shader.new() # the floor shows nothing but the shadow
	gs.code = "shader_type spatial;
render_mode depth_draw_never, ambient_light_disabled, specular_disabled;
void fragment() { ALBEDO = vec3(0.0); ALPHA = 0.0; }
void light() { ALPHA = max(ALPHA, 0.2 * (1.0 - ATTENUATION)); }"
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(40, 40); ground.mesh = pm; ground.position.y = -3.1
	var gm := ShaderMaterial.new(); gm.shader = gs; ground.material_override = gm; ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(ground)
	_make_confetti()

func _mesh(parent: Node3D, m: Mesh, mat: Material, shadow := true) -> MeshInstance3D:
	var i := MeshInstance3D.new(); i.mesh = m; i.material_override = mat
	if not shadow: i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(i)
	return i
## The turn from "up" to a direction, also when that direction is straight down.
static func upright(d: Vector3) -> Basis:
	return Basis(Vector3.RIGHT, PI) if d.y < -0.9999 else Basis(Quaternion(Vector3.UP, d))

func load_toy(level: int) -> void:
	run += 1; n = level
	for l in loose: l.node.queue_free()
	loose.clear(); tweens.clear()
	if root: root.queue_free(); root.hide()
	for f in ui.fly_layer.get_children(): f.queue_free()
	var plan := Data.plan_of(n); var loop: int = plan.visit
	def = Data.toys[plan.toy]; lv = Data.levels[Data.base(n)]; game = Rules.new(def, lv)
	root = Node3D.new(); pivot.add_child(root)
	parts = {}; heads = []; eyes = []; badges = []; worn = []; links = []
	var paint := Shapes.Paint.new(0, fposmod(loop * 0.17, 1.0))
	for p in def.parts:
		var g := Node3D.new(); root.add_child(g); eyes += Shapes.build(g, p, paint)
		for m in Shapes.meshes_in(g): m.set_meta("part", p.id)
		parts[p.id] = {node = g, out = Data.vec(p.out), wiggling = false}
	for i in game.count():
		var upper: int = i - def.screws.size(); var s: Dictionary = def.screws[lv.stack[upper] if upper >= 0 else i]
		_make_screw(i, Data.vec(s.pos) + Data.vec(s.normal) * (0.15 if upper >= 0 else 0.0), Data.vec(s.normal), upper >= 0)
	prize = Node3D.new(); root.add_child(prize); eyes += Shapes.build(prize, def.surprise, Shapes.Paint.new(plan.finish))
	prize.position = Data.vec(def.at); prize.scale = Vector3.ONE * 0.92
	cy = _bounds(root, true).get_center().y; root.position.y = -cy # spin around the middle
	combo = 0; last_tap = -99; earned = 0; coin_slot = false; ad_slot = false; busy = false
	for i in lv.get("mystery", []): _paint(heads[i], secret_mats); heads[i].secret = true
	_dress()
	meshes = Shapes.meshes_in(root).filter(func(m): return not m.has_meta("link"))
	back.set_shader_parameter("a", Color(def.bg[loop % 2])); back.set_shader_parameter("b", Color(def.bg[1 - loop % 2])); back.set_shader_parameter("rays", 0.0)
	var none := Job.new(); none.finish()
	box_ready = [none, none]; slot_ready = {}; in_box = [[], []]; jobs = []
	for b in 2: ui.boxes[b].reset(game.boxes[b].color if game.boxes[b] != null else -1)
	ui.slots.reset(game.slots.map(func(_s): return -1)); ui.set_progress(0.0, true); zoom = 1.0; tight()

func _bounds(of: Node3D, local := false) -> AABB:
	var inv := of.global_transform.affine_inverse() if local else Transform3D.IDENTITY; var box := AABB(); var first := true
	for m in Shapes.meshes_in(of):
		var b: AABB = inv * m.global_transform * m.mesh.get_aabb()
		box = b if first else box.merge(b); first = false
	return box

func _make_screw(i: int, pos: Vector3, normal: Vector3, small: bool) -> void:
	var g := Node3D.new(); g.transform = Transform3D(upright(normal), pos); root.add_child(g)
	var spin := Node3D.new(); spin.rotation.y = randf() * 6.0; g.add_child(spin)
	var mats: Array = head_mats[lv.colors[i]]
	var h := {node = g, spin = spin, normal = normal, gone = false, secret = false,
		washer = _mesh(g, geo.washer, washer_mat, false), head = _mesh(spin, geo.head, mats[0]), top = _mesh(spin, geo.top, mats[1], false), rod = _mesh(spin, geo.rod, steel)}
	h.washer.position.y = 0.02; h.head.position.y = 0.1; h.top.position.y = 0.162; h.rod.position.y = -0.25; h.rod.hide()
	if small: # so that the colour below shows as a ring
		h.head.scale = Vector3(0.72, 1, 0.72); h.top.scale = Vector3.ONE * 0.72; h.washer.scale = Vector3.ONE * 0.75
	for m in [h.washer, h.head, h.top, h.rod]: m.set_meta("screw", i)
	heads.append(h)
func _paint(h: Dictionary, mats: Array) -> void: h.head.material_override = mats[0]; h.top.material_override = mats[1]

## ---------------------------------------------------------------- twists
func _add_badge(i: int, kind: String, k: int) -> void:
	var b := Sprite3D.new(); b.texture = Art.badge(kind, k); b.pixel_size = 0.42 / 128; b.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	b.offset = Vector2(61, 61); b.position.y = 0.3; b.shaded = false; b.render_priority = 2; b.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	heads[i].node.add_child(b); var at := {i = i, node = b, k = k, kind = kind}
	if kind == "ice":
		var l := Label3D.new(); l.font = Art.font(); l.font_size = 76; l.outline_size = 0; l.modulate = Color("12509a"); l.pixel_size = 0.42 / 128; l.offset = Vector2(61, 61)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED; l.shaded = false; l.render_priority = 3; l.text = str(k); b.add_child(l); at.label = l
	badges.append(at)
func _wear(i: int, m: Mesh, mat: Material, kind: String) -> void: # tapped as if it were the screw
	var x := _mesh(heads[i].node, m, mat, false); x.set_meta("screw", i); x.position.y = 0.06; x.rotation.y = i
	if kind == "lid": x.position.y = 0.06
	worn.append({i = i, node = x, kind = kind, to = 1.0})
func _dress() -> void:
	var k := 0
	for x in lv.get("locks", []):
		_add_badge(x[0], "lock", k); _add_badge(x[1], "key", k); k += 1
	for x in lv.get("ice", []): _add_badge(x[0], "ice", x[1]); _wear(x[0], geo.ice, ice_mat, "ice")
	for x in lv.get("snaps", []): _wear(x[0], geo.lid, lid_mat, "lid")
	for pair in lv.get("chains", []):
		for i in pair: _add_badge(i, "chain", 0)
		var up: Vector3 = heads[pair[0]].normal
		var a: Vector3 = heads[pair[0]].node.position + up * 0.2; var b: Vector3 = heads[pair[1]].node.position + heads[pair[1]].normal * 0.2
		var count := maxi(2, roundi(a.distance_to(b) / 0.17)); var g := Node3D.new(); root.add_child(g)
		var dir := (b - a).normalized(); var turn := Basis(Vector3.UP, PI) if dir.x < -0.9999 else Basis(Quaternion(Vector3.RIGHT, dir))
		for j in range(1, count): # links hang a little above the toy
			var l := _mesh(g, geo.link, steel); l.set_meta("link", true)
			l.transform = Transform3D(turn * Basis(Vector3.RIGHT, 0.3 if j % 2 else 1.87), a.lerp(b, float(j) / count) + up * sin(float(j) / count * PI) * 0.16)
		links.append({pair = pair, node = g})
	show_badges(true)
func _open(i: int) -> bool: return game.blocker(i) == "" and game.on_top(i) < 0
## Badges, ice, lids and chains only show on screws that nothing covers.
func show_badges(now := false) -> void:
	for at in badges.duplicate():
		at.node.visible = _open(at.i) and not game.removed.has(at.i)
		if at.kind == "ice":
			var f := game.frozen(at.i)
			if f: at.label.text = str(f)
			else: badges.erase(at); at.node.queue_free()
	for x in worn.duplicate():
		if x.kind == "ice" and game.frozen(x.i) == 0:
			worn.erase(x); meshes.erase(x.node)
			if _open(x.i): _thaw(x)
			else: x.node.queue_free()
			continue
		x.node.visible = _open(x.i) and not game.removed.has(x.i)
		if x.kind == "lid":
			var to := 1.0 if game.shut(x.i) else 0.001; var from: float = x.node.scale.x; var node: Node3D = x.node
			if now: node.scale = Vector3.ONE * to
			elif to != x.to: tween(0.22, func(k): node.scale = Vector3.ONE * lerpf(from, to, k))
			x.to = to
	for l in links: l.node.visible = l.pair.all(func(i): return _open(i) and not game.removed.has(i))
func _thaw(x: Dictionary) -> void:
	var node: Node3D = x.node
	sound.play("thaw"); burst(node.global_position, 6, 1.6, [Color("a6e6ff"), Color.WHITE]); wiggle_screw(x.i)
	await tween(0.25, func(k): node.scale = Vector3.ONE * maxf(0.001, 1 + k * 0.5 - k * k * 1.5), linear).wait()
	if is_instance_valid(node): node.queue_free()
func reveal(i: int) -> void:
	var h: Dictionary = heads[i]
	if not h.secret: return
	h.secret = false; sound.play("reveal")
	tween(0.3, func(k):
		if k > 0.5: _paint(h, head_mats[lv.colors[i]])
		h.spin.scale = Vector3.ONE * (1 + sin(k * PI) * 0.5), linear)
func _unlock(i: int, from: Vector2, job: Job) -> void:
	var r := run; var found := badges.filter(func(b): return b.i == i and b.kind == "lock")
	if found.is_empty(): return job.finish()
	var at: Dictionary = found[0]
	await fly(Art.badge("key", at.k), from, spot(heads[i].node, 0.3), 0.42).wait()
	if r != run: return
	sound.play("unlock"); wiggle_screw(i)
	await tween(0.3, func(k): at.node.scale = Vector3.ONE * ((1 + k * 0.6) * (1 - k * k) + 0.001), linear).wait()
	if r != run: return
	at.node.queue_free(); badges.erase(at); job.finish()

## ---------------------------------------------------------------- animation helpers
static func linear(t: float) -> float: return t
static func out(t: float) -> float: return 1 - pow(1 - t, 3)
static func over(t: float) -> float: return 1 + 2.7 * pow(t - 1, 3) + 1.7 * pow(t - 1, 2)
static func in_out(t: float) -> float: return 2 * t * t if t < 0.5 else 1 - pow(2 - 2 * t, 2) / 2
func tween(sec: float, fn: Callable, e: Callable = out) -> Job:
	var j := Job.new(); tweens.append({t = 0.0, sec = sec, fn = fn, e = e, job = j}); return j
func pause(sec: float) -> Job: return tween(sec, func(_k): pass)
func later(sec: float, fn: Callable) -> void:
	var r := run
	await get_tree().create_timer(sec).timeout
	if r == run: fn.call()

const CONF := 160
var conf: Array = []; var conf_mesh := MultiMesh.new(); var conf_at := 0
func _make_confetti() -> void:
	var q := QuadMesh.new(); q.size = Vector2(0.17, 0.1); var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true; m.cull_mode = BaseMaterial3D.CULL_DISABLED; q.material = m
	conf_mesh.transform_format = MultiMesh.TRANSFORM_3D; conf_mesh.use_colors = true; conf_mesh.mesh = q; conf_mesh.instance_count = CONF
	conf_mesh.custom_aabb = AABB(Vector3.ONE * -30, Vector3.ONE * 60)
	for i in CONF: conf.append({life = 0.0}); conf_mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -99, 0)))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = conf_mesh; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
func burst(at: Vector3, count: int, power: float, colors: Array = Art.COLORS) -> void:
	for k in count:
		conf_at = (conf_at + 1) % CONF
		conf[conf_at] = {life = randf_range(0.9, 1.7), p = at, v = Vector3(randf_range(-1, 1), randf_range(-0.2, 1.4), randf_range(-0.6, 1)) * power, r = Vector3(randf() * 6, randf() * 6, 0), w = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))}
		conf_mesh.set_instance_color(conf_at, colors.pick_random())
func _move_confetti(dt: float) -> void:
	for i in CONF:
		var c: Dictionary = conf[i]
		if c.life <= 0.0: continue
		c.life -= dt; c.v.y -= 7 * dt; c.v *= 1 - dt * 1.2; c.p += c.v * dt; c.r += c.w * dt
		conf_mesh.set_instance_transform(i, Transform3D(Basis.from_euler(c.r) * Basis.from_scale(Vector3.ONE * clampf(c.life * 2.5, 0, 1)), c.p))

## ---------------------------------------------------------------- tapping screws
## Where a point of the toy is on the screen. The camera looks straight ahead with a shifted picture, so this is plain division.
func to_screen(p: Vector3) -> Vector2:
	var v := p - cam.position; var k := size.y / 2 / tan(deg_to_rad(16)) / maxf(0.01, -v.z)
	return Vector2(size.x / 2 + v.x * k, size.y / 2 + shift - v.y * k)
func spot(node: Node3D, up := 0.0) -> Vector2: return to_screen(node.global_transform * Vector3(0, up, 0))
func ray_dir(at: Vector2) -> Vector3:
	var k := tan(deg_to_rad(16)) / (size.y / 2)
	return Vector3((at.x - size.x / 2) * k, -(at.y - size.y / 2 - shift) * k, -1).normalized()
func hole_spot(b: int, h: int) -> Vector2: return ui.w.boxrow.position + Vector2(-144 + 150 * b, 0) + ui.boxes[b].hole(h)
func slot_spot(s: int) -> Vector2: return ui.slots.position + ui.slots.slot(s)

func fly(tex: Texture2D, a: Vector2, b: Vector2, sec := 0.33) -> Job:
	var f := UI._pic(tex, 36); f.pivot_offset = Vector2(18, 18); f.position = a - Vector2(18, 18); ui.fly_layer.add_child(f)
	var mid := Vector2((a.x + b.x) / 2 + (-40 if a.x < b.x else 40), minf(a.y, b.y) * 0.4 + (a.y + b.y) * 0.3)
	return tween(sec, func(k):
		if not is_instance_valid(f): return
		var h: float = k * 2 if k < 0.5 else k * 2 - 1
		f.position = (a.lerp(mid, h) if k < 0.5 else mid.lerp(b, h)) - Vector2(18, 18)
		f.scale = Vector2.ONE * (lerpf(0.95, 1.5, h) if k < 0.5 else lerpf(1.5, 1.0, h)); f.rotation = k * TAU
		if k >= 1.0: f.queue_free(), in_out)
func _drop(view: Control, k: int, color: int) -> void:
	if view is UI.BoxView: view.filled[k] = color
	else: view.items[k] = color
	tween(0.18, func(t): view.pop[k] = lerpf(1.5, 0.85, t * 2) if t < 0.5 else lerpf(0.85, 1.0, t * 2 - 1); view.queue_redraw(), linear)

func _pull(i: int) -> Job:
	reveal(i)
	var h: Dictionary = heads[i]; var y0: float = h.spin.rotation.y; var j := Job.new()
	h.rod.show(); h.gone = true; sound.play("unscrew"); buzz(12); _pulling(h, y0, j)
	return j
func _pulling(h: Dictionary, y0: float, j: Job) -> void:
	await tween(0.24, func(k): h.spin.position.y = 0.75 * k; h.spin.rotation.y = y0 - 11 * k, in_out).wait()
	var p := spot(h.node, 0.85); h.node.hide(); j.finish(p)
func buzz(ms: int) -> void:
	if OS.has_feature("mobile"): Input.vibrate_handheld(ms)

func tap_screw(i: int) -> void:
	if game.on_top(i) >= 0: i = game.on_top(i) # of two stacked screws, always the upper one
	var res := game.tap(i)
	if not res.ok: return _refuse(i, res)
	idle = 0; point(-1); teach(1)
	var outs := {}; var pops := 0
	for j in res.out: outs[j] = _pull(j)
	_after(outs[i], show_badges)
	var matched: bool = res.events[0].t == "place"
	combo = (combo + 1 if clock - last_tap < 3 else 1) if matched else 0; last_tap = clock
	for e in res.events:
		var job := Job.new()
		match e.t:
			"place":
				_place(e, outs[e.screw], box_ready[e.box], combo, e.screw == i, job); in_box[e.box].append(job)
			"slot":
				_to_slot(e, outs[e.screw], slot_ready.get(e.slot), job); slot_ready[e.slot] = job
			"move":
				_from_slot(e, slot_ready.get(e.slot), box_ready[e.box], job); slot_ready[e.slot] = job; in_box[e.box].append(job)
			"done":
				_swap_box(e, in_box[e.box], job); in_box[e.box] = []; box_ready[e.box] = job
			"reveal": _after(outs[i], reveal.bind(e.screw)); continue
			"unlock": _unlock_after(e.screw, outs[e.key], job)
			"pop": _pop_after(e.part, outs[i], pops * 0.11, job); pops += 1
			"win": mode = "ending"; _when_all(jobs, win_show); continue
			"lose": busy = true; _when_all(jobs, lose_show); continue
		jobs.append(job)
	ui.set_progress(float(game.removed.size()) / game.count()); wallet()

func _refuse(i: int, res: Dictionary) -> void:
	if res.get("revealed", false): reveal(i)
	if res.reason == "gone": return
	sound.play("no"); wiggle_screw(i)
	match res.reason:
		"locked":
			var key: int = res.key
			if game.available(key):
				say("Locked! This screw has the key."); var r := run
				await face(key).wait()
				if r == run and game.available(key): point(key)
			else: say("Locked! Its key is locked too." if game.locked(key) else "Locked! Its key is still covered.")
		"frozen": say("Frozen! Take out 1 more screw to melt it." if res.left == 1 else "Frozen! Take out %d more screws to melt it." % res.left)
		"chained": wiggle_screw(res.mate); say("Chained! Its partner is still stuck.")
		"shut": say("Lid shut! Take another screw to open it.")
		"blocked": wiggle(parts[res.by]); say(["Something is in the way!", "Take off what covers it first!"].pick_random())
		"full": ui.shake_slots(); ui.shout("No room for both!" if game.mate.has(i) else "No room!")

# Each of these waits for whatever has to be finished first, and stops if another toy was started meanwhile.
func _after(job: Job, fn: Callable) -> void:
	var r := run
	await job.wait()
	if r == run: fn.call()
func _when_all(list: Array, fn: Callable) -> void:
	var r := run
	for j in list.duplicate(): await j.wait()
	if r == run: fn.call()
func _place(e: Dictionary, from: Job, ready: Job, count: int, first: bool, job: Job) -> void:
	var r := run; var c: int = lv.colors[e.screw]
	var a: Vector2 = await from.wait(); await ready.wait()
	if r != run: return
	await fly(Art.icon(c), a, hole_spot(e.box, e.hole)).wait()
	if r != run: return
	_drop(ui.boxes[e.box], e.hole, c); sound.plink(count); wallet(1); earned += 1
	if first and count > 1 and count % 3 == 0:
		ui.shout(WORDS[mini(4, count / 3 - 1)], count > 6); wallet(count); earned += count
	job.finish()
func _to_slot(e: Dictionary, from: Job, ready: Variant, job: Job) -> void:
	var r := run; var c: int = lv.colors[e.screw]
	var a: Vector2 = await from.wait()
	if ready: await ready.wait()
	if r != run: return
	await fly(Art.icon(c), a, slot_spot(e.slot)).wait()
	if r != run: return
	_drop(ui.slots, e.slot, c); sound.play("slot"); tight()
	if game.slots.size() - game.used() == 1: sound.play("warn")
	job.finish()
func _from_slot(e: Dictionary, here: Variant, ready: Job, job: Job) -> void:
	var r := run; var c: int = lv.colors[e.screw]
	if here: await here.wait()
	await ready.wait()
	if r != run: return
	ui.slots.items[e.slot] = -1; ui.slots.queue_redraw(); tight()
	await fly(Art.icon(c), slot_spot(e.slot), hole_spot(e.box, e.hole), 0.28).wait()
	if r != run: return
	_drop(ui.boxes[e.box], e.hole, c); sound.plink(3 + e.hole); job.finish()
func _swap_box(e: Dictionary, wait_for: Array, job: Job) -> void:
	var r := run; var b: UI.BoxView = ui.boxes[e.box]
	for j in wait_for: await j.wait()
	if r != run: return
	sound.play("box"); wallet(5); earned += 5
	await tween(0.15, func(k): b.lid = k; b.queue_redraw(), linear).wait()
	if r != run: return
	await tween(0.26, func(k): b.scale = Vector2.ONE * (1 + 0.12 * minf(1, k * 4)); b.position.y = -(160 + ui.top) * k * k; b.rotation_degrees = 12 * k, linear).wait()
	if r != run: return
	b.reset(e.next)
	if e.next >= 0:
		await tween(0.26, func(k): b.position.y = lerpf(-150 - ui.top, 6, k / 0.7) if k < 0.7 else lerpf(6, 0, (k - 0.7) / 0.3)).wait()
		if r != run: return
	job.finish()
func _unlock_after(i: int, key: Job, job: Job) -> void:
	var r := run
	var p: Vector2 = await key.wait()
	if r == run: _unlock(i, p, job)
func _pop_after(id: String, from: Job, delay: float, job: Job) -> void:
	var r := run
	await from.wait()
	if delay > 0.0 and r == run: await pause(delay).wait()
	if r == run: _pop_part(parts[id]); job.finish()
func _pop_part(p: Dictionary) -> void:
	var g: Node3D = p.node; var c := _bounds(g).get_center(); show_badges()
	var holder := Node3D.new(); add_child(holder); holder.position = c; g.reparent(holder) # tumbles around its own middle
	var v: Vector3 = (root.global_basis * p.out).normalized() * 4.6 + Vector3(0, 3, 1.2)
	loose.append({node = holder, v = v, w = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5)), t = 0.0})
	burst(c, 9, 2.6, [Color.WHITE, Color(def.bg[0]), Color(def.bg[1])]); sound.play("pop"); buzz(25); shake = 0.16; _squash()
	meshes = meshes.filter(func(m): return is_instance_valid(m) and not g.is_ancestor_of(m))
	if randf() < 0.6 and mode == "play": say(def.lines.pick_random())
func _squash() -> void:
	var r := root
	tween(0.4, func(k): var s: float = sin(k * PI * 3) * (1 - k) * 0.07; r.scale = Vector3(1 + s, 1 - s, 1 + s), linear)
func wiggle(p: Dictionary) -> void:
	if p.wiggling: return
	p.wiggling = true; var x: float = p.node.position.x
	await tween(0.3, func(k): p.node.position.x = x + sin(k * 20) * 0.06 * (1 - k), linear).wait()
	p.wiggling = false
func wiggle_screw(i: int) -> void:
	var s: Node3D = heads[i].spin; var y := s.rotation.y
	tween(0.25, func(k): s.rotation.y = y + sin(k * 25) * 0.4 * (1 - k), linear)

## ---------------------------------------------------------------- endings
func win_show() -> void:
	var r := run; mode = "reveal"; ui.tip(""); ui.w.bubble.hide(); show_controls()
	sound.play("drum"); var p := prize; var from := p.position; var z0 := zoom
	await tween(0.75, func(k):
		p.position = from.lerp(Vector3(0, cy, 0), k) + Vector3(sin(k * 60) * 0.05, 0, 0); zoom = lerpf(z0, 1.0, k), in_out).wait()
	if r != run: return
	sound.play("win"); burst(Vector3(0, 0, 1), 110, 5.0); mode = "won"; layout()
	var y0 := fmod(yaw, TAU); var p0 := pitch; vy = 0; vp = 0
	tween(0.6, func(k): yaw = y0 * (1 - k); pitch = lerpf(p0, 0.08, k); back.set_shader_parameter("rays", k))
	await tween(0.7, func(k): p.scale = Vector3.ONE * (0.92 + k), over).wait()
	if r != run: return
	var need := maxi(2, lv.par); var stars := 3 if game.peak <= need else (2 if game.peak < lv.get("slots", 5) else 1); var bonus := stars * 10
	var fin: int = Data.plan_of(n).finish; var fresh := Data.is_new(n)
	save.stars[n] = maxi(save.stars.get(n, 0), stars)
	if n == save.level: save.level += 1
	wallet(bonus); store()
	ui.w.prize.text = ("%s %s" % [Data.finishes[fin], def.prize.name]).strip_edges(); ui.w.story.text = def.prize.text
	ui.w.lead.text = ("A rare one! You found" if fin else "You found") if fresh else "Look who is back"
	ui.w.gain.text = "+%d coins. " % (earned + bonus) + ("Perfect sorting!" if stars == 3 else "Use only %d spare slots for 3 stars." % need)
	ui.w.replay.text = "Play this toy again" if stars == 3 else "Try for 3 stars"
	ui.clear_stars()
	_fit(await ui.open_sheet(ui.win))
	for k in stars:
		await get_tree().create_timer(0.28).timeout
		if r != run: return
		ui.star(k); sound.play("star%d" % k)
func lose_show() -> void:
	if game.won(): return
	sound.play("lose")
	for i in game.available_list(): reveal(i) # show that nothing fits any more
	var left := game.count() - game.removed.size()
	ui.w.near.text = ("So close! Only %d screws to go." if left <= 8 else "The spare slots are full. %d screws to go.") % left
	wallet(); ui.open_sheet(ui.lose)

## ---------------------------------------------------------------- hints and first-time help
func best_screw() -> int:
	var a := game.available_list(); var order: Array = lv.order.filter(func(i): return a.has(i)) # follow the known solution where possible
	for i in order: if game.box_for(lv.colors[i]) >= 0: return i
	return order[0] if order.size() else -1
func face(i: int) -> Job:
	var d: Vector3 = heads[i].normal; var at: Vector3 = heads[i].node.position
	if absf(d.y) > 0.9 and Vector2(at.x, at.z).length() > 0.3: d = Vector3(at.x, 0, at.z).normalized() + Vector3(0, 1.3 * signf(d.y), 0) # look from the side it is on
	var y0 := yaw; var p0 := pitch; var turn := wrapf(-atan2(d.x, d.z) + 0.25 - y0, -PI, PI); var to := clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.2, 1.2)
	vy = 0; vp = 0
	return tween(0.5, func(k): yaw = y0 + turn * k; pitch = lerpf(p0, to, k), in_out)
func point(i: int) -> void: pointing = i; ui.finger.visible = i >= 0
func teach(step: int) -> void:
	if n != 0 or save.stars.has(0): return ui.tip("")
	if step == 0: lesson = 0
	if step == 1 and lesson < 3:
		lesson += 1
		if lesson == 1: ui.tip("Fill a box with 3 screws of its colour.")
		if lesson == 3: ui.tip("Drag to spin the toy and find more screws.")
	if step == 2 and lesson >= 3 and lesson < 9:
		lesson = 9; ui.tip("No matching box? The screw waits in a spare slot."); later(5, ui.tip.bind(""))

## ---------------------------------------------------------------- screens
func say(s: String) -> void: ui.say(s, ui.top + 190)
func tight() -> void: ui.slots.tight = mode == "play" and game.slots.size() - game.used() <= 1; ui.slots.queue_redraw()
func show_controls() -> void:
	ui.home.visible = mode == "home"; ui.shelf.visible = mode == "shelf"
	ui.hud.visible = mode == "play"; ui.tools.visible = mode == "play"; ui.wallet.visible = mode in ["home", "play"]; ui.snd.visible = ui.wallet.visible
func show_screen(m: String) -> void:
	mode = m; ui.win.hide(); ui.lose.hide(); ui.w.bubble.hide(); point(-1); ui.tip("")
	ui.snd.icon = Art.ui("sound" if save.sound else "mute"); show_controls(); layout(); wallet(); tight()
	pivot.visible = m != "shelf"
func go_home() -> void:
	load_toy(save.level); yaw = 0.45; pitch = 0.15
	ui.w.who.text = "Level %d: %s the %s" % [save.level + 1, def.name, def.kind]
	ui.w.who.add_theme_font_size_override("font_size", 18 if ui.w.who.text.length() < 34 else 15)
	ui.w.shelf.text = "My shelf  %d/%d" % [save.stars.keys().filter(Data.is_new).size(), Data.new_total()]
	show_screen("home")
func play(level: int) -> void:
	load_toy(level); show_screen("play"); store(); yaw = 0.35; pitch = 0.15; vy = 0; vp = 0; idle = 0
	var r := root; tween(0.5, func(k): r.scale = Vector3.ONE * (0.7 + 0.3 * k), over)
	if n == 0 and not save.stars.has(0):
		teach(0); ui.tip("Tap this screw. It goes in the box of the same colour.")
		var easy := game.available_list().filter(func(i): return heads[i].normal.z > 0.8 and game.box_for(lv.colors[i]) >= 0)
		var i: int = easy[0] if easy.size() else best_screw(); var now := run
		await face(i).wait()
		if now == run and game.removed.is_empty(): point(i)
	elif n == 1 and not save.stars.has(1):
		ui.tip("Some screws hide under other parts!"); later(4.5, ui.tip.bind(""))
	else:
		for k in NEW:
			if lv.has(k) and not save.seen.has(k) and (k != "slots" or lv.slots < 5):
				save.seen[k] = true; store(); ui.tip("New! " + NEW[k]); later(7, ui.tip.bind("")); return
func open_shelf() -> void:
	show_screen("shelf"); var rows := []
	for t in Data.toys.size():
		var its: Array = Data.items[t]; var row := {title = "From " + Data.toys[t].name if save.level >= its[0] else "From a toy you have not met", items = []}
		for f in its.size():
			var k: int = its[f]; var s: int = save.stars.get(k, 0)
			row.items.append({n = k, picture = k if s else its[0], found = s > 0, open = k <= save.level, stars = s, label = (Data.finishes[f] if f else Data.toys[t].prize.name) if s else "Level %d" % (k + 1)}) # unfound ones share the plain silhouette
		rows.append(row)
	ui.fill_shelf(rows); _draw_thumbs()
func _draw_thumbs() -> void: # one picture per frame, so that the shelf opens at once
	for k in ui.pictures: if thumbs.has(k): for p in ui.pictures[k]: p.texture = thumbs[k]
	if drawing: return
	drawing = true
	var vpt := SubViewport.new(); vpt.size = Vector2i(200, 200); vpt.own_world_3d = true; vpt.transparent_bg = true; vpt.msaa_3d = Viewport.MSAA_4X; vpt.render_target_update_mode = SubViewport.UPDATE_ALWAYS; add_child(vpt)
	add_lights(vpt, false); var c := Camera3D.new(); c.fov = 28; vpt.add_child(c); c.look_at_from_position(Vector3(0, 0.5, 4.6), Vector3(0, 0.02, 0))
	while mode == "shelf":
		var todo: Array = ui.pictures.keys().filter(func(k): return not thumbs.has(k))
		if todo.is_empty(): break
		var k: int = todo[0]; var g := Node3D.new(); vpt.add_child(g); g.rotation.y = -0.35
		Shapes.build(g, Data.toys[Data.plan_of(k).toy].surprise, Shapes.Paint.new(Data.plan_of(k).finish))
		await RenderingServer.frame_post_draw
		var img := vpt.get_texture().get_image(); g.free()
		if img: img.generate_mipmaps(); thumbs[k] = ImageTexture.create_from_image(img)
		else: break
		for p in ui.pictures.get(k, []): p.texture = thumbs[k]
	vpt.queue_free(); drawing = false

## Extra slots, one at a time. Enough coins: the first costs coins, then an advert gives a second.
## Not enough coins: an advert gives the first, and that is the only one for this level.
func slot_for_coins() -> bool: return not coin_slot and not ad_slot and save.coins >= SLOT_COINS
func wallet(d := 0) -> void:
	save.coins += d; ui.set_coins(save.coins)
	if d > 0: ui.bump_wallet()
	ui.hint.disabled = save.coins < HINT_COINS; ui.extra.disabled = ad_slot; ui.cont.visible = not ad_slot # an advert slot is always the last
	for b in [ui.extra, ui.cont]: ui.set_price(b, slot_for_coins())
func extra_slot() -> void:
	if ad_on or ad_slot or mode != "play": return
	if slot_for_coins(): coin_slot = true; wallet(-SLOT_COINS); store()
	else:
		var r := run; ad_on = true; sound.on = false # the advert gets the sound to itself
		var watched: bool = await ui.ads.watch()
		ad_on = false; sound.on = save.sound; idle = 0
		if not watched or r != run: return
		ad_slot = true
	game.slots.append(-1); ui.slots.add(); var k := ui.slots.items.size() - 1
	tween(0.3, func(t): ui.slots.grow[k] = t; ui.slots.queue_redraw(), over)
	sound.play("box"); busy = false; ui.lose.hide(); tight(); wallet()

func _on_button(id: String) -> void:
	sound.play("click")
	match id:
		"play", "next": play(save.level)
		"back", "home": go_home()
		"again", "retry", "replay": play(n)
		"shelf": open_shelf()
		"snd": save.sound = not save.sound; sound.on = save.sound; ui.snd.icon = Art.ui("sound" if save.sound else "mute"); store()
		"extra": if not busy: extra_slot()
		"cont": extra_slot()
		"hint":
			if save.coins < HINT_COINS or busy or mode != "play": return
			var i := best_screw(); var r := run
			if i < 0: return
			wallet(-HINT_COINS); store(); await face(i).wait()
			if r == run and game.available(i): point(i)

## ---------------------------------------------------------------- touch
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			moved = 0.0 if ptr.is_empty() else 99.0; ptr[e.index] = e.position; pinch = 0; vy = 0; vp = 0
		elif ptr.erase(e.index) and not e.canceled and moved < 8 and mode == "play" and not busy: tap_at(e.position)
	elif e is InputEventScreenDrag and ptr.has(e.index):
		var d: Vector2 = e.position - ptr[e.index]; ptr[e.index] = e.position
		if ptr.size() == 2:
			var p := ptr.values(); var gap: float = p[0].distance_to(p[1])
			if pinch > 0: zoom = clampf(zoom * gap / pinch, 0.75, 1.9)
			pinch = gap; return
		moved += d.length()
		if moved < 8: return
		yaw += d.x * 0.0095; pitch += d.y * 0.0085; vy = clampf(d.x * 0.0095, -0.12, 0.12); vp = clampf(d.y * 0.0085, -0.08, 0.08)
		if mode == "play": teach(2)
		if moved > 60 and pointing >= 0: point(-1)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom = clampf(zoom * (1.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 0.9), 0.75, 1.9)

func _hit(at: Vector2) -> Node:
	# the shaft of a screw that is on its way out can poke through thin parts, so skip it
	var solid := meshes.filter(func(m): return not (m.has_meta("screw") and heads[m.get_meta("screw")].gone))
	return Shapes.ray_hit(solid, cam.position, ray_dir(at)).get("node")
func tap_at(at: Vector2) -> void: # forgiving: also looks a little around the finger
	var first := _hit(at)
	if first and first.has_meta("screw"): return tap_screw(first.get_meta("screw"))
	for d in [11, 20]:
		for k in 8:
			var h := _hit(at + Vector2.from_angle(k * PI / 4) * d)
			if h and h.has_meta("screw"): return tap_screw(h.get_meta("screw"))
	if first and first.has_meta("part"): wiggle(parts[first.get_meta("part")]); sound.play("click")

## ---------------------------------------------------------------- layout and loop
var fake_notch := Vector2(-1, -1) ## for trying out a phone with a notch on a computer
func layout() -> void:
	size = get_viewport().get_visible_rect().size
	var px := Vector2(DisplayServer.window_get_size()); var k := size.y / maxf(1, px.y); var notch := 0.0; var bar := 0.0
	if OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area(); notch = maxf(0, safe.position.y) * k; bar = maxf(0, px.y - safe.end.y) * k
	if fake_notch.x >= 0: notch = fake_notch.x; bar = fake_notch.y
	ui.layout(size, notch, minf(bar, 24), mode == "play")
	# twice the layout size is sharp enough for the 3D picture; newer phones have three times
	if slow == 0: get_viewport().scaling_3d_scale = minf(1.0, 2.0 * k)
	back.set_shader_parameter("shape", size.x / size.y); _fit()
func _fit(sheet := 0.0) -> void: # keep the toy inside the free area between the panels
	if ui.win.visible and sheet == 0.0: sheet = ui.win.size.y
	var above := ui.top + (212.0 if mode == "play" else 205.0 if mode == "home" else 20.0)
	var below := ui.bottom + 84.0 if mode == "play" else ui.bottom + 200.0 if mode == "home" else sheet + 40.0 if sheet > 0 else 60.0
	var free := maxf(160, size.y - above - below); var r := 2.0 if mode == "won" else 2.85
	want = maxf(r * size.y / free, minf(r, 2.45) * size.y / size.x) / tan(deg_to_rad(16)); shift = above + free / 2 - size.y / 2
	cam.size = 2 * cam.near * tan(deg_to_rad(16)); cam.frustum_offset = Vector2(0, shift / size.y * cam.size)

func _process(real: float) -> void:
	var dt := minf(real, 0.05); clock += dt
	if mode == "shelf": return
	for t in tweens.duplicate():
		t.t = minf(1, t.t + dt / t.sec); t.fn.call(t.e.call(t.t))
		if t.t >= 1: tweens.erase(t); t.job.finish()
	if ptr.is_empty():
		yaw += vy; pitch += vp; var f := pow(0.92, dt * 60); vy *= f; vp *= f
		if mode == "home": yaw += dt * 0.35
	pitch = clampf(pitch, -1.35, 1.35)
	pivot.basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.UP, yaw); pivot.position.y = sin(clock * 1.6) * 0.05
	var target := want / zoom
	if dist == 0.0: dist = target * 1.2
	dist += (target - dist) * minf(1, dt * 8); shake = maxf(0, shake - dt * 0.6)
	cam.position = Vector3(sin(clock * 70) * shake * 0.5, cos(clock * 83) * shake * 0.5, dist)
	for l in loose.duplicate():
		var g: Node3D = l.node; l.t += dt; l.v.y -= 13 * dt; g.position += l.v * dt; g.rotation += l.w * dt
		if g.position.y < -2.6 and l.v.y < 0: l.v.y *= -0.45; l.v.x *= 0.7; g.position.y = -2.6
		g.scale = Vector3.ONE * maxf(0.001, 1 - (l.t - 0.9) / 0.4 if l.t > 0.9 else 1.0)
		if l.t > 1.3: g.queue_free(); loose.erase(l)
	_move_confetti(dt)
	# the toy is alive: it blinks and looks around, and its passenger bobs
	blink -= dt
	if blink < 0: blink = randf_range(1.6, 4)
	for e in eyes:
		if not is_instance_valid(e.node): continue
		e.node.scale.y = 0.12 if blink < 0.12 else 1.0; e.pupil.position = Vector3(sin(clock * 0.9), cos(clock * 0.7) * 0.6, 0) * e.r * 0.2
	var won := mode == "won"
	prize.rotation = Vector3(0, sin(clock * 1.4) * 0.5 if won else 0.0, sin(clock * 5) * (0.1 if won else 0.03))
	if won: prize.position.y = cy + absf(sin(clock * 5)) * 0.18
	if mode == "play" and not busy and not ad_on:
		idle += dt
		if idle > 14:
			idle = 0; var i := best_screw()
			if i >= 0 and game.box_for(lv.colors[i]) >= 0: wiggle_screw(i)
	if pointing >= 0:
		if game.removed.has(pointing) or mode != "play": point(-1)
		else: ui.finger.position = spot(heads[pointing].node, 0.15) + Vector2(-14, 6)
	# draw fewer pixels if the phone cannot keep up
	slow = slow + 1 if real > 0.026 else maxi(0, slow - 1)
	if slow > 50 and get_viewport().scaling_3d_scale > 0.5: get_viewport().scaling_3d_scale = maxf(0.5, get_viewport().scaling_3d_scale * 0.8); slow = 1
