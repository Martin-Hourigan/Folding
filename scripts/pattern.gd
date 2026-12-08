extends RefCounted
## The sheet and the lines drawn on it, and what they make: the faces the lines
## split the sheet into, the folds joining them, and where each face goes when
## the folds are folded, with the sheet's thickness. Flat coordinates are centimetres from the sheet's top
## left corner; folded, the sheet lies on the XZ plane (flat y is z) with its
## front facing up (+Y). A valley fold lifts the far side up toward the front.

const TOL := 0.002  # cm: points this close together are the same point
const PAPER_MM := 0.1  # how thick paper is
const RANK := {"bridge": 0, "fold": 1, "cut": 2, "edge": 3}  # which wins where lines lie on each other

var w := 30.0
var h := 20.0
var stuff := "card"  # card or paper
var card_mm := 3.0     # how thick the cardboard is
var lines: Array = []  # {a: Vector2, b: Vector2, kind: "cut"/"fold", angle: degrees (+ valley, - mountain), step: which fold first, twin: pair id (-1 none)}
var mirror := false    # lines drawn get a twin mirrored across the middle
var base := Vector2(-1, -1)  # a point in the face that stays flat; off the sheet: the biggest face

# worked out by build()
var verts := PackedVector2Array()
var edges: Array = []   # [u, v, kind, line]
var faces: Array = []   # {poly, tris, area, centre, piece}
var hinges: Array = []  # {f, g, line, a, b}: f is left of a->b, g right
var loose := {}         # line -> true: a fold with the same face on both sides (folds nothing)
var pieces: Array = []  # [faces]: what stays together
var root := -1          # the face that stays flat
var main_piece := -1
var _he := {}           # half-edge u*N+v -> face (-1 outside)
var _adj: Array = []    # face -> [hinges]
var _plan_key := ""     # the sheet the fold plan was worked out for
var _plan_done := {}
var _insets: Array = [] # face -> its outline pulled in a little (for bumping)


# ── Saving ─────────────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var ls := []
	for l in lines:
		ls.append({"a": [l.a.x, l.a.y], "b": [l.b.x, l.b.y], "kind": l.kind, "angle": l.angle, "step": l.step, "twin": l.get("twin", -1)})
	return {"w": w, "h": h, "stuff": stuff, "card_mm": card_mm, "mirror": mirror, "base": [base.x, base.y], "lines": ls}


func from_dict(d: Dictionary) -> void:
	w = float(d.get("w", 30.0))
	h = float(d.get("h", 20.0))
	stuff = str(d.get("stuff", "card"))
	card_mm = float(d.get("card_mm", 3.0))
	mirror = bool(d.get("mirror", false))
	var b: Array = d.get("base", [-1, -1])
	base = Vector2(b[0], b[1])
	lines = []
	for l in d.get("lines", []):
		lines.append({"a": Vector2(l.a[0], l.a[1]), "b": Vector2(l.b[0], l.b[1]), "kind": str(l.kind), "angle": float(l.angle), "step": int(l.get("step", lines.size() + 1)), "twin": int(l.get("twin", -1))})
	build()


# ── Lines ──────────────────────────────────────────────────────────────────────

## The part of a->b on the sheet, or [] if none of it is.
func clip(a: Vector2, b: Vector2) -> Array:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for side in [[-d.x, a.x], [d.x, w - a.x], [-d.y, a.y], [d.y, h - a.y]]:
		var p: float = side[0]
		var q: float = side[1]
		if absf(p) < 1e-9:
			if q < 0.0:
				return []
		else:
			var r := q / p
			if p < 0.0:
				t0 = maxf(t0, r)
			else:
				t1 = minf(t1, r)
	if t1 - t0 < 1e-6:
		return []
	return [a + d * t0, a + d * t1]


## The step a new fold goes in: after all the others.
func next_step() -> int:
	var most := 0
	for l in lines:
		most = maxi(most, int(l.step))
	return most + 1


