# Profiles, regions and offsets

```@setup tp
using Sketch2D, Unitful
```

[`profiles`](@ref) chains segments and arcs end to end; [`regions`](@ref) groups closed
profiles into outer boundaries with holes (and islands inside holes). Areas, centroids
and perimeters are exact for arcs (Green's theorem), and `in` tests points with winding
numbers.

```@example tp
s = Sketch()
p = [point!(s, x, y) for (x, y) in ((0, 0), (60, 0), (60, 20), (25, 20), (25, 45), (0, 45))]
e = [segment!(s, p[i], p[mod1(i + 1, 6)]) for i in 1:6]
fillet!(s, e[3], e[4]; radius = 8)
circle!(s, (10, 10), 3)
r = only(regions(s))
area(r), centroid(r), perimeter(r), (12, 30) in r
```

## Offsets

[`offset`](@ref) moves every curve of a profile by the Laguerre offset versor of
`CliffordGeometry.LSG2D`: lines shift sideways and circles change their radius, exactly.
Convex corners are joined by round arcs or mitered, concave corners are cut at the
intersection. Positive distances grow closed profiles.

```@example tp
L = only(filter(p -> length(p.shapes) > 1, profiles(s)))
round_out = offset(L, 3)
area(L), area(round_out), area(offset(L, 3; join = :miter)), area(offset(L, -2))
```

For round joins the offset area follows Steiner's formula ``A + P d + \pi d^2``:

```@example tp
ustrip(area(L)) + ustrip(perimeter(L)) * 3 + 9π
```

As a feature, an offset follows the sketch, for example as a tool path:

```@example tp
offset(s, [e; entities(s; kind = :arc)], 3)
offset(s, [e; entities(s; kind = :arc)], -2; join = :miter)
HTML(svg(s; width = 450, points = false))
```
