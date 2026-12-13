# Editing operations: split, trim, extend, fillet, chamfer, mirror, patterns and tangent
# constructions. They modify the sketch and add constraints so that the result stays
# parametric.

# --- positions along curves ------------------------------------------------------------
# segments: t ∈ [0, 1]; arcs: φ ∈ [0, |sweep|] from the start in the arc's direction;
# circles: θ ∈ [0, 2π) counterclockwise from +x.

function _param(s::Sketch, id::SegmentId, q)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    dx, dy = qx - px, qy - py
    ((q[1] - px) * dx + (q[2] - py) * dy) / (dx^2 + dy^2)
end
function _param(s::Sketch, id::ArcId, q)
    e = s[id]
    (cx, cy), (ax, ay) = _xy(s, e.c), _xy(s, e.a)
    θa, θ = atan(ay - cy, ax - cx), atan(q[2] - cy, q[1] - cx)
    φ = mod(e.ccw ? θ - θa : θa - θ, 2π)
    φ > 2π - 1e-9 ? φ - 2π : φ
end
_param(s::Sketch, id::CircleId, q) = (c = _xy(s, s[id].c); mod(atan(q[2] - c[2], q[1] - c[1]), 2π))

function _at(s::Sketch, id::SegmentId, t)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    (px + t * (qx - px), py + t * (qy - py))
end
function _at(s::Sketch, id::ArcId, φ)
    e = s[id]
    (cx, cy), (ax, ay), r = _xy(s, e.c), _xy(s, e.a), _radius(s.x, s, id)
    θ = atan(ay - cy, ax - cx) + (e.ccw ? φ : -φ)
    (cx + r * cos(θ), cy + r * sin(θ))
end
_at(s::Sketch, id::CircleId, θ) = (c = _xy(s, s[id].c); r = _radius(s.x, s, id); (c[1] + r * cos(θ), c[2] + r * sin(θ)))

_span(s::Sketch, ::SegmentId) = 1.0
_span(s::Sketch, id::ArcId) = abs(_sweep(s.x, s, id))

# All intersections of `id` with the other curves as (parameter, cutting curve).
function _cuts(s::Sketch, id::CurveId)
    cuts = Tuple{Float64,Id}[]
    for other in entities(s)
        (other == id || other isa PointId) && continue
        for q in _isects(s, id, other)
            push!(cuts, (_param(s, id, q), other))
        end
    end
    sort!(cuts; by = first)
end

# --- entity surgery --------------------------------------------------------------------

_with_endpoint(e::SegmentEntity, k, p) = k == 1 ? SegmentEntity(p, e.p2, e.construction) : SegmentEntity(e.p1, p, e.construction)
_with_endpoint(e::ArcEntity, k, p) = k == 1 ? ArcEntity(e.c, p, e.b, e.ccw, e.construction) : ArcEntity(e.c, e.a, p, e.ccw, e.construction)

# Replace endpoint `k` of a segment or arc by the point `p`. The old point is removed if
# nothing else uses it (`cleanup`).
function _set_endpoint!(s::Sketch, id::Union{SegmentId,ArcId}, k::Int, p::PointId; cleanup::Bool = true)
    old = endpoints(s, id)[k]
    s.entities[id.n] = _with_endpoint(s[id], k, p)
    cleanup && haskey(s, old) && isempty(dependents(s, old)) && delete!(s, old)
    id
end

# Point constraints that referred to `old` now refer to `new` (used when an entity changes
# kind); constraints that do not apply to the new kind are dropped.
function _remap_constraints!(s::Sketch, old::Id, new::Id)
    for n in collect(keys(s.constraints))
        c = s.constraints[n]
        old in _constrained(c) || continue
        if c isa Fix
            s.constraints[n] = _normalize(s, Fix(new))
            continue
        end
        args = [getfield(c, f) == old ? new : getfield(c, f) for f in fieldnames(typeof(c))]
        try
            s.constraints[n] = typeof(c)(args...)
        catch
            _drop_constraint!(s, n)
        end
    end
end

_newpoint!(s::Sketch, q; construction = false) = point!(s, q[1], q[2]; construction)

# --- split, trim, extend ---------------------------------------------------------------