## Point p mirrored across the middle of the sheet (left to right).
func mirrored(p: Vector2) -> Vector2:
	return Vector2(w - p.x, p.y)


## The other line of line i's mirrored pair, or -1.
func twin_of(i: int) -> int:
	var t: int = lines[i].get("twin", -1)
	if t < 0:
		return -1
	for j in lines.size():
		if j != i and lines[j].get("twin", -1) == t:
			return j
	return -1


## Add line l (and, in mirror mode, its mirror image, unless it's its own).
func add_line(l: Dictionary) -> void:
	l.twin = -1
	lines.append(l)
	if not mirror:
		return
	var ma := mirrored(l.a)
	var mb := mirrored(l.b)
	if (ma.distance_to(l.a) < 0.01 and mb.distance_to(l.b) < 0.01) or (ma.distance_to(l.b) < 0.01 and mb.distance_to(l.a) < 0.01):
		return
	var t := 0
	for o in lines:
		t = maxi(t, int(o.get("twin", -1)) + 1)
	l.twin = t
	var m := l.duplicate()
	m.a = ma
	m.b = mb
	lines.append(m)


## The line nearest point p (cm) within reach, or -1.
func line_at(p: Vector2, reach: float) -> int:
	var best := -1
	for i in lines.size():
		var q := Geometry2D.get_closest_point_to_segment(p, lines[i].a, lines[i].b)
		if q.distance_to(p) < reach:
			reach = q.distance_to(p)
			best = i
	return best


## The face point p (cm) is in, or -1.
func face_at(p: Vector2) -> int:
	for i in faces.size():
		if Geometry2D.is_point_in_polygon(p, faces[i].poly):
			return i
	return -1


# ── Working out the faces ──────────────────────────────────────────────────────

func build() -> void:
	verts = PackedVector2Array()
	edges = []
	faces = []
	hinges = []
	loose = {}
	pieces = []
	_he = {}
	var segs := []
	var c := [Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]
	for i in 4:
		segs.append([c[i], c[(i + 1) % 4], "edge", -1])
	for i in lines.size():
		var l: Dictionary = lines[i]
		var cl := clip(l.a, l.b)
		if not cl.is_empty() and cl[0].distance_to(cl[1]) > TOL * 4.0:
			segs.append([cl[0], cl[1], l.kind, i])
	# every point where segments meet, on each segment in order
	var on := []
	for s in segs:
		on.append([])
	for i in segs.size():
		var s: Array = segs[i]
		_mark(on[i], s, s[0])
		_mark(on[i], s, s[1])
		for j in segs.size():
			if j == i:
				continue
			var o: Array = segs[j]
			var x = Geometry2D.segment_intersects_segment(s[0], s[1], o[0], o[1])
			if x != null:
				_mark(on[i], s, x)
			for e in [o[0], o[1]]:
				if Geometry2D.get_closest_point_to_segment(e, s[0], s[1]).distance_to(e) < TOL * 2.0:
					_mark(on[i], s, e)
	var at := {}  # Vector2i(u, v) -> edge
	for i in segs.size():
		var pts: Array = on[i]
		pts.sort_custom(func(p, q): return p[0] < q[0])
		for k in range(1, pts.size()):
			var u: int = pts[k - 1][1]
			var v: int = pts[k][1]
			if u != v:
				_add_edge(at, u, v, segs[i][2], segs[i][3])
	_bridge(at)
	_trace()
	_join()


func _vid(p: Vector2) -> int:
	for i in verts.size():
		if verts[i].distance_to(p) < TOL:
			return i
	verts.append(p)
	return verts.size() - 1


func _mark(list: Array, s: Array, p: Vector2) -> void:
	var d: Vector2 = s[1] - s[0]
	list.append([(p - s[0]).dot(d) / d.length_squared(), _vid(p)])


