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

s  = Sketch(; unit = u"mm")
a  = point!(s, 0, 0)
ab = segment!(s, a, (4u"cm", 0))
c  = circle!(s, (20, 0), 15)
intersections(s, ab, c)          # [(5.0 mm, 0.0 mm), (35.0 mm, 0.0 mm)]
cycle(s, c)                      # oriented LSG2D cycle for tangency computations
write_svg("sketch.svg", s)
write_json("sketch.json", s)
```

## Status

Early development. Implemented so far: the document model with stable ids and Unitful
units; points, lines, segments, circles and arcs; conversion to PGA2D, CGA2D and LSG2D
objects; intersections, nearest points and hit testing; JSON and SVG output.
