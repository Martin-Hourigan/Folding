extends Control
## The sheet laid flat: where to cut and where to fold. Lines are drawn here
## with a finger (or the mouse), snapping to corners, ends, crossings, middles
## and the centimetre grid.

signal changed(before: Dictionary)  # a line was added, moved or the base set
signal picked                       # the selection changed

const SNAP_PX := 22.0
const CARD := Color("c49a6c")
const CARD_OFF := Color("8f7151")
const PAPER := Color("f1ede4")
const PAPER_OFF := Color("b9b4a8")
const CUT := Color("b3261e")
const VALLEY := Color("1f5fbf")
const MOUNTAIN := Color("d9731a")
const LOOSE := Color("7d7d7d")
const PICK := Color(1.0, 0.86, 0.2, 0.85)
const MIRROR := Color("7b3fbf")

var pat  # the Pattern
var mode := "fold"  # fold, cut, pick, base
var grid := true
var step := 1.0  # cm between grid points
var picked_line := -1
var clash := {}  # and folds too thick to make
var steps := {}  # line -> the step it's folded in (1, 2, ...)
var zoom := 20.0  # px per cm
var off := Vector2.ZERO  # where the sheet's corner is, px
var _from = null  # drawing: the start point (cm)
var _to := Vector2.ZERO
var _to_snapped := false
var _end := -1  # dragging an end of the picked line: 0 a, 1 b
var _before := {}
var _panning := false
var _font: Font


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = get_theme_default_font()


func fit() -> void:
	if size.x < 10.0 or pat == null:
		return
	zoom = minf((size.x - 40.0) / pat.w, (size.y - 90.0) / pat.h)
	off = (size - Vector2(pat.w, pat.h) * zoom) * 0.5 - Vector2(0, 20)


func cm(px: Vector2) -> Vector2:
	return (px - off) / zoom


func px(c: Vector2) -> Vector2:
	return off + c * zoom


# ── Input (main hands it over in this view's own pixels) ───────────────────────

func press(at: Vector2) -> void:
	_panning = false
	_end = -1
	# the ends of the picked line can be moved whatever the tool
	if picked_line >= 0 and mode != "base":
		var pl: Dictionary = pat.lines[picked_line]
		for i in 2:
			if px(pl.a if i == 0 else pl.b).distance_to(at) < SNAP_PX * 1.3:
				_end = i
				_before = pat.to_dict()
				return
	match mode:
		"fold", "cut":
			var s := snap(at)
			_from = s[0]
			_to = s[0]
			_to_snapped = s[1]
		"pick":
			var hit: int = pat.line_at(cm(at), SNAP_PX / zoom)
			if hit != picked_line:
				picked_line = hit
				picked.emit()
			_panning = hit < 0
		"base":
			var f: int = pat.face_at(cm(at))
			if f >= 0:
				var before: Dictionary = pat.to_dict()
				pat.base = cm(at)
				pat.build()
				changed.emit(before)
	queue_redraw()


func drag(at: Vector2, rel: Vector2) -> void:
	if _from != null:
		var s := snap(at, _from)
		_to = s[0]
		_to_snapped = s[1]
	elif _end >= 0:
		var l: Dictionary = pat.lines[picked_line]
		var p: Vector2 = snap(at, l.b if _end == 0 else l.a, picked_line)[0]
		if _end == 0:
			l.a = p
		else:
			l.b = p
		var t: int = pat.twin_of(picked_line)
		if t >= 0:
			pat.lines[t].a = pat.mirrored(l.a)
			pat.lines[t].b = pat.mirrored(l.b)
		pat.build()
	elif _panning or mode == "base":
		off += rel
	queue_redraw()


func release() -> void:
	if _from != null:
		var from: Vector2 = _from
		_from = null
		if from.distance_to(_to) > 0.1:
			var cl: Array = pat.clip(from, _to)
			if not cl.is_empty():
				var before: Dictionary = pat.to_dict()
				var at: int = pat.lines.size()
				pat.add_line({"a": cl[0], "b": cl[1], "kind": mode, "angle": 90.0 if mode == "fold" else 0.0, "step": pat.next_step()})
				pat.build()
				picked_line = at
				changed.emit(before)
				picked.emit()
	elif _end >= 0:
		_end = -1
		var l: Dictionary = pat.lines[picked_line]
		if l.a.distance_to(l.b) < 0.1:
			var t: int = pat.twin_of(picked_line)
			if t > picked_line:
				pat.lines.remove_at(t)
			pat.lines.remove_at(picked_line)
			if t >= 0 and t < picked_line:
				pat.lines.remove_at(t)
			picked_line = -1
			pat.build()
			picked.emit()
		changed.emit(_before)
	_panning = false
	queue_redraw()