"""
    split!(s, curve, at) -> (first, second)

Split a segment or arc at a point id or at the point nearest to `(x, y)`. The original id
keeps the first piece (and its constraints); the pieces share the split point. Segment
pieces are constrained to be collinear, arc pieces share their center.
"""
function split!(s::Sketch, id::Union{SegmentId,ArcId}, at)
    p = at isa PointId ? at : _newpoint!(s, _closest(s, id, _tuple(s, at)); construction = isconstruction(s, id))
    e = s[id]
    last = endpoints(s, id)[2]
    new = id isa SegmentId ? segment!(s, p, last; construction = e.construction) :
          arc!(s, e.c, p, last; ccw = e.ccw, construction = e.construction)
    _set_endpoint!(s, id, 2, p)
    id isa SegmentId && constrain!(s, Collinear(id, new))
    id, new
end

"""
    trim!(s, curve, (x, y)) -> Vector of remaining ids

Remove the part of a segment, arc or circle around the picked point that lies between
its neighbouring intersections with other curves (or its end points). New end points are
constrained to lie on the cutting curves. A curve without intersections in the picked
part is deleted; a trimmed circle becomes an arc.
"""
function trim!(s::Sketch, id::Union{SegmentId,ArcId,CircleId}, pick::Tuple{Any,Any})
    t0 = _param(s, id, _closest(s, id, _tuple(s, pick)))
    cuts = _cuts(s, id)
    ϵ = 1e-9
    if id isa CircleId
        ts = unique(c -> round(c[1]; digits = 9), cuts)
        length(ts) >= 2 || throw(ArgumentError("a circle needs two intersections to be trimmed"))
        hi = something(findfirst(c -> c[1] > t0, ts), 1)
        lo = something(findlast(c -> c[1] < t0, ts), length(ts))
        (thi, chi), (tlo, clo) = ts[hi], ts[lo]
        e = s[id]
        a = _newpoint!(s, _at(s, id, thi); construction = e.construction)
        b = _newpoint!(s, _at(s, id, tlo); construction = e.construction)
        arc = arc!(s, e.c, a, b; ccw = true, construction = e.construction)
        _remap_constraints!(s, id, arc)
        delete!(s, id)
        constrain!(s, PointOn(a, chi), PointOn(b, clo))
        return Id[arc]
    end
    span = _span(s, id)
    inner = filter(c -> ϵ < c[1] < span - ϵ, cuts)
    lo = findlast(c -> c[1] < t0, inner)
    hi = findfirst(c -> c[1] > t0, inner)
    e = s[id]
    if lo === nothing && hi === nothing
        delete!(s, id; cascade = true)
        return Id[]
    elseif lo === nothing
        p = _newpoint!(s, _at(s, id, inner[hi][1]); construction = e.construction)
        _set_endpoint!(s, id, 1, p)
        constrain!(s, PointOn(p, inner[hi][2]))
        return Id[id]
    elseif hi === nothing
        p = _newpoint!(s, _at(s, id, inner[lo][1]); construction = e.construction)
        _set_endpoint!(s, id, 2, p)
        constrain!(s, PointOn(p, inner[lo][2]))
        return Id[id]
    end
    pa = _newpoint!(s, _at(s, id, inner[lo][1]); construction = e.construction)
    pb = _newpoint!(s, _at(s, id, inner[hi][1]); construction = e.construction)
    last = endpoints(s, id)[2]
    new = id isa SegmentId ? segment!(s, pb, last; construction = e.construction) :
          arc!(s, e.c, pb, last; ccw = e.ccw, construction = e.construction)
    _set_endpoint!(s, id, 2, pa)
    id isa SegmentId && constrain!(s, Collinear(id, new))
    constrain!(s, PointOn(pa, inner[lo][2]), PointOn(pb, inner[hi][2]))
    Id[id, new]
end

