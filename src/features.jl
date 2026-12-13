# Shapes and derived (non-destructive) features evaluated in a Constructions graph.

"""
    Shape

Plain derived geometry in sketch numbers (lengths in the sketch unit, angles in radians):
[`SegmentShape`](@ref), [`ArcShape`](@ref) or [`CircleShape`](@ref). Shapes are the
values of derived features and of [`shape`](@ref).
"""
abstract type Shape end

"""
    SegmentShape(a, b)

A segment from the point `a` to `b` (tuples).
"""
struct SegmentShape <: Shape
    a::NTuple{2,Float64}
    b::NTuple{2,Float64}
end

"""
    ArcShape(center, radius, start, sweep)

An arc starting at angle `start` and sweeping by `sweep` (counterclockwise if positive).
"""
struct ArcShape <: Shape
    center::NTuple{2,Float64}
    radius::Float64
    start::Float64
    sweep::Float64
end

"""
    CircleShape(center, radius)
"""
struct CircleShape <: Shape
    center::NTuple{2,Float64}
    radius::Float64
end

_arcpoint(a::ArcShape, θ) = (a.center[1] + a.radius * cos(θ), a.center[2] + a.radius * sin(θ))
endpoints(a::ArcShape) = (_arcpoint(a, a.start), _arcpoint(a, a.start + a.sweep))
endpoints(a::SegmentShape) = (a.a, a.b)

"""
    shape(s, id) -> Shape

The current geometry of a segment, circle or arc as a [`Shape`](@ref).
"""
shape(s::Sketch, id::SegmentId) = SegmentShape(_xy(s, s[id].p1), _xy(s, s[id].p2))
shape(s::Sketch, id::CircleId) = CircleShape(_xy(s, s[id].c), _radius(s.x, s, id))
function shape(s::Sketch, id::ArcId)
    e = s[id]
    c, a = _xy(s, e.c), _xy(s, e.a)
    ArcShape(c, _radius(s.x, s, id), atan(a[2] - c[2], a[1] - c[1]), _sweep(s.x, s, id))
end

# Map a shape by a point map `f`; `orient = -1` for reflections.
_transform(sh::SegmentShape, f, orient) = SegmentShape(f(sh.a), f(sh.b))
_transform(sh::CircleShape, f, orient) = CircleShape(f(sh.center), sh.radius)
function _transform(sh::ArcShape, f, orient)
    c, p = f(sh.center), f(_arcpoint(sh, sh.start))
    ArcShape(c, sh.radius, atan(p[2] - c[2], p[1] - c[1]), orient * sh.sweep)
end

function _extent_points(sh::SegmentShape)
    [sh.a, sh.b]
end
function _extent_points(sh::CircleShape)
    [sh.center .+ sh.radius .* d for d in ((1, 0), (0, 1), (-1, 0), (0, -1))]
end
function _extent_points(sh::ArcShape)
    pts = collect(endpoints(sh))
    for θ in (0, π / 2, π, 3π / 2)
        δ = mod(sign(sh.sweep) * (θ - sh.start), 2π)
        δ <= abs(sh.sweep) && push!(pts, _arcpoint(sh, θ))
    end
    pts
end

# --- feature specifications ------------------------------------------------------------

"""
    MirrorFeature

Live mirror image of entities or features; see [`mirror`](@ref).
"""
struct MirrorFeature <: Feature
    sources::Vector{Id}
    axis::LinearId
end

"""
    LinearPatternFeature

Live linear pattern; see [`linear_pattern`](@ref).
"""
struct LinearPatternFeature <: Feature
    sources::Vector{Id}
    dx::Float64
    dy::Float64
    n::Int
end

"""
    CircularPatternFeature

Live circular pattern; see [`circular_pattern`](@ref).
"""
struct CircularPatternFeature <: Feature
    sources::Vector{Id}
    center::PointId
    n::Int
    angle::Float64
end

"""
    FilletFeature

Live (non-destructive) fillet; see [`fillet`](@ref).
"""
struct FilletFeature <: Feature
    a::Union{SegmentId,ArcId}
    b::Union{SegmentId,ArcId}
    radius::Float64
end

"""
    ChamferFeature

Live (non-destructive) chamfer; see [`chamfer`](@ref).
"""
struct ChamferFeature <: Feature
    a::SegmentId
    b::SegmentId
    d1::Float64
    d2::Float64
end