## A second finger came down: forget the line being drawn or the end being moved.
func cancel() -> void:
	if _end >= 0:
		pat.from_dict(_before)
	_from = null
	_end = -1
	_panning = false
	queue_redraw()


## Two fingers (or the wheel): zoom by k about a point, and move.
func pinch(at: Vector2, k: float, rel := Vector2.ZERO) -> void:
	var c := cm(at)
	zoom = clampf(zoom * k, 2.0, 400.0)
	off = at - c * zoom + rel
	queue_redraw()


## The point to put a line's end at, near pixel at: [cm, snapped?].
func snap(at: Vector2, from = null, skip := -1) -> Array:
	var p := cm(at)
	var reach := SNAP_PX / zoom
	var best = null
	var bd := reach
	# corners, line ends and crossings, then middles
	var spots: Array = []
	for v in pat.verts:
		spots.append(v)
	for i in pat.lines.size():
		if i != skip:
			spots.append((pat.lines[i].a + pat.lines[i].b) * 0.5)
	for e in [[Vector2(0, 0), Vector2(pat.w, 0)], [Vector2(0, 0), Vector2(0, pat.h)], [Vector2(pat.w, 0), Vector2(pat.w, pat.h)], [Vector2(0, pat.h), Vector2(pat.w, pat.h)]]:
		spots.append((e[0] + e[1]) * 0.5)
	if pat.mirror:
		spots.append(Vector2(pat.w * 0.5, pat.h * 0.5))
	if skip >= 0:  # the end being dragged shouldn't stick to itself
		var l: Dictionary = pat.lines[skip]
		spots = spots.filter(func(s): return s.distance_to(l.a) > 0.001 and s.distance_to(l.b) > 0.001)
	for s in spots:
		if s.distance_to(p) < bd:
			bd = s.distance_to(p)
			best = s
	if best != null:
		return [best, true]
	if grid:
		var g := (p / step).round() * step
		g = g.clamp(Vector2.ZERO, Vector2(pat.w, pat.h))
		if g.distance_to(p) < reach:
			return [g, true]
	# along a line or the sheet's edge
	var segs := [[Vector2(0, 0), Vector2(pat.w, 0)], [Vector2(0, 0), Vector2(0, pat.h)], [Vector2(pat.w, 0), Vector2(pat.w, pat.h)], [Vector2(0, pat.h), Vector2(pat.w, pat.h)]]
	for i in pat.lines.size():
		if i != skip:
			segs.append([pat.lines[i].a, pat.lines[i].b])
	if pat.mirror:
		segs.append([Vector2(pat.w * 0.5, 0), Vector2(pat.w * 0.5, pat.h)])
	for s in segs:
		var q := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		if q.distance_to(p) < bd:
			bd = q.distance_to(p)
			best = q
	if best != null:
		return [best, true]
	# straight across, up and down, or at 45
	if from != null:
		var d: Vector2 = p - from
		var a := snappedf(d.angle(), PI / 4.0)
		if absf(angle_difference(d.angle(), a)) < 0.06:
			p = from + Vector2.from_angle(a) * d.length()
	return [p.clamp(Vector2.ZERO, Vector2(pat.w, pat.h)), false]


# ── Drawing ────────────────────────────────────────────────────────────────────