func _add_edge(at: Dictionary, u: int, v: int, kind: String, line: int) -> void:
	var k := Vector2i(mini(u, v), maxi(u, v))
	if at.has(k):
		var e: Array = edges[at[k]]
		if RANK[kind] > RANK[e[2]]:
			e[2] = kind
			e[3] = line
		return
	at[k] = edges.size()
	edges.append([u, v, kind, line])


## Lines that touch nothing else (a hole cut out in the middle) are joined to
## the rest by an invisible bridge, so every face is one loop.
func _bridge(at: Dictionary) -> void:
	for _guard in 200:
		var up := range(verts.size())
		var find := func(x: int) -> int:
			while up[x] != x:
				x = up[x]
			return x
		for e in edges:
			var a: int = find.call(e[0])
			var b: int = find.call(e[1])
			if a != b:
				up[a] = b
		var outer: int = find.call(0)
		# the leftmost point of something not joined to the sheet's edge
		var p := -1
		for i in verts.size():
			if find.call(i) != outer and (p < 0 or verts[i].x < verts[p].x):
				p = i
		if p < 0:
			return
		var pc: int = find.call(p)
		var pp := verts[p]
		var best := -INF
		var hit := -1
		for ei in edges.size():
			var e: Array = edges[ei]
			if find.call(e[0]) == pc:
				continue
			var a := verts[e[0]]
			var b := verts[e[1]]
			if (a.y - pp.y) * (b.y - pp.y) > 0.0 or absf(a.y - b.y) < 1e-9:
				continue
			var x := a.x + (b.x - a.x) * (pp.y - a.y) / (b.y - a.y)
			if x < pp.x and x > best:
				best = x
				hit = ei
		if hit < 0:
			return
		var e: Array = edges[hit]
		var q := Vector2(best, pp.y)
		var qi := -1
		for k in [e[0], e[1]]:
			if verts[k].distance_to(q) < TOL:
				qi = k
		if qi < 0:
			verts.append(q)
			qi = verts.size() - 1
			at.erase(Vector2i(mini(e[0], e[1]), maxi(e[0], e[1])))
			var v: int = e[1]
			e[1] = qi
			at[Vector2i(mini(e[0], qi), maxi(e[0], qi))] = hit
			_add_edge(at, qi, v, e[2], e[3])
		_add_edge(at, p, qi, "bridge", -1)


## Walk round every face: at each corner take the next edge clockwise.
func _trace() -> void:
	var n := verts.size()
	var nb := []
	for i in n:
		nb.append([])
	for e in edges:
		nb[e[0]].append(e[1])
		nb[e[1]].append(e[0])
	for i in n:
		var o := verts[i]
		nb[i].sort_custom(func(p, q): return (verts[p] - o).angle() < (verts[q] - o).angle())
	var seen := {}
	for e in edges:
		for dir in 2:
			var u: int = e[dir]
			var v: int = e[1 - dir]
			if seen.has(u * n + v):
				continue
			var loop := []
			var keys := []
			while not seen.has(u * n + v):
				seen[u * n + v] = true
				keys.append(u * n + v)
				loop.append(u)
				var around: Array = nb[v]
				var wv: int = around[(around.find(u) - 1 + around.size()) % around.size()]
				u = v
				v = wv
			var poly := PackedVector2Array()
			for k in _unspike(loop):
				poly.append(verts[k])
			var area := 0.0
			for k in poly.size():
				area += poly[k].cross(poly[(k + 1) % poly.size()])
			area *= 0.5
			var fi := -1
			if area > TOL * TOL and poly.size() >= 3:
				fi = faces.size()
				faces.append(_face(poly, area))
			for k in keys:
				_he[k] = fi


## A loop without the out-and-back bits where a line pokes into a face and stops.
func _unspike(loop: Array) -> Array:
	var l := loop.duplicate()
	var changed := true
	while changed and l.size() >= 3:
		changed = false
		var n := l.size()
		for i in n:
			if l[(i - 1 + n) % n] == l[(i + 1) % n]:
				var drop := [i, (i + 1) % n]
				var out := []
				for k in n:
					if not k in drop:
						out.append(l[k])
				l = out
				changed = true
				break
	return l