"""
    extend!(s, curve, (x, y)) -> id

Extend the end of a segment or arc nearest to `(x, y)` up to the next curve its carrier
meets. The new end point is constrained to lie on that curve.
"""
function extend!(s::Sketch, id::Union{SegmentId,ArcId}, pick::Tuple{Any,Any})
    q = _tuple(s, pick)
    ends = endpoints(s, id)
    k = hypot((_xy(s, ends[1]) .- q)...) <= hypot((_xy(s, ends[2]) .- q)...) ? 1 : 2
    span = _span(s, id)
    best = nothing
    for other in entities(s)
        (other == id || other isa PointId) && continue
        for r in _isects(s, id, other; extent_a = false)
            t = id isa SegmentId ? _param(s, id, r) : mod(_param(s, id, r), 2π)
            gain = if id isa SegmentId
                k == 2 ? t - 1 : -t
            else
                t <= span + 1e-9 ? -1.0 : (k == 2 ? t - span : 2π - t)
            end
            gain > 1e-9 && (best === nothing || gain < best[1]) && (best = (gain, r, other))
        end
    end
    best === nothing && throw(ArgumentError("no curve to extend $id to"))
    p = _newpoint!(s, best[2]; construction = isconstruction(s, id))
    _set_endpoint!(s, id, k, p)
    constrain!(s, PointOn(p, best[3]))
    id
end

# --- fillets and chamfers --------------------------------------------------------------

function _corner(s::Sketch, a::Id, b::Id, corner)
    ea, eb = endpoints(s, a), endpoints(s, b)
    common = corner === nothing ? intersect(collect(ea), collect(eb)) : [corner]
    length(common) == 1 || throw(ArgumentError("$a and $b must share exactly one end point (or pass `corner`)"))
    P = only(common)
    ia, ib = findfirst(==(P), ea), findfirst(==(P), eb)
    (ia === nothing || ib === nothing) && throw(ArgumentError("$P is not an end point of both $a and $b"))
    P, ia, ib
end

# foot of the perpendicular from m on the carrier of a curve
function _foot(s::Sketch, id::LinearId, m)
    (px, py), (dx, dy) = _xy(s, _anchor(s, id)), direction(s, id)
    t = (m[1] - px) * dx + (m[2] - py) * dy
    (px + t * dx, py + t * dy)
end
function _foot(s::Sketch, id::RoundId, m)
    c, R = _xy(s, s[id].c), _radius(s.x, s, id)
    d = hypot(m[1] - c[1], m[2] - c[2])
    (c[1] + R * (m[1] - c[1]) / d, c[2] + R * (m[2] - c[2]) / d)
end

# Intersection points of two LSG2D cycles (lines or circles).
function _cycle_points(A::LSG.Cycle, B::LSG.Cycle)
    if LSG.isline(A) && LSG.isline(B)
        (n1, d1), (n2, d2) = (LSG.normal(A), LSG.distance(A)), (LSG.normal(B), LSG.distance(B))
        m = meet(PGA.Line(n1[1], n1[2], -d1), PGA.Line(n2[1], n2[2], -d2))
        return PGA.isideal(m) ? NTuple{2,Float64}[] : [Tuple(PGA.coordinates(m))]
    end
    pp = meet(LSG.conformal(A), LSG.conformal(B))
    CGA.isimaginary(pp) && return NTuple{2,Float64}[]
    ps = CGA.points(pp)
    [Tuple(CGA.coordinates(p)) for p in ps if p isa CGA.Point]
end

# The fillet of radius r at the corner P: its center lies on the Laguerre offsets of both
# oriented carriers by ±r (LSG2D `offset`, which moves every cycle sideways by r), and its
# tangent points must lie on the curves. Of all candidates the one closest to the corner
# is used.
function _fillet_geometry(s::Sketch, a::Id, b::Id, r::Float64, P::PointId)
    A, B = cycle(s, a), cycle(s, b)
    pc = _xy(s, P)
    tol = sqrt(_tol(s))
    best = nothing
    for σa in (1, -1), σb in (1, -1)
        for m in _cycle_points(LSG.offset(σa * r)(A), LSG.offset(σb * r)(B))
            ta, tb = _foot(s, a, m), _foot(s, b, m)
            (_inextent(s, a, ta, tol) && _inextent(s, b, tb, tol)) || continue
            cost = hypot((ta .- pc)...) + hypot((tb .- pc)...)
            (best === nothing || cost < best[1]) && (best = (cost, m, ta, tb))
        end
    end
    best === nothing && throw(ArgumentError("no fillet of radius $r fits between $a and $b"))
    _, m, ta, tb = best
    m, ta, tb, _wedge(ta .- m, tb .- m) > 0
