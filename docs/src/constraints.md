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
