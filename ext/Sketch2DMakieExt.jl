module Sketch2DMakieExt

using Sketch2D
using Sketch2D: Shape, SegmentShape, ArcShape, CircleShape, PointId, LineId, SegmentId, ArcId, CircleId,
    shape, isconstruction, entities, geometry, direction, _xy
using CliffordGeometry
using Makie

_samples(sweep) = max(2, ceil(Int, 48 * abs(sweep) / π))
_curve(sh::SegmentShape) = [Point2f(sh.a...), Point2f(sh.b...)]
_curve(sh::ArcShape) = [Point2f((sh.center .+ sh.radius .* (cos(θ), sin(θ)))...)
                        for θ in range(sh.start, sh.start + sh.sweep; length = _samples(sh.sweep))]
_curve(sh::CircleShape) = _curve(ArcShape(sh.center, sh.radius, 0.0, 2π))

# closed profile as a polygon outline (dropping repeated joint points)
function _outline(p)
    pts = Point2f[]
    for sh in p.shapes
        c = _curve(sh)
        append!(pts, isempty(pts) ? c : c[2:end])
    end
    length(pts) > 1 && pts[1] ≈ pts[end] ? pts[1:end-1] : pts
end

"""
    draw!(ax, s::Sketch; kwargs...)

Draw a sketch into a Makie axis: curves (construction geometry dashed), points, the
geometry of derived features and, with `regions = true`, the filled regions (with holes)
formed by the sketch's own entities.
"""
function CliffordGeometry.draw!(ax::Makie.AbstractAxis, s::Sketch; color = :black, construction_color = :gray60,
                                feature_color = "#1f5fbf", region_color = (:steelblue, 0.15), linewidth = 1.5,
                                markersize = 6, construction::Bool = true, points::Bool = true, features::Bool = true,
                                regions::Bool = false)
    plots = Any[]
    if regions
        for r in Sketch2D.regions(s; features = false)
            push!(plots, poly!(ax, Makie.Polygon(_outline(r.outer), Vector{Point2f}[_outline(h) for h in r.holes]); color = region_color))
        end
    end
    for id in entities(s)
        id isa PointId && continue
        c = isconstruction(s, id)
        (c && !construction) && continue
        style = (; color = c ? construction_color : color, linewidth, linestyle = c ? :dash : :solid)
        if id isa LineId
            (px, py), (dx, dy) = _xy(s, Sketch2D.point(s, id)), direction(s, id)
            push!(plots, abs(dx) < 1e-12 ? vlines!(ax, px; style...) : ablines!(ax, py - dy / dx * px, dy / dx; style...))
        else
            push!(plots, lines!(ax, _curve(shape(s, id)); style...))
        end
    end
    if features
        for f in Sketch2D.features(s), sh in something(geometry(s, f), Shape[])
            push!(plots, lines!(ax, _curve(sh); color = feature_color, linewidth))
        end
    end
    if points
        ids = [p for p in entities(s; kind = :point) if construction || !isconstruction(s, p)]
        pts = [Point2f(_xy(s, p)...) for p in ids]
        cols = [isconstruction(s, p) ? construction_color : color for p in ids]
        isempty(pts) || push!(plots, scatter!(ax, pts; color = cols, markersize))
    end
    plots
end

"""
    draw(s::Sketch; figure = (;), axis = (;), kwargs...)

A new figure with the sketch drawn into an axis with equal aspect ratio.
"""
function CliffordGeometry.draw(s::Sketch; figure = (;), axis = (;), kwargs...)
    fig = Figure(; figure...)
    ax = Axis(fig[1, 1]; aspect = DataAspect(), axis...)
    CliffordGeometry.draw!(ax, s; kwargs...)
    fig
end

end