func _face(poly: PackedVector2Array, area: float) -> Dictionary:
	var tris := Geometry2D.triangulate_polygon(poly)
	if tris.is_empty():
		tris = PackedInt32Array()
		for k in range(1, poly.size() - 1):
			tris.append_array([0, k, k + 1])
	var c := Vector2.ZERO
	var sum := 0.0
	for k in range(0, tris.size(), 3):
		var a := poly[tris[k]]
		var b := poly[tris[k + 1]]
		var d := poly[tris[k + 2]]
		var ta := absf((b - a).cross(d - a)) * 0.5
		c += (a + b + d) / 3.0 * ta
		sum += ta
	return {"poly": poly, "tris": tris, "area": area, "centre": c / maxf(sum, 1e-9), "piece": -1}


## Folds between two faces become hinges; faces joined by hinges are a piece.
func _join() -> void:
	var n := verts.size()
	var hinged := {}
	var seen := {}
	for e in edges:
		if e[2] != "fold":
			continue
		var f: int = _he.get(e[0] * n + e[1], -1)
		var g: int = _he.get(e[1] * n + e[0], -1)
		if f < 0 or g < 0 or f == g:
			continue
		hinged[e[3]] = true
		var k := Vector3i(mini(f, g), maxi(f, g), e[3])
		if seen.has(k):
			continue
		seen[k] = true
		hinges.append({"f": f, "g": g, "line": e[3], "a": verts[e[0]], "b": verts[e[1]]})
	for i in lines.size():
		if lines[i].kind == "fold" and not hinged.has(i):
			loose[i] = true
	_adj = []
	for i in faces.size():
		_adj.append([])
	for hi in hinges.size():
		_adj[hinges[hi].f].append(hi)
		_adj[hinges[hi].g].append(hi)
	for i in faces.size():
		if faces[i].piece >= 0:
			continue
		var piece := [i]
		faces[i].piece = pieces.size()
		var k := 0
		while k < piece.size():
			for hi in _adj[piece[k]]:
				var o: int = _other(hinges[hi], piece[k])
				if faces[o].piece < 0:
					faces[o].piece = pieces.size()
					piece.append(o)
			k += 1
		pieces.append(piece)
	root = face_at(base)
	if root < 0:
		var most := -1.0
		for p in pieces.size():
			var a := 0.0
			for f in pieces[p]:
				a += faces[f].area
			if a > most:
				most = a
				main_piece = p
		root = _biggest(pieces[main_piece]) if main_piece >= 0 else -1
		if root >= 0:  # stays put when lines are drawn through it later
			base = faces[root].centre
	else:
		main_piece = faces[root].piece


func _other(hg: Dictionary, f: int) -> int:
	return hg.g if hg.f == f else hg.f


func _biggest(piece: Array) -> int:
	var best: int = piece[0]
	for f in piece:
		if faces[f].area > faces[best].area:
			best = f
	return best


# ── Folding ────────────────────────────────────────────────────────────────────

## How thick the sheet is, cm.
func thickness() -> float:
	return (PAPER_MM if stuff == "paper" else card_mm) / 10.0


## Whether face f is shown folded: offcuts with no folds in them aren't.
func shown(f: int) -> bool:
	var p: int = faces[f].piece
	return p == main_piece or pieces[p].size() > 1


