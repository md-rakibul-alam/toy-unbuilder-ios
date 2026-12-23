extends SceneTree
## Plays the real game in a window and saves pictures:  godot --path . --resolution 390x844 -s tests/look.gd -- <folder> <what...>
## what: home | shelf | play:<level> | win:<level> | lose:<level> | taps:<level>
var main: Node
var dir := ""
func _initialize() -> void:
	var a := OS.get_cmdline_user_args(); dir = a[0]
	await process_frame
	if not (load("res://scripts/main.gd") as GDScript).can_instantiate(): print("SCRIPT DOES NOT LOAD"); quit(1); return
	create_timer(55).timeout.connect(func(): print("TOO SLOW, STOPPED"); quit(1))
	main = load("res://main.tscn").instantiate(); main.save_file = "user://test-save-%d.json" % OS.get_process_id()
	if FileAccess.file_exists(main.save_file): DirAccess.remove_absolute(main.save_file)
	root.add_child(main); main.sound.on = false; main.save.sound = false
	for w in a.slice(1):
		var p: PackedStringArray = w.split(":"); await call("do_" + p[0], int(p[1]) if p.size() > 1 else 0)
	DirAccess.remove_absolute(main.save_file); print("LOOK DONE"); quit()
func wait(sec: float) -> void: await create_timer(sec).timeout
func until(panel: Control) -> void:
	for k in 60: if not panel.visible: await wait(0.25)
	await wait(1.6)
func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
func do_notch(_k: int) -> void: main.fake_notch = Vector2(47, 24); main.layout()
func do_home(_k: int) -> void: main.go_home(); await wait(1.0); await shot("home")
func do_shelf(k: int) -> void:
	for t in Data.items: for l in t: if l < k: main.save.stars[l] = 1 + l % 3
	main.save.level = k; main.open_shelf(); await wait(3.0); await shot("shelf"); main.save.stars = {}; main.save.level = 0
func do_play(k: int) -> void: main.play(k - 1); await wait(1.6); await shot("play%d" % k)
func press(at: Vector2) -> void: # a real finger, through the whole input system
	for down in [true, false]:
		var e := InputEventScreenTouch.new(); e.index = 0; e.position = root.get_final_transform() * at; e.pressed = down
		Input.parse_input_event(e); await process_frame; await process_frame
func do_win(k: int) -> void:
	main.play(k - 1); await wait(0.6); var shots := 0
	for i in main.lv.order:
		if main.game.removed.has(i): continue
		main.tap_screw(i)
		if not main.game.removed.has(i): print("STUCK level %d at %d" % [k, i]); return
		shots += 1; await wait(0.12)
		if shots == main.lv.order.size() / 2: await shot("mid%d" % k)
	await until(main.ui.win); await shot("win%d" % k); print("level %d: %s, stars %s" % [k, "WON" if main.ui.win.visible else "NOT WON", main.save.stars.get(k - 1)])
func do_lose(k: int) -> void:
	main.play(k - 1); await wait(0.5)
	while not main.busy and not main.game.won():
		var a: Array = main.game.available_list().filter(main.game.fits); var bad := a.filter(func(i): return main.game.box_for(main.lv.colors[i]) < 0)
		main.tap_screw((bad if bad.size() else a)[0]); await wait(0.05)
	await until(main.ui.lose); await shot("lose%d" % k); print("level %d: %s" % [k, "LOST" if main.ui.lose.visible else "NOT LOST"])
## Every screw is turned to the front and tapped with a finger at its place on the screen.
func do_taps(k: int) -> void:
	main.play(k - 1); await wait(0.6); var miss := 0; var total := 0
	for i in main.lv.order:
		if main.game.removed.has(i): continue
		main.face(i); await wait(0.55); total += 1
		await press(main.spot(main.heads[i].node, 0.16))
		if not main.game.removed.has(i): miss += 1; main.tap_screw(i)
		await wait(0.05)
	print("level %d: %d taps, %d missed" % [k, total, miss])

