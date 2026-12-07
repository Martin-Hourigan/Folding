# Folding - plan

A planner for cardboard (and paper) things: cut and fold a sheet, see the
result, flatten it back to the pattern. Origami-capable later, not the aim.

## Choices made for v0.1 (all open to change)

- The flat pattern is what's edited; the 3D view is worked out from it.
- Folds are rigid hinges with an angle each (-180 mountain .. +180 valley).
  Faces are folded out from one base face along a tree; any loop of folds
  that doesn't agree is shown red rather than bent to fit.
- One fold amount for the whole thing (the Flat..Folded slider, Play).
- Snapping: corners, line ends, crossings, middles, 1 cm grid, then along a
  line, then straight / 45 degrees.
- Units: centimetres. Export is SVG at full size (mm).
- Cardboard has no thickness, only a small gap so faces folded onto each
  other don't flicker.
- Offcuts with no folds are hidden in 3D.
- Landscape; flat and 3D side by side on the phone.

## Not done

- Faces passing through each other aren't caught.
- Curved bends and curved cuts.
- Folding a fold with several layers at once (origami's "fold the stack").
- Export on Android goes to the app's own folder (not reachable without a share option).