## Where every face goes with the folds folded this far (0 flat, 1 all the
## way). Folds are made in steps, in order (each fold line's step; folds lying
## along one being folded, through a folded stack, go with it), and amount
## runs through the steps one after another. Each fold is a bend: the sheet
## curves round the inside of it, and the curve takes its length from the
## faces either side. Folding a stack, the bottom layer bends round the
## outside of the others, so its bend is wider.
## {tf: [Transform3D per face], depth: [int per face], bends: [per hinge],
##  nest: {hinge: layers inside}, step: {hinge: step}, steps: how many,
##  clash: {line: true}, strain: {line: true}, stopped: {line: degrees}}
## clash: folds that would have to be in two places at once (round a loop of
## faces whose angles don't agree). strain: folds the sheet is too thick for
## (the bend needs more than the face has). stopped: folds that bump into
## the sheet before they get all the way, and how far they get.
func fold(amount := 1.0) -> Dictionary:
	var th := thickness()
	var plan := _plan(th)
	var step: Dictionary = plan.step
	var nest: Dictionary = plan.nest
	var stop: Array = plan.stop
	var n: int = stop.size()
	var part := {}
	for hi in step:
		part[hi] = clampf(amount * n - step[hi], 0.0, 1.0) * stop[step[hi]]
	var r := _place(part, nest, th)
	_separate(r, th)
	r.nest = nest
	r.step = step
	r.steps = n
	var stopped := {}
	for hi in step:
		if stop[step[hi]] < 0.999:
			stopped[hinges[hi].line] = float(lines[hinges[hi].line].angle) * stop[step[hi]]
	r.stopped = stopped
	var most := 0
	for k in nest.values():
		most = maxi(most, k)
	var reach := 0.05 + 2.0 * th * (1 + most)
	var clash := {}
	var strain := {}
	for hi in hinges.size():
		var b: Dictionary = r.bends[hi]
		var hg: Dictionary = hinges[hi]
		if not b.tree:
			var want: Transform3D = r.tf[b.p] * turn(b)
			var c: Vector2 = faces[b.c].centre
			for y in [0.0, 1.0]:
				var p := Vector3(c.x, y, c.y)
				if (want * p).distance_to(r.tf[b.c] * p) > reach:
					clash[hg.line] = true
		var full: float = b.r * absf(deg_to_rad(float(lines[hg.line].angle))) * 0.5  # the bend all the way
		if full > 0.0 and (full > _depth_from(b.p, hg) or full > _depth_from(b.c, hg)):
			strain[hg.line] = true
	r.clash = clash
	r.strain = strain
	return r


## Which step each hinge folds in, how many layers are inside its bend, and
## how far each step gets (0..1) before something bumps into the sheet.
func _plan(th: float) -> Dictionary:
	var key := var_to_str(to_dict())
	if key == _plan_key:
		return _plan_done
	var order := []
	for l in lines:
		if l.kind == "fold" and l.angle != 0.0 and not int(l.step) in order:
			order.append(int(l.step))
	order.sort()
	_insets = []
	var m := _bump_margin(th)
	for f in faces:
		var a := absf(_area(f.poly))
		var ins: Array = Geometry2D.offset_polygon(f.poly, -m)
		var got := 0.0
		for q in ins:
			got += absf(_area(q))
		if got > a:
			ins = Geometry2D.offset_polygon(f.poly, m)
		_insets.append(ins)
	var step := {}
	var nest := {}
	var stop := []
	for st in order:
		var now := []
		for hi in hinges.size():
			if not step.has(hi) and int(lines[hinges[hi].line].step) == st and lines[hinges[hi].line].angle != 0.0:
				now.append(hi)
		if now.is_empty():
			continue
		var done := {}
		for hi in step:
			done[hi] = stop[step[hi]]
		var pre := _place(done, nest, th)
		_separate(pre, th)
		# folds lying along these through the stack fold with them
		for hi in hinges.size():
			if not step.has(hi) and not hi in now and lines[hinges[hi].line].angle != 0.0:
				for o in now.duplicate():
					if _along(pre, hi, o, th, false):
						now.append(hi)
						break
		for hi in now:
			step[hi] = stop.size()
		for hi in now:
			var k := 0
			for o in now:
				if o != hi and _along(pre, o, hi, th, true):
					k += 1
			if k > 0:
				nest[hi] = k
		stop.append(_stop_at(now, done, nest, th))
	_plan_key = key
	_plan_done = {"step": step, "nest": nest, "stop": stop}
	return _plan_done


