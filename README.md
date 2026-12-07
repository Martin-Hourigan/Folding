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
| picked line | drag its ends; Fold/Cut; the slider and M180..V180 set how far it folds; Flip; Delete |
| Both / Flat / 3D | the two views side by side, or one at a time |
| Fit | everything back in view |
| two fingers / wheel | zoom; two fingers also move (in 3D, one finger turns it round) |
| Play | folds it up from flat |
| Menu | save and open designs, export the pattern, a new sheet (size, cardboard or paper), the examples |

On the sheet: cuts are solid red, valley folds blue dashes, mountain folds
orange dash-dots, each with its angle. A grey fold folds nothing (it stops
partway into a face, nothing is cut to free it). A fold glowing red doesn't
meet up: the faces round it are folded by other folds to somewhere else.
What's cut off from the main piece is darker; in 3D, offcuts with no folds
aren't shown.

## Files

- `scripts/pattern.gd` - the sheet and lines, split into faces (a planar
  arrangement walked face by face), the folds that join them, and where each
  face goes folded (turned about its fold, out from the base face)
- `scripts/flat_view.gd` - the flat pattern: drawing, snapping, picking
- `scripts/fold_view.gd` - the folded 3D view
- `scripts/main.gd` - the bar, the line panel, the menu, saving, exporting, updates
- `scripts/update.gd` - checking GitHub for a newer release
- `tests/checks.gd` - faces, holes, slits, folds lifting the right way, clashes, saving
- `tools/make_icon.py` - the icon

Dev args (after `--`): `--view flat|3d|both --example Tray|"Tent card"|Box --pick N --mode cut --fold 0.5 --yaw 2.5 --menu`
