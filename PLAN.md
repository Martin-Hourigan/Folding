# Folding - plan

A planner for cardboard (and paper) things: cut and fold a sheet, see the
result, flatten it back to the pattern. Origami-capable later, not the aim.

## Choices made for v0.1 (all open to change)

- The flat pattern is what's edited; the 3D view is worked out from it.
- Folds are rigid hinges with an angle each (-180 mountain .. +180 valley).
  Faces are folded out from one base face along a tree; any loop of folds
  that doesn't agree is shown red rather than bent to fit.
- One fold amount for the whole thing (the Flat..Folded slider, Play), going
  through the fold steps one after another.
- Snapping: corners, line ends, crossings, middles, 1 cm grid, then along a
  line, then straight / 45 degrees.
- Units: centimetres. Export is SVG at full size (mm).
- Thickness (v0.2): cardboard any thickness in mm (3 by default), paper
  0.1 mm. Folds are bends round the inside of the fold (inner radius = the
  layers inside it), taking their length half from each side. Folds go in
  order (drawing order by default); folds along each other through a stack
  fold together and nest, bottom layer outermost. Too thick: the bend's half
  length is more than the face reaches from the fold. Faces pressed together
  are pushed a thickness apart toward the side they came from.
- Offcuts with no folds are hidden in 3D.
- Landscape; flat and 3D side by side on the phone.

## Not done

- The bend doesn't change the flat pattern (no allowance worked out for you).
- Folds stop when the sheet bumps into itself, judged on the middle of the
  sheet, so faces can sink up to half a thickness into each other first.
- Mirror is left to right only.

- Faces passing through each other aren't caught.
- Curved bends and curved cuts.
- Folding a fold with several layers at once (origami's "fold the stack").
- Export on Android goes to the app's own folder (not reachable without a share option).
