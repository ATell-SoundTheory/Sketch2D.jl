# Exact offsets of line/arc profiles by Laguerre transformations (LSG2D).

_cycle(sh::SegmentShape) = (d = _unit(sh.b .- sh.a); LSG.Line(-d[2], d[1], -d[2] * sh.a[1] + d[1] * sh.a[2]))
_cycle(sh::ArcShape) = LSG.Circle(sh.center..., sign(sh.sweep) * sh.radius)
_cycle(sh::CircleShape) = LSG.Circle(sh.center..., sh.radius)

function _lsgfoot(L::LSG.Cycle, q)
    (nx, ny), d = LSG.normal(L), LSG.distance(L)
    t = nx * q[1] + ny * q[2] - d
    (q[1] - t * nx, q[2] - t * ny)
end

# Offset a shape by δ to the right of its direction: the Laguerre offset versor of LSG2D
# applied to its oriented cycle. Arcs whose radius would change sign vanish (`nothing`).
function _offset_shape(sh::SegmentShape, δ)
    L = LSG.offset(δ)(_cycle(sh))
    SegmentShape(_lsgfoot(L, sh.a), _lsgfoot(L, sh.b))
end
function _offset_shape(sh::Union{ArcShape,CircleShape}, δ)
    C = LSG.offset(δ)(_cycle(sh))
    r = LSG.radius(C)
    σ = sh isa ArcShape ? sign(sh.sweep) : 1.0
    (sign(r) == σ && abs(r) > 1e-12) || return nothing
    sh isa CircleShape ? CircleShape(Tuple(LSG.center(C)), abs(r)) : ArcShape(Tuple(LSG.center(C)), abs(r), sh.start, sh.sweep)
end

_tstart(sh::SegmentShape) = _unit(sh.b .- sh.a)
_tend(sh::SegmentShape) = _tstart(sh)
_tstart(sh::ArcShape) = sign(sh.sweep) .* (-sin(sh.start), cos(sh.start))
_tend(sh::ArcShape) = (θ = sh.start + sh.sweep; sign(sh.sweep) .* (-sin(θ), cos(θ)))

_wrap(θ) = mod(θ + π, 2π) - π
_with_start(sh::SegmentShape, q) = SegmentShape(q, sh.b)
_with_end(sh::SegmentShape, q) = SegmentShape(sh.a, q)
function _with_start(sh::ArcShape, q)
    θ = sh.start + _wrap(atan(q[2] - sh.center[2], q[1] - sh.center[1]) - sh.start)
    ArcShape(sh.center, sh.radius, θ, sh.start + sh.sweep - θ)
end
function _with_end(sh::ArcShape, q)
    e = sh.start + sh.sweep
    ArcShape(sh.center, sh.radius, sh.start, sh.sweep + _wrap(atan(q[2] - sh.center[2], q[1] - sh.center[1]) - e))
end

function _meet_near(a::Shape, b::Shape, v)
    ps = _cycle_points(_cycle(a), _cycle(b))
    isempty(ps) ? nothing : ps[argmin([hypot((p .- v)...) for p in ps])]
end

"""
    offset(p::Profile, d; join = :round) -> Profile

The exact offset of a profile of segments and arcs at distance `d` (a length or a number
in the profile unit). Positive distances grow closed profiles; open profiles are offset
to the right of their direction. Every curve is moved by the Laguerre offset versor of
`CliffordGeometry.LSG2D` (lines shift, circles change radius). At convex corners the
pieces are joined by a round arc (`join = :round`) or extended until they meet
(`join = :miter`); at concave corners they are cut at their intersection.

Joins are resolved locally between neighbouring curves: offsets larger than the smallest
feature of the profile (which would make it intersect itself globally) are not cleaned
up.
"""
function offset(p::Profile, d; join::Symbol = :round)
    join in (:round, :miter) || throw(ArgumentError("join must be :round or :miter"))
    δ = d isa Unitful.Quantity ? Float64(ustrip(p.unit, d)) : Float64(d)
    p.closed && _moments(p)[1] < 0 && (δ = -δ)          # positive = outward
    if length(p.shapes) == 1 && p.shapes[1] isa CircleShape
        c = _offset_shape(p.shapes[1], δ)
        return Profile(c === nothing ? Shape[] : Shape[c], true, p.unit)
    end
    orig = Shape[]
    pieces = Shape[]
    for sh in p.shapes
        o = _offset_shape(sh, δ)
        o === nothing && continue
        push!(orig, sh)
        push!(pieces, o)
    end
    n = length(pieces)
    n == 0 && return Profile(Shape[], p.closed, p.unit)
    joins = Vector{Union{Nothing,Shape}}(nothing, n)
    tol = 1e-9 * max(1.0, maximum(sh -> maximum(abs, _first(sh)), pieces))
    for i in 1:(p.closed ? n : n - 1)
        j = mod1(i + 1, n)
        e, b = _last(pieces[i]), _first(pieces[j])
        hypot((e .- b)...) <= tol && continue                       # tangent continuation
        v = _last(orig[i])
        turn = _wedge(_tend(orig[i]), _tstart(orig[j]))
        if turn * δ > 0 && join == :round
            u, w = e .- v, b .- v
            joins[i] = ArcShape(v, abs(δ), atan(u[2], u[1]), atan(_wedge(u, w), _dot(u, w)))
        else
            x = _meet_near(pieces[i], pieces[j], v)
            x === nothing && continue
            pieces[i] = _with_end(pieces[i], x)
            pieces[j] = _with_start(pieces[j], x)
        end
    end
    out = Shape[]
    for i in 1:n
        push!(out, pieces[i])
        joins[i] === nothing || push!(out, joins[i])
    end
    Profile(out, p.closed, p.unit)
end

"""
    OffsetFeature

Live offset of the profiles formed by entities and features; see [`offset`](@ref).
"""
struct OffsetFeature <: Feature
    sources::Vector{Id}
    distance::Float64
    join::Symbol
end

"""
    offset(s::Sketch, ids, d; join = :round) -> Id{:feature}

A live offset of the profiles formed by the given segments, arcs, circles and features,
following the sketch as it changes (e.g. a tool path or a wall thickness).
"""
function offset(s::Sketch, ids::AbstractVector{<:Id}, d; join::Symbol = :round)
    join in (:round, :miter) || throw(ArgumentError("join must be :round or :miter"))
    _withexprs!(s, OffsetFeature(collect(Id, ids), _fval(s, d, :length, "distance"), join), :distance => d)
end

function _evaluate(s::Sketch, f::OffsetFeature, inputs)
    ps = profiles(_shapes(s, f.sources, inputs), s.unit; tol = sqrt(_tol(s)))
    reduce(vcat, (offset(p, f.distance; f.join).shapes for p in ps); init = Shape[])
end
