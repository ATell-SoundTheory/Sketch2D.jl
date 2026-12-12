# Sketches and entities

```@setup sk
using Sketch2D, Unitful
```

A [`Sketch`](@ref) holds points, infinite lines, segments, circles and arcs. Every
entity has a stable, typed id ([`Id`](@ref)) that is never reused and survives saving
and loading. Lengths are stored in the sketch unit; all functions accept Unitful
quantities or plain numbers in that unit, and angles as Unitful angles or radians.

```@example sk
s = Sketch(; unit = u"mm")
p = point!(s, 0, 0)
q = point!(s, 3u"cm", 1u"cm")
seg = segment!(s, p, q)
c = circle!(s, (40, 0), 8)
a = arc!(s, (0, 0), 20, 0, 90u"°")         # center, radius, start and end angle
l = line!(s, p, 45u"°")                    # infinite lines are construction geometry
s
```

```@example sk
length(s, seg), radius(s, c), sweep(s, a), coordinates(s, q)
```

Segments and arcs refer to their end points, so connected curves share points.
Construction geometry (dashed in drawings) takes part in constraints but not in
profiles and exports; see [`construction!`](@ref).

## Geometric algebra views

Every entity converts to the objects of CliffordGeometry: [`pga`](@ref) gives PGA2D
points and directed lines, [`cga`](@ref) CGA2D points and circles, and [`cycle`](@ref)
oriented LSG2D cycles.

```@example sk
pga(s, seg), cga(s, c), cycle(s, a)
```

## Queries

[`intersections`](@ref) uses the projective meet for lines and the conformal meet for
everything involving circles; the resulting point pair also tells tangency (one point)
from a miss (none).

```@example sk
intersections(s, a, seg), intersections(s, l, c)
```

[`closest_point`](@ref), [`distance`](@ref), [`hit`](@ref) (picking within a tolerance,
preferring points) and [`boundingbox`](@ref) support interactive front ends.

```@example sk
hit(s, (30.2, 10.1); tolerance = 1), closest_point(s, c, (0, 0))
```