## How far the hinges in now can fold together (0..1) before the sheet runs
## into itself somewhere it didn't already touch.
func _stop_at(now: Array, done: Dictionary, nest: Dictionary, th: float) -> float:
	var part := done.duplicate()
	var hits_at := func(u: float) -> Dictionary:
		for hi in now:
			part[hi] = u
		var r := _place(part, nest, th)
		_separate(r, th)
		return _hits(r, th)
	var was: Dictionary = hits_at.call(0.0)
	var new_hit := func(u: float) -> bool:
		for k in hits_at.call(u):
			if not was.has(k):
				return true
		return false
	const LOOKS := 18
	var lo := 0.0
	var hi := -1.0
	for k in range(1, LOOKS + 1):
		var u := float(k) / LOOKS
		if new_hit.call(u):
			hi = u
			break
		lo = u
	if hi < 0.0:
		return 1.0
	for _k in 8:
		var mid := (lo + hi) * 0.5
		if new_hit.call(mid):
			hi = mid
		else:
			lo = mid
	return lo


## How far one face has to go into another before it counts as bumping.
func _bump_margin(th: float) -> float:
	return maxf(th * 0.5, 0.02)


## Pairs of faces (Vector2i, lower first) going through each other in r: the
## line where their planes cross runs through the inside of both. Faces
## folded flat onto each other are kept apart by _separate, and faces joined
## by a fold meet along it.
func _hits(r: Dictionary, th: float) -> Dictionary:
	var out := {}
	var m := _bump_margin(th)
	var joined := {}
	for hg in hinges:
		joined[Vector2i(mini(hg.f, hg.g), maxi(hg.f, hg.g))] = true
	for i in faces.size():
		if not shown(i) or _insets[i].is_empty():
			continue
		for j in range(i + 1, faces.size()):
			if faces[j].piece != faces[i].piece or _insets[j].is_empty() or joined.has(Vector2i(i, j)):
				continue
			var ti: Transform3D = r.tf[i]
			var tj: Transform3D = r.tf[j]
			var ni := ti.basis.y.normalized()
			var nj := tj.basis.y.normalized()
			var d := ni.cross(nj)
			if d.length() < 0.05:
				continue
			d = d.normalized()
			var hi_ := ni.dot(ti.origin)
			var hj := nj.dot(tj.origin)
			var c := ni.dot(nj)
			var p := ((hi_ - hj * c) * ni + (hj - hi_ * c) * nj) / (1.0 - c * c)
			var si := _span(ti, _insets[i], p, d)
			if si.is_empty():
				continue
			var sj := _span(tj, _insets[j], p, d)
			for x in si:
				for y in sj:
					if minf(x[1], y[1]) - maxf(x[0], y[0]) > m:
						out[Vector2i(i, j)] = true
	return out


## Where the line p + t d runs inside polys (face outlines placed by tf): [[t0, t1]].
func _span(tf: Transform3D, polys: Array, p: Vector3, d: Vector3) -> Array:
	var inv := tf.affine_inverse()
	var a := inv * (p - d * 1000.0)
	var b := inv * (p + d * 1000.0)
	var seg := PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, b.z)])
	var out := []
	for poly in polys:
		for piece in Geometry2D.intersect_polyline_with_polygon(seg, poly):
			if piece.size() < 2:
				continue
			var t0 := (tf * Vector3(piece[0].x, 0, piece[0].y) - p).dot(d)
			var t1 := (tf * Vector3(piece[-1].x, 0, piece[-1].y) - p).dot(d)
			out.append([minf(t0, t1), maxf(t0, t1)])
	return out


