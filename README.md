# Folding

Plan cardboard and paper things. Draw cut lines and fold lines on a flat sheet,
give each fold how far it folds, and see it folded up in 3D beside it. The flat
view is the pattern: where to cut and where to fold.

Run: `play.bat`. Phone: install the APK from the GitHub releases; after that
Menu > Check for updates fetches new versions.
Tests: `godot --headless --path . --script res://tests/checks.gd`.
Release: `python tools/release.py 0.2 "what changed"`.

## Use

| | |
|---|---|
| Fold / Cut | drag on the sheet to draw a fold or a cut. Ends snap to corners, line ends, crossings, middles and the centimetre grid |
| Select | tap a line to pick it; drag an empty spot to move the sheet |
| Base | tap the face that stays flat on the table (the pin) |
| Mirror | lines drawn get a twin mirrored across the middle of the sheet (the purple line); changing or deleting one changes both |
| picked line | drag its ends; Fold/Cut; the slider and M180..V180 set how far it folds; Flip; Delete; Sooner / Later: when it's folded |
| Both / Flat / 3D | the two views side by side, or one at a time |
| Fit | everything back in view |
| two fingers / wheel | zoom; two fingers also move (in 3D, one finger turns it round) |
| Play | folds it up from flat, one fold after another |
| Menu | save and open designs, export the pattern, a new sheet (size), cardboard (how thick, mm) or paper (0.1 mm), the examples |

## Thickness and fold order

The sheet has a thickness. Each fold is a bend: the sheet curves round the
inside of it, and the bend takes its length from the faces either side, so a
flap folded over flat lies one thickness on top. Folds are made in order (the
number before each fold's angle; new folds go last). Folding a folded stack,
the folds lying along each other through the stack fold together, and the
bottom layer bends round the outside of the others: its bend is wider and
takes more length. When a bend needs more than the face has, the fold is red
(too thick): that's what stops paper being halved over and over. Faces that
end up pressed flat against each other are kept a thickness apart, on the side
they swung in from. A fold that would push the sheet through itself stops
where it bumps (all the folds in that step stop together), and the picked
line says how far it gets: set a triangle's last fold to 180 and it stops
where it closes.

On the sheet: cuts are solid red, valley folds blue dashes, mountain folds
orange dash-dots, each with its angle. A grey fold folds nothing (it stops
partway into a face, nothing is cut to free it). A fold glowing red doesn't
meet up: the faces round it are folded by other folds to somewhere else.
A fold glowing red is also one the sheet is too thick for.
What's cut off from the main piece is darker; in 3D, offcuts with no folds
aren't shown.

## Files

- `scripts/pattern.gd` - the sheet and lines, split into faces (a planar
  arrangement walked face by face), the folds that join them, and where each
  face goes folded (turned about its fold, out from the base face)
- `scripts/flat_view.gd` - the flat pattern: drawing, snapping, picking
- `scripts/fold_view.gd` - the folded 3D view
- `scripts/examples.gd` - the examples
- `scripts/main.gd` - the bar, the line panel, the menu, saving, exporting, updates
- `scripts/update.gd` - checking GitHub for a newer release
- `tests/checks.gd` - faces, holes, slits, folds lifting the right way, clashes, saving
- `tools/make_icon.py` - the icon

Dev args (after `--`): `--view flat|3d|both --example Tray|"Tent card"|Box|"Halved x3" --pick N --mode cut --fold 0.5 --yaw 2.5 --pitch 0.3 --zoom 1.5 --mm 3 --menu`
