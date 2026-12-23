extends SceneTree
## Run everything with tests/run.sh. One part:
##   godot --headless --path . -s tests/run_tests.gd -- shapes      (or: -- rules 0 6, one sixth of the recorded games)
var fails := 0
func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		if fails < 25: print("FAIL  ", what)

func tell(r: Dictionary) -> String:
	if not r.ok:
		var x := ""
		for k in ["by", "key", "left", "mate", "top"]: if r.has(k): x = str(r[k])
		return "X" + r.reason + x
	return "+".join(r.out.map(str)) + " " + " ".join(r.events.map(event))

func event(e: Dictionary) -> String:
	match e.t:
		"place": return "P%d,%d,%d" % [e.screw, e.box, e.hole]
		"slot": return "S%d,%d" % [e.screw, e.slot]
		"move": return "M%d,%d,%d,%d" % [e.screw, e.slot, e.box, e.hole]
		"done": return "D%d,%s" % [e.box, "-" if e.next < 0 else str(e.next)]
		"pop": return "O" + e.part
		"reveal": return "R%d" % e.screw
		"unlock": return "U%d,%d" % [e.screw, e.key]
		"win": return "W"
	return "L"

func _initialize() -> void:
	await process_frame
	var t0 := Time.get_ticks_msec()
	check(Data.levels.size() == 500 and Data.toys.size() == 22 and Data.plan.size() == 500, "counts")
	var args := OS.get_cmdline_user_args()
	if args[0] == "rules": rules(int(args[1]), int(args[2]))
	else: shapes()
	print("%s: %s in %d ms" % [" ".join(args), "ALL PASS" if fails == 0 else "%d FAILED" % fails, Time.get_ticks_msec() - t0])
	quit(1 if fails else 0)

func rules(part: int, of: int) -> void:
	# 1. the rules repeat every recorded game, tap by tap
	var games: Array = Data.ints(JSON.parse_string(FileAccess.get_file_as_string("res://tests/games.json")))
	var taps := 0
	for k0 in range(part, games.size(), of):
		var g: Dictionary = games[k0]
		var lv: Dictionary = Data.levels[g.n]
		var r := Rules.new(Data.toys[Data.plan[g.n].toy], lv)
		for k in g.taps.size():
			var got := "+"
			if g.taps[k] < 0: r.slots.append(-1)
			else: got = tell(r.tap(g.taps[k])) + " " + ".".join(r.available_list().map(str))
			taps += 1
			if got != g.log[k]:
				check(false, "level %d tap %d: got %s, web game had %s" % [g.n + 1, k, got, g.log[k]])
				break
		check(r.won() == g.won and r.peak == g.peak, "level %d ends differently" % (g.n + 1))
	print("%d games, %d taps replayed" % [ceili(float(games.size() - part) / of), taps])

func shapes() -> void:
	# 2. the shapes are the same as in the web game: every screw lands on its part and has the same covers
	for t in Data.toys.size():
		var def: Dictionary = Data.toys[t]
		var parts := {}
		for p in def.parts:
			var g := Node3D.new(); root.add_child(g)
			Shapes.build(g, p, Shapes.Paint.new())
			parts[p.id] = Shapes.meshes_in(g)
		for i in def.screws.size():
			var s: Dictionary = def.screws[i]
			var pos := Data.vec(s.pos); var n := Data.vec(s.normal)
			var h := Shapes.ray_hit(parts[s.part], pos + n * 6.0 + Vector3(0.0007, 0.0011, 0.0005), -n) # nudged off the seams between triangles
			check(not h.is_empty() and absf(h.distance - 6.0) < 0.03, "toy %d screw %d is not on its part (%s)" % [t + 1, i, h.get("distance", "miss")])
			for id in parts:
				if id == s.part: continue
				var c := Shapes.ray_hit(parts[id], pos - n * 0.02, n)
				var covered: bool = not c.is_empty() and c.distance < 0.93
				if covered: check(s.blockers.has(id), "toy %d screw %d should be covered by %s" % [t + 1, i, id])
		for id in parts: for m in parts[id]: check(m.mesh.get_aabb().has_volume(), "empty shape")
		for c in root.get_children(): c.free()
	# 3. front faces really face outward, as Godot's own shapes do
	for m in [Shapes.mesh("box", [1.0, 1.0, 1.0, 0.2]), Shapes.mesh("tor", [1.0, 0.2, TAU]), Shapes.mesh("half", []), BoxMesh.new()]:
		var a: Array = m.surface_get_arrays(0); var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]; var bad := 0
		for k in range(0, ix.size(), 3):
			var v := func(j): return a[Mesh.ARRAY_VERTEX][ix[k + j]]
			if (v.call(1) - v.call(0)).cross(v.call(2) - v.call(0)).dot(a[Mesh.ARRAY_NORMAL][ix[k]]) > 1e-9: bad += 1
		check(bad == 0, "%d faces inside out" % bad)
