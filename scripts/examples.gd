extends RefCounted
## Designs to start from, as saved designs.

const NAMES := ["Tray", "Tent card", "Box", "Halved x3"]


static func make(e: String) -> Dictionary:
	var d := {"w": 30.0, "h": 20.0, "stuff": "card", "card_mm": 3.0, "lines": []}
	var ls: Array = []
	match e:
		"Tray":  # a base with four walls; the corner tabs fold round inside to glue
			for l in [[5, 5, 25, 5, 90], [5, 15, 25, 15, 90], [5, 5, 5, 15, 90], [25, 5, 25, 15, 90],
					[0, 5, 5, 5, 90], [25, 5, 30, 5, 90], [0, 15, 5, 15, 90], [25, 15, 30, 15, 90]]:
				ls.append(_l(l, "fold"))
			for l in [[5, 0, 5, 5], [25, 0, 25, 5], [5, 15, 5, 20], [25, 15, 25, 20]]:
				ls.append(_l(l, "cut"))
			d.base = [15, 10]
		"Tent card":  # three strips folded into a triangle
			d.w = 21.0
			d.h = 15.0
			d.stuff = "paper"
			ls.append(_l([0, 5, 21, 5, 120], "fold"))
			ls.append(_l([0, 10, 21, 10, 120], "fold"))
			d.base = [10, 7.5]
		"Box":  # a cube: a cross of six squares, cut out of the sheet
			d.w = 32.0
			d.h = 26.0
			var s := 6.0
			var cx := 13.0
			var y0 := 1.0
			for k in range(1, 4):
				ls.append(_l([cx, y0 + k * s, cx + s, y0 + k * s, 90], "fold"))
			ls.append(_l([cx, y0 + s, cx, y0 + 2 * s, 90], "fold"))
			ls.append(_l([cx + s, y0 + s, cx + s, y0 + 2 * s, 90], "fold"))
			var out := [[cx, y0], [cx + s, y0], [cx + s, y0 + s], [cx + 2 * s, y0 + s], [cx + 2 * s, y0 + 2 * s],
				[cx + s, y0 + 2 * s], [cx + s, y0 + 4 * s], [cx, y0 + 4 * s], [cx, y0 + 2 * s], [cx - s, y0 + 2 * s],
				[cx - s, y0 + s], [cx, y0 + s]]
			for k in out.size():
				var a: Array = out[k]
				var b: Array = out[(k + 1) % out.size()]
				ls.append(_l([a[0], a[1], b[0], b[1]], "cut"))
			d.base = [cx + s * 0.5, y0 + s * 1.5]
		"Halved x3":  # a square of paper folded in half three times
			# a layer turned over by an earlier fold folds the other way on the flat
			d.w = 20.0
			d.h = 20.0
			d.stuff = "paper"
			ls.append(_l([10, 0, 10, 20, 180], "fold"))
			ls.append(_l([0, 10, 10, 10, 180], "fold"))
			ls.append(_l([10, 10, 20, 10, -180], "fold"))
			ls.append(_l([5, 0, 5, 10, 180], "fold"))
			ls.append(_l([5, 10, 5, 20, -180], "fold"))
			ls.append(_l([15, 0, 15, 10, -180], "fold"))
			ls.append(_l([15, 10, 15, 20, 180], "fold"))
			d.base = [2, 2]
	d.lines = ls
	return d


static func _l(v: Array, kind: String) -> Dictionary:
	return {"a": [v[0], v[1]], "b": [v[2], v[3]], "kind": kind, "angle": float(v[4]) if v.size() > 4 else 0.0}
