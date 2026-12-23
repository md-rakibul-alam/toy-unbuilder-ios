class_name Shapes
## Builds the simple rounded shapes that every toy is made of, and their materials.

const EYE_DARK := 0x1c1730
# Ruby, Galaxy, Emerald, Candy, Neon: tint, glow, metal, roughness
const GEMS := [[0xff1f4b, 0x9c0024, 0.2, 0.06], [0x5a2be0, 0x3a16b8, 0.55, 0.2], [0x12c46b, 0x006b3a, 0.2, 0.06], [0xffa6d6, 0xff6fb5, 0.0, 0.5], [0x22ffd0, 0x00ffc8, 0.0, 0.3]]

static var _meshes := {}

static func mesh(kind: String, z: Array) -> Mesh:
	var key := kind + str(z)
	if _meshes.has(key): return _meshes[key]
	var m: Mesh
	match kind:
		"ball":
			m = SphereMesh.new(); m.radius = 1.0; m.height = 2.0; m.radial_segments = 28; m.rings = 16
		"cyl":
			m = CylinderMesh.new(); m.top_radius = z[0]; m.bottom_radius = z[1]; m.height = z[2]; m.radial_segments = 32; m.rings = 0
		"cap":
			m = CapsuleMesh.new(); m.radius = z[0]; m.height = z[1] + 2.0 * z[0]; m.radial_segments = 20; m.rings = 5
		"box": m = _box(Vector3(z[0], z[1], z[2]), z[3])
		"tor": m = _grid(12 if z[2] < 6.0 else 32, 10, func(u, v):
			var a: float = u * z[2]; var b: float = v * TAU
			var d := Vector3(cos(b) * cos(a), cos(b) * sin(a), sin(b))
			return [Vector3(cos(a), sin(a), 0) * z[0] + d * z[1], d])
		"half": m = _grid(28, 18, func(u, v):
			var d := Vector3(-cos(u * PI) * sin(v * PI), cos(v * PI), sin(u * PI) * sin(v * PI))
			return [d, d])
		"lathe": m = _lathe(z)
	_meshes[key] = m
	return m

## A smooth surface from f(u, v) -> [position, normal], with u and v from 0 to 1.
static func _grid(nu: int, nv: int, f: Callable, st: SurfaceTool = null) -> ArrayMesh:
	var whole := st == null
	if whole:
		st = SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := []
	for i in nu + 1:
		for j in nv + 1: p.append(f.call(float(i) / nu, float(j) / nv))
	for i in nu:
		for j in nv:
			var a: int = i * (nv + 1) + j
			for t in [[a, a + 1, a + nv + 2], [a, a + nv + 2, a + nv + 1]]: tri(st, p[t[0]], p[t[1]], p[t[2]])
	if not whole: return null
	st.index()
	return st.commit()

## Adds one triangle, turned so that its front faces the way the normals point.
static func tri(st: SurfaceTool, a: Array, b: Array, c: Array) -> void:
	var n: Vector3 = (b[0] - a[0]).cross(c[0] - a[0])
	if n.length_squared() < 1e-14: return
	for q in ([a, b, c] if n.dot(a[1] + b[1] + c[1]) < 0 else [a, c, b]):
		st.set_normal(q[1])
		if q.size() > 2: st.set_uv(q[2])
		st.add_vertex(q[0])

static func _box(size: Vector3, rad: float) -> ArrayMesh:
	const S := 4
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner := size / 2.0 - Vector3.ONE * rad
	for axis in 3:
		for s in [-1.0, 1.0]:
			_grid(2 * S + 1, 2 * S + 1, func(u, v):
				var c := Vector3.ZERO; var d := Vector3.ZERO # corner centre, and direction from it
				c[axis] = s * inner[axis]; d[axis] = s
				for k in 2:
					var i := roundi([u, v][k] * (2 * S + 1)); var o: int = (axis + 1 + k) % 3
					c[o] = -inner[o] if i <= S else inner[o]
					d[o] = tan(PI / 4 * (float(i - S) if i <= S else float(i - S - 1)) / S)
				d = d.normalized()
				return [c + d * rad, d], st)
	st.index()
	return st.commit()

static func _lathe(z: Array) -> ArrayMesh: # half of a turned shape, open at the back
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(0, z.size() - 2, 2):
		var a := Vector2(z[k], z[k + 1]); var b := Vector2(z[k + 2], z[k + 3])
		var flat := Vector2(b.y - a.y, a.x - b.x).normalized()
		_grid(28, 1, func(u, v):
			var q := a.lerp(b, v); var w: float = (u - 0.5) * PI
			return [Vector3(q.x * sin(w), q.y, q.x * cos(w)), Vector3(flat.x * sin(w), flat.y, flat.x * cos(w))], st)
	st.index()
	return st.commit()

static func disc(r: float) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var at := func(a: float) -> Array: return [Vector3(cos(a), 0, sin(a)) * r, Vector3.UP, Vector2(0.5 + cos(a) / 2, 0.5 + sin(a) / 2)]
	for k in 28: tri(st, [Vector3.ZERO, Vector3.UP, Vector2(0.5, 0.5)], at.call(k * TAU / 28), at.call((k + 1) * TAU / 28))
	return st.commit()

