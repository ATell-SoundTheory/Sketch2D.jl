# Sketch2D.jl

Parametric 2D sketching built on geometric algebra. Sketch2D combines three packages:

- [CliffordAlgebras.jl](https://github.com/ATell-SoundTheory/CliffordAlgebras.jl) for the
  algebra and automatic differentiation support,
- [CliffordGeometry.jl](https://github.com/ATell-SoundTheory/CliffordGeometry.jl) for the
  geometric models: projective (PGA2D) for incidence, reflections and motors, conformal
  (CGA2D) for circles and intersections, and Lie sphere geometry (LSG2D) for oriented
  tangency, Apollonius problems and offsets,
- [Constructions.jl](https://github.com/ATell-SoundTheory/Constructions.jl) for the
  dependency graph of live, derived features.

The core is headless: a sketch is a serializable document with stable ids, and every
measurement carries [Unitful](https://github.com/PainterQubits/Unitful.jl) units.

## A first sketch

```@example index
using Sketch2D, Unitful

s = Sketch(; unit = u"mm")
a, b, c, d = point!(s, 0, 0), point!(s, 38, 3), point!(s, 41, 22), point!(s, 2, 19)
ab, bc, cd, da = segment!(s, a, b), segment!(s, b, c), segment!(s, c, d), segment!(s, d, a)
hole = circle!(s, (10, 8), 4)

constrain!(s, Fix(a), Horizontal(ab), Vertical(bc), Horizontal(cd), Vertical(da),
              Distance(ab, 4u"cm"), Distance(bc, 20), Tangent(ab, hole), Tangent(da, hole))
solve!(s)
```

One degree of freedom is left: the radius of the hole, which may grow while it stays
tangent to two sides.

```@example index
r = constrain!(s, Radius(hole, 5))
solve!(s)
fillet!(s, bc, cd; radius = 6)
solve!(s)
HTML(svg(s; width = 500))
```

Dimensions stay editable:

```@example index
value!(s, r, 7u"mm")
solve!(s)
HTML(svg(s; width = 500))
```

## Where geometric algebra helps

| Task | Geometric algebra |
|:-----|:------------------|
| Intersections of lines, circles and arcs | PGA2D and CGA2D `meet`; a CGA point pair also detects tangency and misses |
| Tangency of any two curves | the vanishing Lie inner product of oriented cycles (LSG2D) |
| Fillet centers | intersection of the Laguerre offsets of both curves |
| Offsets of line/arc profiles | the Laguerre offset versor, exact for every curve |
| Common tangents, tangent circles | the Apollonius problem in Lie sphere geometry (a cycle through infinity is a line) |
| Symmetry, mirror, patterns | PGA2D reflections and powers of motors |
| Angle constraints | the rotor between two directions |

## Installation

```julia
using Pkg
Pkg.add("Sketch2D")
```