end

"""
    fillet!(s, a, b; radius, corner = nothing) -> (arc, radius_constraint)

Round the corner where the segments or arcs `a` and `b` meet with an arc of the given
radius. The arc is tangent to both curves (`Tangent` constraints), and its radius is a
`Radius` dimension that can be changed with [`value!`](@ref). The corner point is kept as
construction geometry on both carriers, so dimensions to it remain valid.

The fillet center is found with Lie sphere geometry: it lies on the Laguerre offsets of
both oriented curves by the radius.
"""
function fillet!(s::Sketch, a::Union{SegmentId,ArcId}, b::Union{SegmentId,ArcId}; radius, corner::Union{Nothing,PointId} = nothing)
    r = _positive(_fval(s, radius, :length, "radius"), "radius")
    P, ia, ib = _corner(s, a, b, corner)
    m, ta, tb, ccw = _fillet_geometry(s, a, b, r, P)
    c = isconstruction(s, a) && isconstruction(s, b)
    pa, pb = _newpoint!(s, ta; construction = c), _newpoint!(s, tb; construction = c)
    arc = arc!(s, _newpoint!(s, m; construction = true), pa, pb; ccw, construction = c)
    _set_endpoint!(s, a, ia, pa; cleanup = false)
    _set_endpoint!(s, b, ib, pb; cleanup = false)
    construction!(s, P)
    cs = constrain!(s, PointOn(P, a), PointOn(P, b), Tangent(a, arc), Tangent(b, arc), Radius(arc, r))
    radius isa AbstractString && value!(s, cs[end], radius)
    arc, cs[end]
end

function _chamfer_points(s::Sketch, a::SegmentId, b::SegmentId, d1, d2, P, ia, ib)
    pc = _xy(s, P)
    away(id, k) = _unit(_xy(s, endpoints(s, id)[3-k]) .- pc)
    (d1 < _len(s, length(s, a)) && d2 < _len(s, length(s, b))) || throw(ArgumentError("chamfer longer than the segments"))
    pc .+ d1 .* away(a, ia), pc .+ d2 .* away(b, ib)
end

"""
    chamfer!(s, a, b; distance, distance2 = distance, corner = nothing) -> (segment, constraints)

Cut the corner between two segments with a straight segment starting `distance` (and
`distance2`) from the corner along each segment. The corner is kept as construction
geometry, and the two distances become `Distance` dimensions.
"""
function chamfer!(s::Sketch, a::SegmentId, b::SegmentId; distance, distance2 = distance, corner::Union{Nothing,PointId} = nothing)
    d1, d2 = _positive(_fval(s, distance, :length, "distance"), "distance"), _positive(_fval(s, distance2, :length, "distance"), "distance")
    P, ia, ib = _corner(s, a, b, corner)
    ta, tb = _chamfer_points(s, a, b, d1, d2, P, ia, ib)
    c = isconstruction(s, a) && isconstruction(s, b)
    pa, pb = _newpoint!(s, ta; construction = c), _newpoint!(s, tb; construction = c)
    seg = segment!(s, pa, pb; construction = c)
    _set_endpoint!(s, a, ia, pa; cleanup = false)
    _set_endpoint!(s, b, ib, pb; cleanup = false)
    construction!(s, P)
    cs = constrain!(s, PointOn(P, a), PointOn(P, b), Distance(P, pa, d1), Distance(P, pb, d2))
    distance isa AbstractString && value!(s, cs[3], distance)
    distance2 isa AbstractString && value!(s, cs[4], distance2)
    seg, cs[3:4]
end

# --- mirror and patterns -----------------------------------------------------------------

function _points_of(s::Sketch, ids)
    pts = PointId[]
    for id in ids
        for p in (id isa PointId ? [id] : _refs(s[id]))
            p in pts || push!(pts, p)
        end
    end
    pts
end