static func crystal(r: float) -> ArrayMesh: # flat-sided lump of ice
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var at := func(i: int, j: int) -> Vector3:
		var v := j * PI / 5; var u := (i + 0.5 * (j % 2)) * TAU / 8
		return Vector3(cos(u) * sin(v), cos(v), sin(u) * sin(v)) * r
	for i in 8:
		for j in 5:
			for t in [[at.call(i, j), at.call(i + 1, j), at.call(i, j + 1)], [at.call(i + 1, j), at.call(i + 1, j + 1), at.call(i, j + 1)]]:
				var n: Vector3 = (t[0] + t[1] + t[2]).normalized()
				tri(st, [t[0], n], [t[1], n], [t[2], n])
	return st.commit()

## Supplies materials in one of the surprise finishes, or with all colours shifted by `hue`.
class Paint:
	var finish := 0
	var hue := 0.0
	var cache := {}
	func _init(f := 0, h := 0.0) -> void: finish = f; hue = h
	func of(c: int, o: Variant = 0) -> StandardMaterial3D:
		var key := str(c) + str(o)
		if cache.has(key): return cache[key]
		var look: Dictionary = o if o is Dictionary else {}
		var col := Color.hex((c << 8) | 0xff).srgb_to_linear()
		if hue > 0.0: col.h = fposmod(col.h + hue, 1.0)
		var m := StandardMaterial3D.new()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = look.get("rough", 0.38); m.metallic = look.get("metal", 0.0)
		var glow := Color.BLACK; var power := 0.0
		if look.has("glow"): glow = col; power = look.glow
		var white := c == 0xffffff
		var plain := c == EYE_DARK or (white and finish == 0)
		if finish == 1 and not plain:
			col = col.lerp(_lin(0xffb81f), 0.82); m.metallic = 0.75; m.roughness = 0.22
		elif finish == 2 and not plain:
			col = col.lerp(_lin(0x7de8ff), 0.68); m.metallic = 0.25; m.roughness = 0.05; glow = _lin(0x2a9ad6); power = 0.28
		elif finish > 2 and c != EYE_DARK: # whites are tinted less, so that eyes stay clear
			var g: Array = GEMS[finish - 3]
			col = col.lerp(_lin(g[0]), 0.25 if white else 0.78); m.metallic = g[2]; m.roughness = g[3]
			glow = _lin(g[1]); power = 0.05 if white else 0.3
		m.albedo_color = col.linear_to_srgb()
		if power > 0.0:
			m.emission_enabled = true; m.emission = glow.linear_to_srgb(); m.emission_energy_multiplier = power
		if look.has("alpha"):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.albedo_color.a = look.alpha; m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		cache[key] = m
		return m
	func _lin(c: int) -> Color: return Color.hex((c << 8) | 0xff).srgb_to_linear()

## Fills `group` with recorded shapes and eyes. Returns the eyes, so that they can blink.
static func build(group: Node3D, rec: Dictionary, paint: Paint) -> Array:
	for s in rec.shapes:
		var m := MeshInstance3D.new()
		m.mesh = mesh(s[0], s[1]); m.material_override = paint.of(s[2], s[3])
		var r: Array = s[5]
		m.transform = Transform3D(Basis(Quaternion(r[0], r[1], r[2], r[3]).normalized()) * Basis.from_scale(Data.vec(s[6])), Data.vec(s[4]))
		group.add_child(m)
	var eyes := []
	for e in rec.eyes:
		var g := Node3D.new(); g.position = Data.vec(e); g.rotation.y = e[3]; group.add_child(g)
		var r: float = e[4]
		_ball(g, paint, 0xffffff, Vector3.ZERO, Vector3(r, r, r * 0.45))
		var pupil := Node3D.new(); g.add_child(pupil)
		_ball(pupil, paint, EYE_DARK, Vector3(0, 0, r * 0.36), Vector3(r * 0.56, r * 0.56, r * 0.2))
		_ball(pupil, paint, 0xffffff, Vector3(r * 0.2, r * 0.22, r * 0.54), Vector3.ONE * r * 0.17)
		eyes.append({node = g, pupil = pupil, r = r})
	return eyes

static func _ball(g: Node3D, paint: Paint, c: int, p: Vector3, s: Vector3) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh("ball", []); m.material_override = paint.of(c); m.position = p; m.scale = s
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(m)

## Nearest hit of a ray on the visible meshes under `root`: {} or {node, distance}. No physics needed.
static func ray_hit(meshes: Array, from: Vector3, dir: Vector3) -> Dictionary:
	var best := {}
	for m: MeshInstance3D in meshes:
		if not m.is_visible_in_tree(): continue
		var inv := m.global_transform.affine_inverse()
		var a := inv * from; var b := inv * (from + dir * 30.0)
		if not m.mesh.get_aabb().grow(0.001).intersects_segment(a, b): continue
		var h := triangles(m.mesh).intersect_segment(a, b)
		if h.is_empty(): continue
		var d := from.distance_to(m.global_transform * (h.position as Vector3))
		if best.is_empty() or d < best.distance: best = {node = m, distance = d}
	return best

static var _tris := {}
static func triangles(m: Mesh) -> TriangleMesh:
	if not _tris.has(m): _tris[m] = m.generate_triangle_mesh()
	return _tris[m]
static func meshes_in(n: Node) -> Array: return n.find_children("*", "MeshInstance3D", true, false)