function _sources(f::Feature)
    ids = Id[]
    for name in fieldnames(typeof(f))
        v = getfield(f, name)
        v isa Id && push!(ids, v)
        v isa AbstractVector{<:Id} && append!(ids, v)
    end
    ids
end

Base.getindex(s::Sketch, id::FeatureId) = get(() -> throw(KeyError(id)), s.features, id.n)
Base.haskey(s::Sketch, id::FeatureId) = haskey(s.features, id.n)

function _addfeature!(s::Sketch, f::Feature)
    for src in _sources(f)
        haskey(s, src) || throw(KeyError(src))
    end
    n = s.next
    s.next += 1
    s.features[n] = f
    FeatureId(n)
end

"""
    features(s) -> Vector{Id{:feature}}
"""
features(s::Sketch) = FeatureId[FeatureId(n) for n in sort!(collect(keys(s.features)))]

"""
    delete!(s, id::Id{:feature})

Remove a derived feature and the features built from it.
"""
function Base.delete!(s::Sketch, id::FeatureId)
    haskey(s, id) || throw(KeyError(id))
    delete!(s.features, id.n)
    delete!(s.fexprs, id.n)
    _drop_features!(s, id)
    s
end

function _drop_features!(s::Sketch, id::Id)
    for n in collect(keys(s.features))
        haskey(s.features, n) && id in _sources(s.features[n]) && delete!(s, FeatureId(n))
    end
end

"""
    mirror(s, ids, axis) -> Id{:feature}

A live mirror image of entities and features in a line or segment. Unlike
[`mirror!`](@ref) it adds no geometry to the sketch; its [`geometry`](@ref) follows the
originals and the axis.
"""
mirror(s::Sketch, ids::AbstractVector{<:Id}, axis::LinearId) = _addfeature!(s, MirrorFeature(collect(Id, ids), axis))

"""
    linear_pattern(s, ids, (dx, dy), n) -> Id{:feature}

A live pattern of `n - 1` shifted copies of entities and features. The step and the count
may be expressions (see [`parameter!`](@ref)), as may the values of the other features.
"""
function linear_pattern(s::Sketch, ids::AbstractVector{<:Id}, step::Tuple{Any,Any}, n)
    f = LinearPatternFeature(collect(Id, ids), _fval(s, step[1], :length, "dx"), _fval(s, step[2], :length, "dy"), _fval(s, n, :count, "n"))
    _withexprs!(s, f, :dx => step[1], :dy => step[2], :n => n)
end

function _withexprs!(s::Sketch, f::Feature, pairs...)
    id = _addfeature!(s, _checkfeature(f))
    _fexprs!(s, id.n, pairs...)
    id
end

"""
    circular_pattern(s, ids, center::Id{:point}, n; angle = 2π) -> Id{:feature}

A live pattern of `n - 1` rotated copies around a point of the sketch.
"""
function circular_pattern(s::Sketch, ids::AbstractVector{<:Id}, center::PointId, n; angle = 2π)
    f = CircularPatternFeature(collect(Id, ids), center, _fval(s, n, :count, "n"), _fval(s, angle, :angle, "angle"))
    _withexprs!(s, f, :n => n, :angle => angle)
end

"""
    fillet(s, a, b; radius) -> Id{:feature}

A non-destructive fillet: its [`geometry`](@ref) is the two curves trimmed at the tangent
points and the fillet arc, computed from the current sketch without modifying it (see
[`fillet!`](@ref) for the editing version).
"""
function fillet(s::Sketch, a::Union{SegmentId,ArcId}, b::Union{SegmentId,ArcId}; radius)
    _corner(s, a, b, nothing)
    _withexprs!(s, FilletFeature(a, b, _fval(s, radius, :length, "radius")), :radius => radius)
end

"""
    chamfer(s, a, b; distance, distance2 = distance) -> Id{:feature}

A non-destructive chamfer of the corner between two segments.
"""
function chamfer(s::Sketch, a::SegmentId, b::SegmentId; distance, distance2 = distance)
    _corner(s, a, b, nothing)
    _withexprs!(s, ChamferFeature(a, b, _fval(s, distance, :length, "distance"), _fval(s, distance2, :length, "distance")),
                :d1 => distance, :d2 => distance2)
end

# --- evaluation ------------------------------------------------------------------------

function _shapes(s::Sketch, id::Id, inputs)
    id isa FeatureId && return inputs[id]
    id isa Union{SegmentId,CircleId,ArcId} ? Shape[shape(s, id)] : Shape[]
