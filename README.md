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

Status: early development.
