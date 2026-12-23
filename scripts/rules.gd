class_name Rules
extends RefCounted
## The puzzle rules, without any graphics. A line-for-line match of the web game's logic.js,
## checked by tests/run_tests.gd against games recorded from the web version.

const CAP := 3 ## screws per box

var part_of: Array = []      ## screw -> part id
var blockers: Array = []     ## screw -> parts that cover it
var holds := {}              ## part id -> parts that must pop first
var colors: Array
var queue: Array
var boxes: Array = []        ## null, or {color, n}
var slots: Array = []        ## screw index, or -1 when empty
var key_of := {}             ## locked screw -> the key screw that frees it
var hidden := {}             ## screws whose colour is still unknown
var ice := {}                ## frozen screw -> how many screws must be out before it melts
var mate := {}               ## chained screws come out together
var snaps := {}              ## screws under a lid that opens and shuts on every screw taken
var top := {}                ## screw -> the one stacked on it
var removed := {}
var popped := {}
var left := {}
var peak := 0

func _init(toy: Dictionary, lv: Dictionary) -> void:
	for p in toy.parts:
		holds[p.id] = p.holds
		left[p.id] = 0
	for s in toy.screws:
		part_of.append(s.part)
		blockers.append(s.blockers)
		left[s.part] += 1
	for i in lv.get("stack", []): # an extra screw on top of each of these
		top[i] = part_of.size()
		part_of.append(part_of[i])
		blockers.append(blockers[i])
		left[part_of[i]] += 1
	colors = lv.colors
	for x in lv.get("locks", []): key_of[x[0]] = x[1]
	for i in lv.get("mystery", []): hidden[i] = true
	for x in lv.get("ice", []): ice[x[0]] = x[1]
	for x in lv.get("snaps", []): snaps[x[0]] = x[1]
	for x in lv.get("chains", []):
		mate[x[0]] = x[1]
		mate[x[1]] = x[0]
	for b in 2: boxes.append({color = lv.queue[b], n = 0} if b < lv.queue.size() else null)
	queue = lv.queue.slice(2)
	slots.resize(lv.get("slots", 5))
	slots.fill(-1)

func count() -> int: return part_of.size()
func won() -> bool: return removed.size() == part_of.size()
func used() -> int: return slots.size() - slots.count(-1)
func blocker(i: int) -> String:
	for p in blockers[i]:
		if not popped.has(p): return p
	return ""
func locked(i: int) -> bool: return key_of.has(i) and not removed.has(key_of[i])
func frozen(i: int) -> int: return maxi(0, ice.get(i, 0) - removed.size())
func on_top(i: int) -> int:
	var t: int = top.get(i, -1)
	return -1 if t < 0 or removed.has(t) else t
func free_to_go(i: int) -> bool:
	return not removed.has(i) and blocker(i) == "" and on_top(i) < 0 and not locked(i) and frozen(i) == 0
func ready(i: int) -> bool: return free_to_go(i) and (not mate.has(i) or free_to_go(mate[i]))
func lid_down(i: int) -> bool: return snaps.has(i) and (removed.size() + int(snaps[i])) % 2 == 1
## Lids shut on the player's turn, unless that would leave nothing to do.
func shut(i: int) -> bool:
	if not lid_down(i): return false
	for j in count():
		if not lid_down(j) and ready(j) and fits(j): return true
	return false
func available(i: int) -> bool: return ready(i) and not shut(i)
func available_list() -> Array:
	return range(count()).filter(available)

func box_for(color: int) -> int:
	var best := -1
	for b in boxes.size():
		if boxes[b] != null and boxes[b].color == color and (best < 0 or boxes[b].n > boxes[best].n): best = b
	return best

## Is there a hole or spare slot for this screw (and for the one chained to it)?
func fits(i: int) -> bool:
	if slots.size() - used() > 1: return true
	if not mate.has(i): return box_for(colors[i]) >= 0 or slots.has(-1)
	var was := [boxes, queue, slots]
	boxes = boxes.duplicate(true); queue = queue.duplicate(); slots = slots.duplicate()
	var ok := put(i, []) and put(mate[i], [])
	boxes = was[0]; queue = was[1]; slots = was[2]
	return ok

func stuck() -> bool:
	if slots.size() - used() > 1 or won(): return false
	return not available_list().any(fits)

func tap(i: int) -> Dictionary:
	if removed.has(i): return {ok = false, reason = "gone"}
	var by := blocker(i)
	if by != "": return {ok = false, reason = "blocked", by = by}
	if on_top(i) >= 0: return {ok = false, reason = "stacked", top = on_top(i)}
	if locked(i): return {ok = false, reason = "locked", key = key_of[i]}
	if frozen(i) > 0: return {ok = false, reason = "frozen", left = frozen(i)}
	if not ready(i): return {ok = false, reason = "chained", mate = mate[i]}
	if shut(i): return {ok = false, reason = "shut"}
	if not fits(i): return {ok = false, reason = "full", revealed = hidden.erase(i)}
	var ev: Array = []
	var out: Array = [i, mate[i]] if mate.has(i) else [i]
	for j in out:
		put(j, ev)
		peak = maxi(peak, used())
	for j in out:
		removed[j] = true
		left[part_of[j]] -= 1
		hidden.erase(j)
		for h in hidden.keys(): # taking any screw from a part shows the mystery colours on that part
			if part_of[h] == part_of[j]:
				hidden.erase(h)
				ev.append({t = "reveal", screw = h})
		for lock in key_of:
			if key_of[lock] == j: ev.append({t = "unlock", screw = lock, key = j})
	_pop_parts(ev)
	if won(): ev.append({t = "win"})
	elif stuck(): ev.append({t = "lose"})
	return {ok = true, events = ev, out = out}

## Moves one screw into a box or a spare slot.
func put(i: int, ev: Array) -> bool:
	var box := box_for(colors[i])
	if box >= 0:
		ev.append({t = "place", screw = i, box = box, hole = boxes[box].n})
		boxes[box].n += 1
		_settle(box, ev)
		return true
	var slot := slots.find(-1)
	if slot < 0: return false
	slots[slot] = i
	ev.append({t = "slot", screw = i, slot = slot})
	return true

func _settle(box: int, ev: Array) -> void:
	if boxes[box].n < CAP: return
	var next: int = queue.pop_front() if queue.size() else -1
	boxes[box] = null if next < 0 else {color = next, n = 0}
	ev.append({t = "done", box = box, next = next})
	for s in slots.size():
		var i: int = slots[s]
		if i < 0: continue
		var b := box_for(colors[i])
		if b < 0: continue
		slots[s] = -1
		ev.append({t = "move", screw = i, slot = s, box = b, hole = boxes[b].n})
		boxes[b].n += 1
		if boxes[b].n >= CAP: return _settle(b, ev)

func _pop_parts(ev: Array) -> void:
	var again := true
	while again:
		again = false
		for id in holds:
			if popped.has(id) or left[id] > 0: continue
			if holds[id].any(func(h): return not popped.has(h)): continue
			popped[id] = true
			ev.append({t = "pop", part = id})
			again = true
