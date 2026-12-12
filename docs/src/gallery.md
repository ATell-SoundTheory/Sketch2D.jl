# Gallery

```@setup gal
using Sketch2D, Unitful
show_svg(s; kw...) = HTML(svg(s; width = 520, kw...))
```

## Mounting bracket

A fully dimensioned L-bracket with two fillets, a chamfer, a live hole pattern and a tool
path at 3 mm (a live offset feature with round joins).

```@example gal
s = Sketch()
p = [point!(s, x, y) for (x, y) in ((0, 0), (80, 0), (80, 25), (30, 25), (30, 60), (0, 60))]
e = [segment!(s, p[i], p[mod1(i + 1, 6)]) for i in 1:6]
constrain!(s, Fix(p[1]), Horizontal(e[1]), Vertical(e[2]), Horizontal(e[3]), Vertical(e[4]),
              Horizontal(e[5]), Vertical(e[6]), Distance(e[1], 80), Distance(e[2], 25),
              Distance(e[5], 30), Distance(e[6], 60))
inner, _ = fillet!(s, e[3], e[4]; radius = 10)
outer, _ = fillet!(s, e[1], e[2]; radius = 5)
chamfer!(s, e[5], e[6]; distance = 6)
hole = circle!(s, (12, 12), 3)
constrain!(s, Radius(hole, 3), HorizontalDistance(p[1], center(s, hole), 12),
              VerticalDistance(p[1], center(s, hole), 12))
linear_pattern(s, [hole], (18, 0), 4)
offset(s, [e; inner; outer; entities(s; kind = :segment)[end]], 3)
r = solve!(s)
```

```@example gal
show_svg(s; points = false)
```

```@example gal
reg = first(regions(s; features = false))
area(reg), centroid(reg)
```

## Belt drive

Two pulleys and the outer common tangents from the Lie sphere Apollonius problem. Trimming
the pulleys at the tangent points turns them into the arcs of the belt; an offset gives
the belt's thickness.

```@example gal
s = Sketch()
c1, c2 = circle!(s, (0, 0), 20), circle!(s, (70, 10), 12)
constrain!(s, Fix(c1), Fix(c2))
t1 = tangent_line!(s, c1, c2; near = (35, 30))
t2 = tangent_line!(s, c1, c2; near = (35, -25))
solve!(s)
belt = [t1; t2; trim!(s, c1, (20, 0)); trim!(s, c2, (58, 10))]
offset(s, belt, 2)
show_svg(s; points = false)
```

## Flange with a bolt circle

A circular pattern follows its center and the source hole; changing one dimension moves
every bolt.

```@example gal
s = Sketch()
o = point!(s, 0, 0)
rim = circle!(s, o, 40)
bore = circle!(s, o, 12)
bolt = circle!(s, (28, 0), 4)
constrain!(s, Fix(o), Radius(rim, 40), Radius(bore, 12), Radius(bolt, 4),
              VerticalDistance(o, center(s, bolt), 0))
pcd = constrain!(s, HorizontalDistance(o, center(s, bolt), 28))
circular_pattern(s, [bolt], o, 6)
solve!(s)
before = svg(s; width = 300, points = false)
value!(s, pcd, 22)
solve!(s)
HTML(before * svg(s; width = 300, points = false))
```

## The eight Apollonius circles

All circles tangent to three given circles, as oriented cycles in Lie sphere geometry.

```@example gal
s = Sketch()
cs = (circle!(s, (-20, 0), 6), circle!(s, (18, -4), 4), circle!(s, (2, 22), 5))
for (m, r) in tangent_circles(s, cs...)
    circle!(s, m, r; construction = true)
end
show_svg(s; points = false)
```

## Dragging a four-bar linkage

Fixed pivots, a crank, a rocker and a triangular coupler of fixed lengths; dragging the
crank moves the rest of the linkage with minimal change.

```@example gal
s = Sketch()
A, D = point!(s, 0, 0), point!(s, 40, 0)
B, C = point!(s, 8, 12), point!(s, 45, 25)
crank, coupler, rocker = segment!(s, A, B), segment!(s, B, C), segment!(s, C, D)
segment!(s, A, D; construction = true)
P = point!(s, 30, 35)
BP, CP = segment!(s, B, P), segment!(s, C, P)       # the coupler is a rigid triangle
constrain!(s, Fix(A), Fix(D), Distance(crank, 15), Distance(coupler, 40), Distance(rocker, 30),
              Distance(BP, 30), Distance(CP, 20))
solve!(s)
frames = String[]
for θ in (60, 100, 140)
    drag!(s, B, (15cosd(θ), 15sind(θ)))
    push!(frames, svg(s; width = 220))
end
HTML(join(frames))
```