func _draw() -> void:
	if pat == null:
		return
	var paper: bool = pat.stuff == "paper"
	# what's cut off from the main piece is darker
	for i in pat.faces.size():
		var f: Dictionary = pat.faces[i]
		var main: bool = f.piece == pat.main_piece
		var col: Color = (PAPER if main else PAPER_OFF) if paper else (CARD if main else CARD_OFF)
		var pts := PackedVector2Array()
		for p in f.poly:
			pts.append(px(p))
		for k in range(0, f.tris.size(), 3):
			draw_colored_polygon(PackedVector2Array([pts[f.tris[k]], pts[f.tris[k + 1]], pts[f.tris[k + 2]]]), col)
	_grid()
	var ink := Color(0, 0, 0, 0.55)
	draw_polyline(PackedVector2Array([px(Vector2.ZERO), px(Vector2(pat.w, 0)), px(Vector2(pat.w, pat.h)), px(Vector2(0, pat.h)), px(Vector2.ZERO)]), ink, 2.0, true)
	if pat.mirror:
		_dashed(px(Vector2(pat.w * 0.5, 0)), px(Vector2(pat.w * 0.5, pat.h)), MIRROR, 2.0, [4.0, 6.0])
	if picked_line >= 0 and picked_line < pat.lines.size():
		var l: Dictionary = pat.lines[picked_line]
		draw_line(px(l.a), px(l.b), PICK, 10.0, true)
		var t: int = pat.twin_of(picked_line)
		if t >= 0:
			draw_line(px(pat.lines[t].a), px(pat.lines[t].b), Color(PICK, 0.4), 10.0, true)
	for i in pat.lines.size():
		_line(i, false)
	for i in pat.lines.size():
		_line(i, true)
	if picked_line >= 0 and picked_line < pat.lines.size():
		var l: Dictionary = pat.lines[picked_line]
		for e in [l.a, l.b]:
			draw_circle(px(e), 9.0, PICK)
			draw_circle(px(e), 9.0, Color.BLACK, false, 2.0, true)
		_length(l.a, l.b)
	# the face that stays flat: a pin
	if pat.root >= 0:
		var c: Vector2 = px(pat.faces[pat.root].centre)
		draw_circle(c, 8.0, Color("2e2a26"))
		draw_circle(c, 4.0, Color("e8e2d6"))
	if _from != null:
		var col := CUT if mode == "cut" else VALLEY
		if mode == "cut":
			draw_line(px(_from), px(_to), col, 3.0, true)
		else:
			_dashed(px(_from), px(_to), col, 3.0, [10.0, 7.0])
		draw_circle(px(_from), 5.0, col)
		draw_circle(px(_to), 7.0 if _to_snapped else 4.0, col, not _to_snapped, 2.0, true)
		if pat.mirror:
			_dashed(px(pat.mirrored(_from)), px(pat.mirrored(_to)), Color(col, 0.5), 3.0, [10.0, 7.0] if mode == "fold" else [30.0, 0.0])
		_length(_from, _to)


func _grid() -> void:
	var col := Color(0, 0, 0, 0.07)
	var col5 := Color(0, 0, 0, 0.14)
	var every := 1 if zoom * step >= 10.0 else 5
	var x := 0.0
	var n := 0
	while x <= pat.w + 0.001:
		if n % every == 0:
			draw_line(px(Vector2(x, 0)), px(Vector2(x, pat.h)), col5 if n % 5 == 0 else col, 1.0)
		x += step
		n += 1
	var y := 0.0
	n = 0
	while y <= pat.h + 0.001:
		if n % every == 0:
			draw_line(px(Vector2(0, y)), px(Vector2(pat.w, y)), col5 if n % 5 == 0 else col, 1.0)
		y += step
		n += 1


## A line (or, label: how far and when it folds, over all the lines).
func _line(i: int, label: bool) -> void:
	var l: Dictionary = pat.lines[i]
	var a := px(l.a)
	var b := px(l.b)
	if l.kind == "cut":
		if not label:
			draw_line(a, b, CUT, 3.0, true)
		return
	var col := VALLEY if l.angle >= 0.0 else MOUNTAIN
	if pat.loose.has(i):
		col = LOOSE
	if label:
		_label(i, a, b, col)
		return
	if clash.has(i):
		draw_line(a, b, Color(1, 0.1, 0.1, 0.45), 9.0, true)
	if l.angle >= 0.0:
		_dashed(a, b, col, 3.0, [10.0, 7.0])
	else:
		_dashed(a, b, col, 3.0, [12.0, 5.0, 3.0, 5.0])


func _label(i: int, a: Vector2, b: Vector2, col: Color) -> void:
	var l: Dictionary = pat.lines[i]
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	if n.y > 0.0 or (n.y == 0.0 and n.x > 0.0):
		n = -n
	var txt := "%d°" % roundi(absf(l.angle))
	if steps.has(i) and steps.values().max() > 1:
		txt = "%d: %s" % [steps[i], txt]
	var m := (a + b) * 0.5 + n * 14.0
	var sz := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	draw_rect(Rect2(m - sz * 0.5 - Vector2(3, 0), sz + Vector2(6, 0)), Color(1, 1, 1, 0.75))
	draw_string(_font, m + Vector2(-sz.x * 0.5, sz.y * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)


func _length(a: Vector2, b: Vector2) -> void:
	var txt := "%.1f cm" % a.distance_to(b)
	var m := (px(a) + px(b)) * 0.5 + Vector2(12, 26)
	var sz := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	draw_rect(Rect2(m - Vector2(4, sz.y * 0.8), sz + Vector2(8, 4)), Color(0, 0, 0, 0.7))
	draw_string(_font, m, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)


func _dashed(a: Vector2, b: Vector2, col: Color, wd: float, pattern: Array) -> void:
	var len := a.distance_to(b)
	if len < 0.5:
		return
	var d := (b - a) / len
	var t := 0.0
	var k := 0
	while t < len:
		var s: float = pattern[k % pattern.size()]
		if k % 2 == 0:
			draw_line(a + d * t, a + d * minf(t + s, len), col, wd, true)
		t += s
		k += 1