end
_shapes(s::Sketch, ids::AbstractVector, inputs) = reduce(vcat, (_shapes(s, id, inputs) for id in ids); init = Shape[])

function _evaluate(s::Sketch, f::MirrorFeature, inputs)
    L = pga(s, f.axis)
    m(q) = Tuple(PGA.coordinates(PGA.reflect(PGA.Point(q...), L)))
    Shape[_transform(sh, m, -1) for sh in _shapes(s, f.sources, inputs)]
end

function _evaluate(s::Sketch, f::LinearPatternFeature, inputs)
    src = _shapes(s, f.sources, inputs)
    M = PGA.translation(f.dx, f.dy)
    Shape[_transform(sh, q -> Tuple(PGA.coordinates((M^k)(PGA.Point(q...)))), 1) for k in 1:f.n-1 for sh in src]
end

function _evaluate(s::Sketch, f::CircularPatternFeature, inputs)
    src = _shapes(s, f.sources, inputs)
    M = PGA.rotation(pga(s, f.center), _pattern_step(f.angle, f.n))
    Shape[_transform(sh, q -> Tuple(PGA.coordinates((M^k)(PGA.Point(q...)))), 1) for k in 1:f.n-1 for sh in src]
end

# the part of a segment or arc that remains when the corner end (k) moves to t
_trimmed(s::Sketch, id::SegmentId, k, t) = (e = endpoints(s, id); k == 1 ? SegmentShape(t, _xy(s, e[2])) : SegmentShape(_xy(s, e[1]), t))
function _trimmed(s::Sketch, id::ArcId, k, t)
    sh = shape(s, id)
    φ = _param(s, id, t)
    k == 2 && return ArcShape(sh.center, sh.radius, sh.start, sign(sh.sweep) * φ)
    ArcShape(sh.center, sh.radius, atan(t[2] - sh.center[2], t[1] - sh.center[1]), sh.sweep - sign(sh.sweep) * φ)
end

function _evaluate(s::Sketch, f::FilletFeature, inputs)
    P, ia, ib = _corner(s, f.a, f.b, nothing)
    m, ta, tb, _ = _fillet_geometry(s, f.a, f.b, f.radius, P)
    u, v = ta .- m, tb .- m
    Shape[_trimmed(s, f.a, ia, ta), ArcShape(m, f.radius, atan(u[2], u[1]), atan(_wedge(u, v), _dot(u, v))), _trimmed(s, f.b, ib, tb)]
end

function _evaluate(s::Sketch, f::ChamferFeature, inputs)
    P, ia, ib = _corner(s, f.a, f.b, nothing)
    ta, tb = _chamfer_points(s, f.a, f.b, f.d1, f.d2, P, ia, ib)
    Shape[_trimmed(s, f.a, ia, ta), SegmentShape(ta, tb), _trimmed(s, f.b, ib, tb)]
end

# The feature graph: a placed element "x" holding the parameter vector and one
# constructed element per feature, depending on "x" and on the features it uses. It is
# rebuilt when the sketch structure changes and updated (recomputing in dependency order)
# when the parameters change. Features that cannot be evaluated become `Undefined`.
function _graph!(s::Sketch)
    key = hash((s.entities, s.features))
    if s.cache === nothing || s.cache[1] != key
        C = Construction(; on_error = :undefine)
        place!(C, "x", copy(s.x))
        for n in sort!(collect(keys(s.features)))
            f = s.features[n]
            fs = FeatureId[d for d in _sources(f) if d isa FeatureId]
            rule = (x, ins...) -> _evaluate(s, f, Dict{Id,Vector{Shape}}(zip(fs, ins)))
            construct!(C, "f$n", rule, "x", ("f$(d.n)" for d in fs)...)
        end
        s.cache = (key, C)
    elseif s.cache[2]["x"] != s.x
        modify!(s.cache[2], "x", copy(s.x))
    end
    s.cache[2]
end

"""
    geometry(s, id::Id{:feature}) -> Vector{Shape} or nothing

The current geometry of a derived feature, or `nothing` if it cannot be computed for the
current sketch (e.g. a fillet radius that no longer fits).
"""
function geometry(s::Sketch, id::FeatureId)
    haskey(s, id) || throw(KeyError(id))
    v = _graph!(s)["f$(id.n)"]
    v isa Constructions.Undefined ? nothing : v
end
