# SVG export.

_fmt(v::Real) = (r = round(v; digits = 3); isinteger(r) ? string(Int(r)) : string(r))

"""
    svg(s::Sketch; width = 800, margin = 20, construction = true, points = true,
        stroke = "black", construction_stroke = "#888", stroke_width = 1.5) -> String

The sketch as an SVG document scaled to `width` pixels. Construction geometry is drawn
dashed (or omitted with `construction = false`), points as small dots. Infinite lines are
clipped to the drawing area.
"""
function svg(s::Sketch; width::Real = 800, margin::Real = 20, construction::Bool = true, points::Bool = true,
             features::Bool = true, stroke::AbstractString = "black", construction_stroke::AbstractString = "#888",
             feature_stroke::AbstractString = "#1f5fbf", stroke_width::Real = 1.5)
    shapes = features ? [(id, g) for id in Sketch2D.features(s) for g in something(geometry(s, id), Shape[])] : Tuple{FeatureId,Shape}[]
    bb = _bbox(s; construction)
    if !isempty(shapes)
        pts = reduce(vcat, (_extent_points(g) for (_, g) in shapes))
        bb === nothing || append!(pts, [bb[1], bb[2]])
        bb = (minimum(first, pts), minimum(last, pts)), (maximum(first, pts), maximum(last, pts))
    end
    (x0, y0), (x1, y1) = bb === nothing ? ((-1.0, -1.0), (1.0, 1.0)) : bb
    w, h = max(x1 - x0, 1e-9), max(y1 - y0, 1e-9)
    if w < 1e-6 * h || h < 1e-6 * w  # degenerate extent: pad to a square
        c, m = ((x0 + x1) / 2, (y0 + y1) / 2), max(w, h) / 2
        x0, x1, y0, y1, w, h = c[1] - m, c[1] + m, c[2] - m, c[2] + m, 2m, 2m
    end
    k = (width - 2margin) / w
    height = h * k + 2margin
    X(x) = (x - x0) * k + margin
    Y(y) = (y1 - y) * k + margin

    io = IOBuffer()
    println(io, """<svg xmlns="http://www.w3.org/2000/svg" width="$(_fmt(width))" height="$(_fmt(height))" viewBox="0 0 $(_fmt(width)) $(_fmt(height))">""")
    println(io, """<g fill="none" stroke-width="$(_fmt(stroke_width))" stroke-linecap="round">""")
    style(id) = isconstruction(s, id) ? """stroke="$construction_stroke" stroke-dasharray="6 4\"""" : """stroke="$stroke\""""
    for id in entities(s)
        id isa PointId && continue
        !construction && isconstruction(s, id) && continue
        attrs = style(id) * """ data-id="$(id.n)\""""
        if id isa LineId
            (px, py), (dx, dy) = _xy(s, s[id].p), direction(s, id)
            # clip the line to the drawing rectangle, extended by the margin
            mx, my = margin / k, margin / k
            ts = Float64[]
            abs(dx) > 1e-12 && append!(ts, ((x0 - mx - px) / dx, (x1 + mx - px) / dx))
            abs(dy) > 1e-12 && append!(ts, ((y0 - my - py) / dy, (y1 + my - py) / dy))
            inside(t) = (x0 - mx - 1e-9 <= px + t * dx <= x1 + mx + 1e-9) && (y0 - my - 1e-9 <= py + t * dy <= y1 + my + 1e-9)
            ts = filter(inside, ts)
            isempty(ts) && continue
            ta, tb = extrema(ts)
            println(io, """<line x1="$(_fmt(X(px + ta * dx)))" y1="$(_fmt(Y(py + ta * dy)))" x2="$(_fmt(X(px + tb * dx)))" y2="$(_fmt(Y(py + tb * dy)))" $attrs/>""")
        elseif id isa SegmentId
            (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
            println(io, """<line x1="$(_fmt(X(px)))" y1="$(_fmt(Y(py)))" x2="$(_fmt(X(qx)))" y2="$(_fmt(Y(qy)))" $attrs/>""")
        elseif id isa CircleId
            (cx, cy), r = _xy(s, s[id].c), _radius(s.x, s, id)
            println(io, """<circle cx="$(_fmt(X(cx)))" cy="$(_fmt(Y(cy)))" r="$(_fmt(r * k))" $attrs/>""")
        elseif id isa ArcId
            _svgshape(io, shape(s, id), X, Y, k, attrs)
        end
    end
    for (id, g) in shapes
        _svgshape(io, g, X, Y, k, "stroke=\"$feature_stroke\" data-feature=\"$(id.n)\"")
    end
    println(io, "</g>")
    if points
        println(io, """<g stroke="none">""")
        for id in entities(s; kind = :point)
            !construction && isconstruction(s, id) && continue
            x, y = _xy(s, id)
            fill = isconstruction(s, id) ? construction_stroke : stroke
            println(io, """<circle cx="$(_fmt(X(x)))" cy="$(_fmt(Y(y)))" r="$(_fmt(2 * stroke_width))" fill="$fill" data-id="$(id.n)"/>""")
        end
        println(io, "</g>")
    end
    println(io, "</svg>")
    String(take!(io))
end

_svgshape(io, g::SegmentShape, X, Y, k, attrs) =
    println(io, """<line x1="$(_fmt(X(g.a[1])))" y1="$(_fmt(Y(g.a[2])))" x2="$(_fmt(X(g.b[1])))" y2="$(_fmt(Y(g.b[2])))" $attrs/>""")
_svgshape(io, g::CircleShape, X, Y, k, attrs) =
    println(io, """<circle cx="$(_fmt(X(g.center[1])))" cy="$(_fmt(Y(g.center[2])))" r="$(_fmt(g.radius * k))" $attrs/>""")
function _svgshape(io, g::ArcShape, X, Y, k, attrs)
    (cx, cy), r, sw = g.center, g.radius, g.sweep
    (ax, ay), (bx, by) = endpoints(g)
    large = abs(sw) > π ? 1 : 0
    # the y flip turns counterclockwise (math) into SVG's negative sweep direction
    flag = sw > 0 ? 0 : 1
    R = _fmt(r * k)
    d = if abs(sw) >= 2π - 1e-12
        mx, my = cx - (ax - cx), cy - (ay - cy)
        "M $(_fmt(X(ax))) $(_fmt(Y(ay))) A $R $R 0 0 $flag $(_fmt(X(mx))) $(_fmt(Y(my))) A $R $R 0 0 $flag $(_fmt(X(ax))) $(_fmt(Y(ay)))"
    else
        "M $(_fmt(X(ax))) $(_fmt(Y(ay))) A $R $R 0 $large $flag $(_fmt(X(bx))) $(_fmt(Y(by)))"
    end
    println(io, """<path d="$d" $attrs/>""")
end

"""
    write_svg(io_or_path, s::Sketch; kwargs...)

Write [`svg`](@ref) output to a stream or file.
"""
write_svg(io::IO, s::Sketch; kwargs...) = (print(io, svg(s; kwargs...)); nothing)
write_svg(path::AbstractString, s::Sketch; kwargs...) = open(io -> write_svg(io, s; kwargs...), path, "w")