## part: how far each hinge is folded (0..1 of its angle; missing: flat).
func _place(part: Dictionary, nest: Dictionary, th: float) -> Dictionary:
	var tf := []
	var depth := []
	var via := []  # the hinge each face turned on
	var bends := []
	tf.resize(faces.size())
	depth.resize(faces.size())
	via.resize(faces.size())
	bends.resize(hinges.size())
	for p in pieces.size():
		var r: int = root if p == main_piece else _biggest(pieces[p])
		tf[r] = Transform3D.IDENTITY
		depth[r] = 0
		var q := [r]
		var k := 0
		while k < q.size():
			var f: int = q[k]
			for hi in _adj[f]:
				var g := _other(hinges[hi], f)
				if tf[g] == null:
					bends[hi] = _bend(hi, g, part.get(hi, 0.0), nest.get(hi, 0), th, true)
					tf[g] = tf[f] * turn(bends[hi])
					depth[g] = depth[f] + 1
					via[g] = hi
					q.append(g)
			k += 1
	for hi in hinges.size():
		if bends[hi] == null:
			bends[hi] = _bend(hi, hinges[hi].g, part.get(hi, 0.0), nest.get(hi, 0), th, false)
	return {"tf": tf, "depth": depth, "via": via, "bends": bends}


## The bend at hinge hi with face c turning off face p: n points from the fold
## into c (flat), ang how far (radians), sigma 1 for valley (curving round the
## front) or -1, r the radius of the middle of the sheet in the bend, s half
## the length the bend takes up.
func _bend(hi: int, c: int, amount: float, layers: int, th: float, tree: bool) -> Dictionary:
	var hg: Dictionary = hinges[hi]
	var d: Vector2 = (hg.b - hg.a).normalized()
	var n := Vector2(-d.y, d.x) if c == hg.f else Vector2(d.y, -d.x)
	var full := deg_to_rad(float(lines[hg.line].angle))
	var ang := full * amount
	var rad := layers * th + th * 0.5
	return {"p": _other(hg, c), "c": c, "a": hg.a, "b": hg.b, "n": n, "ang": absf(ang),
		"sigma": 1.0 if full >= 0.0 else -1.0, "r": rad, "s": rad * absf(ang) * 0.5, "k": layers, "tree": tree}


## Face b.c relative to face b.p: turned round the bend's centre, after the
## length the bend takes up.
func turn(b: Dictionary) -> Transform3D:
	var n3 := Vector3(b.n.x, 0, b.n.y)
	var up: Vector3 = Vector3.UP * b.sigma
	var c3: Vector3 = Vector3(b.a.x, 0, b.a.y) - n3 * b.s + up * b.r
	var rot := Basis(n3.cross(up).normalized(), b.ang)
	return Transform3D(rot, c3 - rot * c3) * Transform3D(Basis(), -n3 * 2.0 * b.s)


## A point on bend b (in face b.p's flat frame): at end e (the fold's a or b),
## turned phi round the bend, rho from its centre.
static func bend_point(b: Dictionary, e: Vector2, phi: float, rho: float) -> Vector3:
	var n3 := Vector3(b.n.x, 0, b.n.y)
	var up: Vector3 = Vector3.UP * b.sigma
	var c3: Vector3 = Vector3(e.x, 0, e.y) - n3 * b.s + up * b.r
	return c3 + Basis(n3.cross(up).normalized(), phi) * (-up * rho)


