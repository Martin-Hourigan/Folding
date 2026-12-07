extends RefCounted
## The sheet and the lines drawn on it, and what they make: the faces the lines
## split the sheet into, the folds joining them, and where each face goes when
## the folds are folded. Flat coordinates are centimetres from the sheet's top
## left corner; folded, the sheet lies on the XZ plane (flat y is z) with its
## front facing up (+Y). A valley fold lifts the far side up toward the front.

const TOL := 0.002  # cm: points this close together are the same point
const RANK := {"bridge": 0, "fold": 1, "cut": 2, "edge": 3}  # which wins where lines lie on each other

var w := 30.0
var h := 20.0
var stuff := "card"  # card or paper
var lines: Array = []  # {a: Vector2, b: Vector2, kind: "cut"/"fold", angle: degrees (+ valley, - mountain)}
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


# ── Saving ─────────────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var ls := []
	for l in lines:
		ls.append({"a": [l.a.x, l.a.y], "b": [l.b.x, l.b.y], "kind": l.kind, "angle": l.angle})
	return {"w": w, "h": h, "stuff": stuff, "base": [base.x, base.y], "lines": ls}


func from_dict(d: Dictionary) -> void:
	w = float(d.get("w", 30.0))
	h = float(d.get("h", 20.0))
	stuff = str(d.get("stuff", "card"))
	var b: Array = d.get("base", [-1, -1])
	base = Vector2(b[0], b[1])
	lines = []
	for l in d.get("lines", []):
		lines.append({"a": Vector2(l.a[0], l.a[1]), "b": Vector2(l.b[0], l.b[1]), "kind": str(l.kind), "angle": float(l.angle)})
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

## Where every face goes with the folds folded this far (0 flat, 1 all the
## way): {tf: [Transform3D per face], depth: [int per face], clash: {line: true}}
## Folds that would have to be in two places at once (round a loop of faces
## whose angles don't agree) are in clash.
func fold(t := 1.0) -> Dictionary:
	var tf := []
	var depth := []
	tf.resize(faces.size())
	depth.resize(faces.size())
	var tree := {}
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
					tf[g] = tf[f] * hinge(hinges[hi], g, t)
					depth[g] = depth[f] + 1
					tree[hi] = true
					q.append(g)
			k += 1
	var clash := {}
	for hi in hinges.size():
		if tree.has(hi):
			continue
		var hg: Dictionary = hinges[hi]
		var want: Transform3D = tf[hg.f] * hinge(hg, hg.g, t)
		var c: Vector2 = faces[hg.g].centre
		for y in [0.0, 1.0]:
			var p := Vector3(c.x, y, c.y)
			if (want * p).distance_to(tf[hg.g] * p) > 0.05:
				clash[hg.line] = true
	return {"tf": tf, "depth": depth, "clash": clash}


## Turning face g about hinge hg, as far as its fold says (times t).
func hinge(hg: Dictionary, g: int, t: float) -> Transform3D:
	var a: Vector2 = hg.a
	var d: Vector2 = hg.b - hg.a
	var ang := deg_to_rad(float(lines[hg.line].angle)) * t
	if g == hg.f:  # on the left of a->b, turning the other way lifts it
		ang = -ang
	var bs := Basis(Vector3(d.x, 0, d.y).normalized(), ang)
	var a3 := Vector3(a.x, 0, a.y)
	return Transform3D(bs, a3 - bs * a3)
