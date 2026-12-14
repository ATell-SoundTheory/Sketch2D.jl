# Constraints and solving

```@setup cs
using Sketch2D, Unitful
```

Constraints are added with [`constrain!`](@ref) and enforced by [`solve!`](@ref).

| Constraint | Meaning |
|:-----------|:--------|
| [`Coincident`](@ref)`(p, q)` | two points coincide |
| [`PointOn`](@ref)`(p, curve)` | a point lies on a line, circle or arc (carrier) |
| [`Midpoint`](@ref)`(p, segment)` | a point is the midpoint |
| [`Horizontal`](@ref), [`Vertical`](@ref) | a line, or two points |
| [`Parallel`](@ref), [`Perpendicular`](@ref), [`Collinear`](@ref) | two lines or segments |
| [`Angle`](@ref)`(a, b, θ)`, `Angle(p, v, q, θ)` | signed angle between lines, or at a vertex |
| [`Tangent`](@ref)`(a, b)` | any line/circle/arc pair, oriented |
| [`Concentric`](@ref), [`Equal`](@ref) | circles/arcs; equal lengths or radii |
| [`Symmetry`](@ref)`(p, q, axis)` | mirror images in a line (PGA reflection) |
| [`Distance`](@ref), [`HorizontalDistance`](@ref), [`VerticalDistance`](@ref) | point–point, point–line, segment length |
| [`Radius`](@ref), [`Diameter`](@ref) | of a circle or arc |
| [`Fix`](@ref)`(entity)` | keep an entity where it is |

Residuals are written with geometric algebra and differentiated per constraint with
ForwardDiff. The solver takes minimum-norm Gauss–Newton steps (with a
Levenberg–Marquardt fallback), so geometry moves as little as possible.

```@example cs
s = Sketch()
a, b, c = point!(s, 0, 0), point!(s, 30, 2), point!(s, 28, 18)
ab, bc, ca = segment!(s, a, b), segment!(s, b, c), segment!(s, c, a)
constrain!(s, Fix(a), Horizontal(ab), Distance(ab, 30), Angle(b, a, c, 40u"°"))
solve!(s)
```

The result reports the remaining degrees of freedom. [`constrained_status`](@ref) tells
which entities are fully determined, e.g. for coloring them in an editor.

## Tangency

[`Tangent`](@ref) is a single condition for every pair of curves: the Lie inner product
of their oriented cycles vanishes. Which side of a line a circle touches, or whether two
circles touch internally or externally, is a matter of orientation; by default the
orientation closest to the current drawing is chosen.

```@example cs
t = Sketch()
base = segment!(t, (-20, 0), (20, 0))
big = circle!(t, (0, 12), 10)
small = circle!(t, (14, 4), 3)
constrain!(t, Fix(base), Tangent(base, big), Tangent(base, small), Tangent(big, small), Radius(big, 10), Radius(small, 3))
solve!(t)
HTML(svg(t; width = 400))
```

## Dimensions, conflicts and dragging

Dimensions can be changed with [`value!`](@ref). If constraints contradict each other,
[`solve!`](@ref) reports the conflicting ones and leaves the sketch unchanged.

```@example cs
k = constrain!(s, Distance(b, c, 100))
r = solve!(s)
```

```@example cs
delete!(s, k)
drag!(s, c, (10, 40))       # c follows the pointer as far as the constraints allow
coordinates(s, c)
```

## Parameters and expressions

Named parameters make a sketch reusable: dimensions can be given as expressions that refer
to parameters and to other dimensions by name, and follow when those change. Every
dimension is called `d<id>` unless it is renamed with [`rename!`](@ref).

```@example cs
p = Sketch()
o, q, r = point!(p, 0, 0), point!(p, 50, 3), point!(p, 52, 20)
base, side = segment!(p, o, q), segment!(p, q, r)
parameter!(p, "width", "80")              # a length in the sketch unit
parameter!(p, "wall", "width / 10")
constrain!(p, Fix(o), Horizontal(base), Perpendicular(base, side))
len = constrain!(p, Distance(base, "width - 2 * wall"))
constrain!(p, Distance(side, "$(dimname(p, len)) / 2 + 1 inch"))
solve!(p)
parameter!(p, "width", "100 mm")
solve!(p)
value(p, len)
```

Expressions use `+ - * / ^`, parentheses, `pi`, `sqrt`, `abs`, `min`, `max` and the
trigonometric functions, with units after numbers (`3 mm`, `1 inch`, `30°`, `0.5 rad`).
Lengths and angles are checked: `width + 30°` is an error. A plain number takes the unit
it is combined with, so `"30"` is 30 mm for a distance and 30° for an angle. Expressions
are parsed by Sketch2D itself, so documents never run code.

A reference dimension measures the geometry instead of constraining it; its value is
updated by every solve and can be used in parameters, but not in driving dimensions:

```@example cs
diag = constrain!(p, Distance(o, r, 0); reference = true)
solve!(p)
value(p, diag)
```

Values of derived features take expressions too, e.g. a pattern whose count and pitch are
parameters; [`value!`](@ref) changes them later. Fillets and chamfers made with
[`fillet!`](@ref) and [`chamfer!`](@ref) turn their expressions into dimensions.

```@example cs
parameter!(p, "holes", "4"; kind = :number)
hole = circle!(p, (8, 8), 2)
row = linear_pattern(p, [hole], ("(width - 16) / (holes - 1)", 0), "holes")
parameter!(p, "holes", "5")
value(p, row, :n), value(p, row, :dx)
```

An application that hosts sketches, such as a 3D modeller, can give them its own values
with [`globals!`](@ref): expressions use them by name like parameters, as plain numbers
(the sketch's parameters and dimensions take precedence).

```@example cs
q = Sketch()
a, b = point!(q, 0, 0), point!(q, 10, 0)
globals!(q, Dict("plate" => 60.0))
constrain!(q, Fix(a))
side = constrain!(q, Distance(a, b, "plate / 2"))
solve!(q)
globals!(q, Dict("plate" => 80.0))
solve!(q)
value(q, side)
```

Named sets of parameter values, such as the sizes of a part family, are saved with
[`configuration!`](@ref) and applied with [`apply!`](@ref):

```@example cs
configuration!(p, "five holes")
parameter!(p, "holes", "3")
configuration!(p, "three holes")
apply!(p, "five holes")
value(p, row, :n)
```
