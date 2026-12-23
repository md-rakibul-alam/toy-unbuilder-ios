class_name Data
## Toys, levels and the plan of which toy appears when. Made by tools/export-data.mjs.

static var toys: Array = _read("toys")
static var levels: Array = _read("levels")
static var _plan: Dictionary = _read("plan")
static var finishes: Array = _plan.finish
static var plan: Array = _plan.plan
static var items: Array = _plan.items ## items[toy][finish] = the level where that surprise is first found

static func _read(file: String) -> Variant:
	return ints((load("res://data/%s.json" % file) as JSON).data)

## JSON numbers all arrive as floats; whole ones become ints again.
static func ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Array:
		for i in v.size(): v[i] = ints(v[i])
	elif v is Dictionary:
		for k in v: v[k] = ints(v[k])
	return v

## After the last level, the hardest half comes round again.
static func base(n: int) -> int:
	var half := levels.size() / 2
	return n if n < levels.size() else half + (n - levels.size()) % half
static func plan_of(n: int) -> Dictionary: return plan[base(n)]
static func is_new(n: int) -> bool: return n < plan.size() and plan[n].isNew
static func new_total() -> int: return plan.filter(func(p): return p.isNew).size()
static func vec(a: Array, at := 0) -> Vector3: return Vector3(a[at], a[at + 1], a[at + 2])
