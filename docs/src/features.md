# Derived features

```@setup ft
using Sketch2D, Unitful
```

Derived features are live and non-destructive: [`fillet`](@ref), [`chamfer`](@ref),
[`mirror`](@ref), [`linear_pattern`](@ref), [`circular_pattern`](@ref) and
[`offset`](@ref) store how to compute geometry rather than the geometry itself. They are
evaluated in a [Constructions.jl](https://github.com/ATell-SoundTheory/Constructions.jl)
dependency graph, recompute in dependency order whenever the sketch changes, can be
chained, and turn into `nothing` when they cannot be computed. Their
[`geometry`](@ref) is a list of [`Shape`](@ref)s (plain numbers in the sketch unit).

```@example ft
s = Sketch()
a, b, c = point!(s, 0, 0), point!(s, 40, 0), point!(s, 40, 25)
ab, bc = segment!(s, a, b), segment!(s, b, c)
f = fillet(s, ab, bc; radius = 6)
hole = circle!(s, (10, 8), 2)
pat = linear_pattern(s, [hole], (8, 0), 4)
axis = line!(s, (0, 0), π / 2)
m = mirror(s, [f, pat], axis)        # a feature of features
geometry(s, f)
```

```@example ft
HTML(svg(s; width = 500))
```

Moving the sketch geometry updates all features:

```@example ft
move!(s, c, 40, 10)
move!(s, b, 30, 0)
HTML(svg(s; width = 500))
```