# Copy entities with a point map `f` (sketch numbers), rotating line directions by `rot`
# and reversing arcs if `reverse`. `share(p)` may return an existing point to reuse.
function _copy!(s::Sketch, ids, f, rot, reverse; share = p -> nothing)
    map = Dict{Id,Id}()
    for p in _points_of(s, ids)
        q = share(p)
        map[p] = q === nothing ? _newpoint!(s, f(_xy(s, p)); construction = isconstruction(s, p)) : q
    end
    for id in ids
        id isa PointId && continue
        e = s[id]
        map[id] = if e isa LineEntity
            line!(s, map[e.p], rot(s.x[e.θ]); construction = e.construction)
        elseif e isa SegmentEntity
            segment!(s, map[e.p1], map[e.p2]; construction = e.construction)
        elseif e isa CircleEntity
            circle!(s, map[e.c], s.x[e.r]; construction = e.construction)
        else
            arc!(s, map[e.c], map[e.a], map[e.b]; ccw = reverse ? !e.ccw : e.ccw, construction = e.construction)
        end
    end
    [map[id] for id in ids], map
end

"""
    mirror!(s, ids, axis; constrain = true) -> Vector of new ids

Mirror entities in a line or segment (a PGA2D reflection). Points on the axis are shared
rather than copied; arcs reverse their orientation. With `constrain = true` every copied
point gets a `Symmetry` constraint and mirrored circles an `Equal` constraint, so the copy
follows the original.
"""
function mirror!(s::Sketch, ids::AbstractVector{<:Id}, axis::LinearId; constrain::Bool = true)
    ids = filter(!=(axis), ids)
    L = pga(s, axis)
    tol = sqrt(_tol(s))
    f(q) = Tuple(PGA.coordinates(PGA.reflect(PGA.Point(q...), L)))
    θaxis = _angle(s.x, s, axis)
    share(p) = abs(_signed_distance(s.x, s, p, axis)) <= tol ? p : nothing
    new, map = _copy!(s, ids, f, θ -> 2θaxis - θ, true; share)
    if constrain
        for (p, q) in map
            p isa PointId && p != q && constrain!(s, Symmetry(p, q, axis))
            p isa CircleId && constrain!(s, Equal(p, q))
        end
    end
    new
end

"""
    linear_pattern!(s, ids, (dx, dy), n) -> Vector of copies

Place `n - 1` copies of the entities, each shifted by a further `(dx, dy)` (powers of a
PGA2D translation motor). The copies are independent geometry; use
[`linear_pattern`](@ref) for a live pattern that follows the original.
"""
function linear_pattern!(s::Sketch, ids::AbstractVector{<:Id}, step::Tuple{Any,Any}, n::Integer)
    n >= 1 || throw(ArgumentError("n must be positive"))
    M = PGA.translation(_tuple(s, step)...)
    [first(_copy!(s, ids, q -> Tuple(PGA.coordinates((M^k)(PGA.Point(q...)))), θ -> θ, false)) for k in 1:n-1]
end

"""
    circular_pattern!(s, ids, center, n; angle = 2π) -> Vector of copies

Place `n - 1` rotated copies of the entities around `center` (a point id or `(x, y)`),
spread evenly over the full circle or, for another `angle`, from 0 to `angle` (powers of
a PGA2D rotation motor). See [`circular_pattern`](@ref) for a live pattern.
"""
function circular_pattern!(s::Sketch, ids::AbstractVector{<:Id}, center, n::Integer; angle = 2π)
    n >= 1 || throw(ArgumentError("n must be positive"))
    c = center isa PointId ? _xy(s, center) : _tuple(s, center)
    α = _pattern_step(_ang(angle), n)
    M = PGA.rotation(PGA.Point(c...), α)
    [first(_copy!(s, ids, q -> Tuple(PGA.coordinates((M^k)(PGA.Point(q...)))), θ -> θ + k * α, false)) for k in 1:n-1]
end

_pattern_step(α, n) = isapprox(abs(α), 2π; atol = 1e-12) || n == 1 ? α / n : α / (n - 1)

# --- tangent constructions ---------------------------------------------------------------

_footpoint(s::Sketch, id::PointId, L::LSG.Cycle) = _xy(s, id)
function _footpoint(s::Sketch, id::RoundId, L::LSG.Cycle)
    (nx, ny), d = LSG.normal(L), LSG.distance(L)
    c = _xy(s, s[id].c)
    t = nx * c[1] + ny * c[2] - d
    (c[1] - t * nx, c[2] - t * ny)