func check(ok: bool, what: String) -> void: print("ok    " if ok else "WRONG ", what)
func tap_button(b: Control) -> void: await press(b.global_position + b.size / 2)
## The rules for extra slots, by pressing the real buttons.
func do_slots(k: int) -> void:
	var g := main
	g.play(k - 1); await wait(0.6); g.save.coins = 250; g.wallet(); var had: int = g.game.slots.size()
	await tap_button(g.ui.extra); check(g.game.slots.size() == had + 1 and g.save.coins == 150, "first slot costs 100 coins")
	await tap_button(g.ui.extra); check(g.ui.ads.visible and g.ui.ads.size == root.get_visible_rect().size and g.game.slots.size() == had + 1, "second one asks for an advert, even with 150 coins"); await wait(0.3); await shot("ad")
	await tap_button(g.ui.ads._button); await wait(0.2); check(not g.ui.ads.visible and g.game.slots.size() == had + 1, "skipping the advert gives nothing")
	await tap_button(g.ui.extra); await wait(5.4); await tap_button(g.ui.ads._button); await wait(0.2)
	check(g.game.slots.size() == had + 2 and g.save.coins == 150 and g.ui.extra.disabled, "watching it gives the slot, and no more can be added")
	g.play(k); await wait(0.6); g.save.coins = 60; g.wallet(); had = g.game.slots.size()
	await tap_button(g.ui.extra); await wait(5.4); await tap_button(g.ui.ads._button); await wait(0.2)
	g.save.coins = 500; g.wallet(); await tap_button(g.ui.extra); await wait(0.2)
	check(g.game.slots.size() == had + 1 and g.save.coins == 500 and g.ui.extra.disabled, "too few coins: one slot by advert, and only that one")
## Drag, menus, hint and what is kept after closing the game.
func do_menus(_k: int) -> void:
	var g := main; g.save.level = 4; g.go_home(); await wait(0.4)
	await tap_button(g.ui.w.play); await wait(0.7); check(g.mode == "play" and g.n == 4, "play button")
	var y: float = g.yaw; var out: int = g.game.removed.size(); var e := InputEventScreenTouch.new(); e.position = root.get_final_transform() * Vector2(150, 420); e.pressed = true; Input.parse_input_event(e); await process_frame
	for x in 10: var d := InputEventScreenDrag.new(); d.position = root.get_final_transform() * Vector2(160 + x * 10, 420); d.relative = Vector2(10, 0); Input.parse_input_event(d); await process_frame
	e = e.duplicate(); e.position = root.get_final_transform() * Vector2(250, 420); e.pressed = false; Input.parse_input_event(e); await process_frame; await process_frame
	check(g.yaw - y > 0.5 and g.game.removed.size() == out, "dragging spins the toy and takes no screw")
	var c: int = g.save.coins; await tap_button(g.ui.hint); await wait(0.8); check(g.save.coins == c - 10 and g.ui.finger.visible, "hint costs 10 and points"); await shot("hint")
	await tap_button(g.ui.w.again); await wait(0.3); check(g.mode == "play" and g.game.removed.is_empty(), "restart")
	await tap_button(g.ui.w.back); await wait(0.3); check(g.mode == "home", "back")
	await tap_button(g.ui.snd); check(g.save.sound and g.sound.on, "sound on"); await tap_button(g.ui.snd)
	await tap_button(g.ui.w.shelf); await wait(1.2); check(g.mode == "shelf", "shelf")
	await tap_button(g.ui.pictures[0][0]); await wait(0.4); check(g.mode == "play" and g.n == 0, "a picture on the shelf starts its level")
	g.save.stars = {0: 3, 2: 1}; g.save.coins = 77; g.store(); g.save = {level = 0, coins = 0, stars = {}, sound = true, seen = {}}; g.load_save()
	check(g.save.level == 4 and g.save.coins == 77 and g.save.stars == {0: 3, 2: 1}, "progress is kept")
	g.save.sound = false
## Loads a range of levels and draws each once: load:<first> does 100.
func do_load(k: int) -> void:
	var t := Time.get_ticks_msec(); var worst := 0
	for i in range(k - 1, k + 99):
		var t1 := Time.get_ticks_msec(); main.play(i); worst = maxi(worst, Time.get_ticks_msec() - t1); await process_frame
	print("levels %d-%d loaded in %d ms, slowest %d ms" % [k, k + 99, Time.get_ticks_msec() - t, worst])
## The app icon: icon:0 in a square window (SIZE=1024x1024) writes icon.png.
func do_icon(_k: int) -> void:
	main.load_toy(0); main.mode = "won"; main.ui.hide(); main.prize.hide(); main.yaw = -0.42; main.pitch = 0.12; main.vy = 0
	for i in main.heads.size(): main.heads[i].node.visible = main.heads[i].node.position.y > 1.5
	main.mode = "icon"; main.layout(); main.root.position.y = -2.15; main.want = 6.2; main.dist = 6.2; main.shift = 0; main.cam.frustum_offset = Vector2.ZERO; main.blink = 9.0
	await wait(0.3); main.blink = 9.0; await shot("icon")
