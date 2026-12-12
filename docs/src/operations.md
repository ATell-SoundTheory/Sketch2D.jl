# Editing operations

```@setup op
using Sketch2D, Unitful
```

Editing operations change the sketch and add constraints, so the result stays
parametric.

## Trim, extend and split

[`trim!`](@ref) removes the part of a curve between its neighbouring intersections,
[`extend!`](@ref) lengthens a segment or arc to the next curve, and [`split!`](@ref)
divides it. New end points are constrained to lie on the cutting curves; a trimmed
circle becomes an arc.

```@example op
s = Sketch()
h = segment!(s, (0, 0), (40, 0))
v1, v2 = segment!(s, (10, -8), (10, 8)), segment!(s, (30, -8), (30, 8))
c = circle!(s, (20, 0), 6)
trim!(s, h, (20, 0))          # cut out the middle of h
trim!(s, c, (20, 6))          # keep the lower half of the circle
s2 = segment!(s, (0, 5), (5, 5))
extend!(s, s2, (5, 5))        # up to v1
HTML(svg(s; width = 400))
```

## Fillets and chamfers

[`fillet!`](@ref) rounds the corner between two segments or arcs. The fillet center lies
on the Laguerre offsets of both oriented curves (LSG2D): moving each curve sideways by
the radius and intersecting gives the center directly, for lines and arcs alike. The arc
is constrained tangent to both curves and gets an editable `Radius`; the original corner
stays as a construction point so that dimensions to it remain valid.
[`chamfer!`](@ref) works the same way with two distances.

```@example op
s = Sketch()
p = [point!(s, x, y) for (x, y) in ((0, 0), (50, 0), (50, 30), (0, 30))]
e = [segment!(s, p[i], p[mod1(i + 1, 4)]) for i in 1:4]
constrain!(s, Fix(p[1]), Horizontal(e[1]), Vertical(e[2]), Horizontal(e[3]), Vertical(e[4]),
              Distance(e[1], 50), Distance(e[2], 30))
arc, r = fillet!(s, e[1], e[2]; radius = 8)
chamfer!(s, e[3], e[4]; distance = 6)
solve!(s)
```

```@example op
value!(s, r, 12)
solve!(s)
HTML(svg(s; width = 400))
```

## Mirror and patterns

[`mirror!`](@ref) reflects entities in a line (a PGA2D reflection) and adds `Symmetry`
constraints, so the copy follows the original. [`linear_pattern!`](@ref) and
[`circular_pattern!`](@ref) place copies with powers of PGA2D motors.

```@example op
s = Sketch()
axis = line!(s, (0, 0), π / 2)
q = segment!(s, (0, 20), (15, 5))
a = arc!(s, (15, 0), 5, π / 2, 0; ccw = false)
mirror!(s, [q, a], axis)
hole = circle!(s, (0, 0), 2)
circular_pattern!(s, [hole], (0, 12), 6)
HTML(svg(s; width = 400))
```

## Tangent constructions

[`tangent_lines`](@ref) and [`tangent_circles`](@ref) solve the Apollonius problem in Lie
sphere geometry, for any combination of points, lines and circles; common tangent lines
are the solutions through the point at infinity. [`tangent_line!`](@ref) and
[`tangent_circle!`](@ref) add the chosen solution with tangency constraints.

```@example op
s = Sketch()
c1, c2, c3 = circle!(s, (-12, 0), 4), circle!(s, (12, 0), 3), circle!(s, (0, 15), 2)
for (m, r) in tangent_circles(s, c1, c2, c3)
    circle!(s, m, r; construction = true)
end
tangent_line!(s, c1, c2; near = (0, -5))
HTML(svg(s; width = 400, points = false))
```