end

function _tangent_lines(s::Sketch, a, b)
    sols = LSG.apollonius(cycle(s, a), cycle(s, b), LSG.Infinity(); orientations = :all)
    [(_footpoint(s, a, L), _footpoint(s, b, L)) for L in sols if LSG.isline(L)]
end

"""
    tangent_lines(s, a, b) -> Vector{((x1, y1), (x2, y2))}

The common tangent lines of two circles/arcs (or from a point to a circle), as pairs of
tangent points. They are the solutions of the Apollonius problem for `a`, `b` and the
point at infinity in Lie sphere geometry: a cycle through infinity is a line.
"""
tangent_lines(s::Sketch, a::Union{PointId,RoundId}, b::Union{PointId,RoundId}) =
    [(_qlen.(Ref(s), p), _qlen.(Ref(s), q)) for (p, q) in _tangent_lines(s, a, b)]

_nearest(cands, near, key) = near === nothing ? first(cands) : cands[argmin([hypot((key(c) .- near)...) for c in cands])]

"""
    tangent_line!(s, a, b; near = nothing) -> segment id

Create a segment along a common tangent of `a` and `b` (circles, arcs or points) with
`Tangent` constraints. Of the up to four tangents the one whose midpoint is closest to
`near` is used.
"""
function tangent_line!(s::Sketch, a::Union{PointId,RoundId}, b::Union{PointId,RoundId}; near = nothing)
    cands = _tangent_lines(s, a, b)
    isempty(cands) && throw(ArgumentError("$a and $b have no common tangent"))
    p, q = _nearest(cands, near === nothing ? nothing : _tuple(s, near), c -> (c[1] .+ c[2]) ./ 2)
    pa = a isa PointId ? a : _newpoint!(s, p)
    pb = b isa PointId ? b : _newpoint!(s, q)
    seg = segment!(s, pa, pb)
    a isa RoundId && constrain!(s, PointOn(pa, a), Tangent(seg, a; at = pa))
    b isa RoundId && constrain!(s, PointOn(pb, b), Tangent(seg, b; at = pb))
    seg
end

function _tangent_circles(s::Sketch, a, b, c)
    sols = LSG.apollonius(cycle(s, a), cycle(s, b), cycle(s, c); orientations = :all)
    out = Tuple{NTuple{2,Float64},Float64}[]
    for t in sols
        LSG.iscircle(t) || continue
        m, r = Tuple(LSG.center(t)), abs(LSG.radius(t))
        any(o -> hypot((o[1] .- m)...) + abs(o[2] - r) < 1e-9 * max(1.0, r), out) || push!(out, (m, r))
    end
    out
end

"""
    tangent_circles(s, a, b, c) -> Vector{((x, y), r)}

All circles tangent to three curves or passing through points (the Apollonius problem in
Lie sphere geometry, for any mix of points, lines, segments, circles and arcs; segments
and arcs are treated as their carriers).
"""
tangent_circles(s::Sketch, a::Union{PointId,CurveId}, b::Union{PointId,CurveId}, c::Union{PointId,CurveId}) =
    [(_qlen.(Ref(s), m), _qlen(s, r)) for (m, r) in _tangent_circles(s, a, b, c)]

"""
    tangent_circle!(s, a, b, c; near = nothing) -> circle id

Create a circle tangent to three curves (or through points), constrained with `Tangent`
and `PointOn`. Of the solutions the one whose center is closest to `near` is used.
"""
function tangent_circle!(s::Sketch, a::Union{PointId,CurveId}, b::Union{PointId,CurveId}, c::Union{PointId,CurveId}; near = nothing)
    cands = _tangent_circles(s, a, b, c)
    isempty(cands) && throw(ArgumentError("no circle is tangent to $a, $b and $c"))
    m, r = _nearest(cands, near === nothing ? nothing : _tuple(s, near), first)
    circ = circle!(s, m, r)
    for x in (a, b, c)
        constrain!(s, x isa PointId ? PointOn(x, circ) : Tangent(x, circ))
    end
    circ
end
