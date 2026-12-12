# Sketch2D.jl

Parametric 2D sketching built on geometric algebra, using
[CliffordAlgebras.jl](https://github.com/ATell-SoundTheory/CliffordAlgebras.jl),
[CliffordGeometry.jl](https://github.com/ATell-SoundTheory/CliffordGeometry.jl) and
[Constructions.jl](https://github.com/ATell-SoundTheory/Constructions.jl).

Planned features:

- Points, lines, segments, circles and arcs with Unitful.jl dimensions
- Geometric constraints (coincidence, incidence, oriented tangency, parallel, perpendicular,
  distances, angles, symmetry) solved with a Levenberg–Marquardt solver and degree-of-freedom analysis
- Trim, extend, fillet, chamfer, mirror and patterns
- Exact offsets of line/arc profiles via Laguerre transformations (Lie sphere geometry)
- Profiles, regions, areas and centroids
- JSON, SVG and DXF export

## Example

```julia
using Sketch2D, Unitful

s = Sketch(; unit = u"mm")
a, b, c, d = point!(s, 0, 0), point!(s, 38, 3), point!(s, 41, 22), point!(s, 2, 19)
ab, bc, cd, da = segment!(s, a, b), segment!(s, b, c), segment!(s, c, d), segment!(s, d, a)
hole = circle!(s, (10, 8), 4)

constrain!(s, Fix(a), Horizontal(ab), Vertical(bc), Horizontal(cd), Vertical(da),
              Distance(ab, 4u"cm"), Distance(bc, 20), Tangent(ab, hole), Tangent(da, hole))
r = solve!(s)                     # SolveResult(:ok, dof = 1): the hole radius is free
k = constrain!(s, Radius(hole, 5))
solve!(s)                         # SolveResult(:ok, dof = 0)
value!(s, k, 3u"mm"); solve!(s)   # edit a dimension and re-solve

drag!(s, c, (60, 30))             # fully constrained: nothing moves
intersections(s, ab, hole)        # one tangent contact point
write_svg("sketch.svg", s)
write_json("sketch.json", s)
```

## Constraints

`Coincident`, `PointOn`, `Midpoint`, `Horizontal`, `Vertical`, `Parallel`, `Perpendicular`,
`Collinear`, `Angle` (between lines or at a vertex), `Tangent` (any line/circle/arc pair,
as the vanishing Lie inner product of oriented cycles), `Concentric`, `Equal`,
`Symmetry` (a PGA reflection), `Distance`, `HorizontalDistance`, `VerticalDistance`,
`Radius`, `Diameter` and `Fix`.

The solver uses minimum-norm Gauss–Newton steps (falling back to Levenberg–Marquardt)
with per-constraint ForwardDiff Jacobians, so the geometry changes as little as possible.
It reports the remaining degrees of freedom and redundant or conflicting constraints, and
leaves the sketch unchanged on conflicts. `drag!` moves a point while the rest of the
sketch follows.

## Status

Early development. Implemented: document model with stable ids and Unitful units;
points, lines, segments, circles and arcs; conversion to PGA2D, CGA2D and LSG2D objects;
intersections, nearest points and hit testing; constraints, solver, dragging and
degree-of-freedom analysis; JSON and SVG output.