## Whether the fold of hinge j lies along hinge i's in the world (as it is in
## r): the same line, overlapping, in the same stack. inside: and it's on the
## inside of i's bend, bending the same way.
func _along(r: Dictionary, j: int, i: int, th: float, inside: bool) -> bool:
	var bi: Dictionary = r.bends[i]
	var bj: Dictionary = r.bends[j]
	var ti: Transform3D = r.tf[bi.p]
	var tj: Transform3D = r.tf[bj.p]
	var a: Vector3 = ti * Vector3(bi.a.x, 0, bi.a.y)
	var dir: Vector3 = ti * Vector3(bi.b.x, 0, bi.b.y) - a
	var len := dir.length()
	dir /= len
	var ja: Vector3 = tj * Vector3(bj.a.x, 0, bj.a.y)
	var jb: Vector3 = tj * Vector3(bj.b.x, 0, bj.b.y)
	var dj := jb - ja
	if absf(dj.normalized().dot(dir)) < 0.98:
		return false
	var t0 := (ja - a).dot(dir)
	var t1 := (jb - a).dot(dir)
	if minf(maxf(t0, t1), len) - maxf(minf(t0, t1), 0.0) < 0.3 * minf(len, dj.length()):
		return false
	var nrm: Vector3 = (ti.basis * (Vector3.UP * bi.sigma)).normalized()
	var m := (ja + jb) * 0.5
	var v := m - (a + dir * (m - a).dot(dir))
	var up := v.dot(nrm)
	if (v - nrm * up).length() > th * 3.0 + 0.02 or absf(up) > th * (hinges.size() + 1) * 1.3:
		return false
	if not inside:
		return true
	var nj: Vector3 = (tj.basis * (Vector3.UP * bj.sigma)).normalized()
	return up > th * 0.5 and nj.dot(nrm) > 0.5


## Faces folded flat onto each other are kept a sheet's thickness apart: the
## one further from the base moves back to the side it swung in from.
func _separate(r: Dictionary, th: float) -> void:
	var gap := maxf(th, 0.002)
	for _round in 4:
		var moved := false
		for i in faces.size():
			if not shown(i):
				continue
			for j in range(i + 1, faces.size()):
				if not shown(j):
					continue
				var mover := j if r.depth[j] >= r.depth[i] else i
				var other := i if mover == j else j
				var to: Transform3D = r.tf[other]
				var tm: Transform3D = r.tf[mover]
				var n := (to.basis * Vector3.UP).normalized()
				if absf(n.dot((tm.basis * Vector3.UP).normalized())) < 0.999:
					continue
				var co: Vector2 = faces[other].centre
				var cm: Vector2 = faces[mover].centre
				var pm := tm * Vector3(cm.x, 0, cm.y)
				var dd := (pm - to * Vector3(co.x, 0, co.y)).dot(n)
				if absf(dd) > gap * 0.95:
					continue
				var inv := to.affine_inverse()
				var poly := PackedVector2Array()
				for v in faces[mover].poly:
					var w: Vector3 = inv * (tm * Vector3(v.x, 0, v.y))
					poly.append(Vector2(w.x, w.z))
				var area := 0.0
				for hp in Geometry2D.intersect_polygons(faces[other].poly, poly):
					area += absf(_area(hp))
				if area < maxf(0.0001, 0.01 * minf(faces[i].area, faces[j].area)):
					continue
				var sgn := signf(dd) if absf(dd) > 1e-6 else 1.0
				if r.via[mover] != null:
					# which way it was going as it turned into place: it came from behind that
					var b: Dictionary = r.bends[r.via[mover]]
					var tp: Transform3D = r.tf[b.p]
					var n3 := Vector3(b.n.x, 0, b.n.y)
					var up: Vector3 = Vector3.UP * b.sigma
					var axis := (tp.basis * n3.cross(up)).normalized()
					var centre := tp * bend_point(b, b.a, 0.0, b.r)
					var came := -axis.cross(pm - centre).dot(n)
					if absf(came) > 1e-4:
						sgn = signf(came)
				r.tf[mover] = Transform3D(Basis(), n * (sgn * gap - dd)) * r.tf[mover]
				moved = true
		if not moved:
			return


static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for k in p.size():
		a += p[k].cross(p[(k + 1) % p.size()])
	return a * 0.5


## How far face f reaches from the fold of hinge hg.
func _depth_from(f: int, hg: Dictionary) -> float:
	var d: Vector2 = (hg.b - hg.a).normalized()
	var most := 0.0
	for v in faces[f].poly:
		most = maxf(most, absf(d.cross(v - hg.a)))
	return most
