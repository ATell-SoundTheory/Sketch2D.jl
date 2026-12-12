# Import and export

```@setup io
using Sketch2D, Unitful
```

- **JSON**: [`write_json`](@ref), [`read_json`](@ref), [`todict`](@ref) and
  [`fromdict`](@ref) store entities, constraints and features with their ids and the
  sketch unit, ready to be exchanged with a web front end.
- **SVG**: [`svg`](@ref) and [`write_svg`](@ref); construction geometry is dashed and
  derived features are drawn in blue. Elements carry `data-id` and `data-feature`
  attributes for interactive use.
- **DXF**: [`write_dxf`](@ref) writes ASCII DXF (R12) with `LINE`, `CIRCLE` and `ARC`
  entities in the sketch unit, for CAD programs, laser cutters and CNC software.
- **Makie**: with a Makie backend loaded, `draw(s)` and `draw!(ax, s; regions = true)`
  plot a sketch, optionally with its filled regions.

```@example io
s = Sketch(; unit = u"cm")
seg = segment!(s, (0, 0), (4, 0))
circle!(s, (2, 1), 0.5)
str = sprint(write_json, s)
print(first(str, 300))
```

```@example io
t = read_json(IOBuffer(str))
todict(t) == todict(s)
```
