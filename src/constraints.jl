# Geometric constraints and their residuals.
#
# Every constraint contributes a few residual equations r(x) = 0 in the parameter vector x.
# Residuals are generic in the element type of x so that ForwardDiff can differentiate
# them; lengths are in the sketch unit and angular residuals are dimensionless.

Base.getindex(s::Sketch, id::ConstraintId) = get(() -> throw(KeyError(id)), s.constraints, id.n)
Base.haskey(s::Sketch, id::ConstraintId) = haskey(s.constraints, id.n)

"""
    Coincident(p, q)

The points `p` and `q` coincide.
"""
struct Coincident <: Constraint
    a::PointId
    b::PointId
end

"""
    PointOn(p, curve)

The point `p` lies on the carrier of `curve` (the infinite line of a segment, the full
circle of an arc).
"""
struct PointOn <: Constraint
    p::PointId
    c::CurveId
end

"""
    Midpoint(p, segment)

The point `p` is the midpoint of `segment`.
"""
struct Midpoint <: Constraint
    p::PointId
    l::SegmentId
end

"""
    Horizontal(l)
    Horizontal(p, q)

A line or segment is horizontal, or two points have the same `y` coordinate.
"""
struct Horizontal <: Constraint
    a::Union{LinearId,PointId}
    b::Union{PointId,Nothing}
end
Horizontal(l::LinearId) = Horizontal(l, nothing)

"""
    Vertical(l)
    Vertical(p, q)

A line or segment is vertical, or two points have the same `x` coordinate.
"""
struct Vertical <: Constraint
    a::Union{LinearId,PointId}
    b::Union{PointId,Nothing}
end
Vertical(l::LinearId) = Vertical(l, nothing)

"""
    Parallel(a, b)

Two lines or segments are parallel (in either direction).
"""
struct Parallel <: Constraint
    a::LinearId
    b::LinearId
end

"""
    Perpendicular(a, b)
"""
struct Perpendicular <: Constraint
    a::LinearId
    b::LinearId
end

"""
    Collinear(a, b)

Two lines or segments lie on the same line.
"""
struct Collinear <: Constraint
    a::LinearId
    b::LinearId
end

"""
    Angle(a, b, θ)
    Angle(p, v, q, θ)

The signed angle from the direction of `a` to the direction of `b` is `θ`
(counterclockwise positive), or the angle at the vertex `v` from `p` to `q`.

The residual is `2 tan(δ/2)` for the deviation `δ`: the ratio of the bivector and scalar
parts of the rotor taking the rotated first direction to the second one. Unlike
`sin δ`, it vanishes only at `δ = 0`, so the solver cannot land on the opposite
direction `θ + π`.
"""
struct Angle{T} <: Constraint
    a::Union{LinearId,PointId}
    v::Union{PointId,Nothing}
    b::Union{LinearId,PointId}
    angle::T
end
Angle(a::LinearId, b::LinearId, θ) = Angle(a, nothing, b, θ)
Angle(p::PointId, v::PointId, q::PointId, θ) = Angle{typeof(θ)}(p, v, q, θ)

"""
    Tangent(a, b; sense = :auto, at = nothing)

Two curves (lines, segments, circles, arcs; not two linear ones) are tangent: the Lie
inner product of their oriented cycles in LSG2D vanishes. Segments are oriented from start
to end, circles counterclockwise and arcs according to their direction. With
`sense = :same` the orientations must agree at the contact point, with `:opposite` the
second curve is flipped. This single condition covers a circle on either side of a line
as well as internal and external tangency of circles. The default `:auto` picks the
sense closest to the current geometry when the constraint is added.

Curves that touch at a known point (a shared end point, as between a fillet arc and its
segments, or a point `at` that other constraints keep on both curves) are tangent there
when the radius is perpendicular to the line, or the two centers are collinear with the
point. This first-order condition is used instead of the Lie product, whose gradient
vanishes at such a contact.
"""
struct Tangent <: Constraint
    a::CurveId
    b::CurveId
    sense::Int                  # +1 same, -1 opposite, 0 not yet resolved
    at::Union{PointId,Nothing}
    function Tangent(a::CurveId, b::CurveId, sense::Integer, at::Union{PointId,Nothing} = nothing)
        a isa LinearId && b isa LinearId && throw(ArgumentError("two lines cannot be tangent; use Collinear"))
        sense in (-1, 0, 1) || throw(ArgumentError("sense must be -1, 0 or 1"))
        new(a, b, sense, at)
    end
end
function Tangent(a::CurveId, b::CurveId; sense::Symbol = :auto, at::Union{PointId,Nothing} = nothing)
    sense in (:auto, :same, :opposite) || throw(ArgumentError("sense must be :auto, :same or :opposite"))
    Tangent(a, b, sense == :same ? 1 : sense == :opposite ? -1 : 0, at)
end

"""
    Concentric(a, b)

Two circles or arcs share their center.
"""
struct Concentric <: Constraint
    a::RoundId
    b::RoundId
end

"""
    Equal(a, b)

Two segments have equal length, or two circles/arcs have equal radius.
"""
struct Equal <: Constraint
    a::Union{SegmentId,RoundId}
    b::Union{SegmentId,RoundId}
    function Equal(a, b)
        (a isa SegmentId) == (b isa SegmentId) || throw(ArgumentError("Equal needs two segments or two circles/arcs"))
        new(a, b)
    end
end

"""
    Symmetry(p, q, axis)

The points `p` and `q` are mirror images in the line or segment `axis` (a PGA2D
reflection).
"""
struct Symmetry <: Constraint
    p::PointId
    q::PointId
    axis::LinearId
end

"""
    Distance(p, q, d)
    Distance(p, l, d)
    Distance(segment, d)

Distance between two points, from a point to (the carrier of) a line or segment, or the
length of a segment.
"""
struct Distance{T} <: Constraint
    a::Union{PointId,SegmentId}
    b::Union{PointId,LinearId,Nothing}
    d::T
end
Distance(l::SegmentId, d) = Distance(l, nothing, d)

"""
    HorizontalDistance(p, q, d)

`x(q) - x(p) = d`.
"""
struct HorizontalDistance{T} <: Constraint
    a::PointId
    b::PointId
    d::T
end

"""
    VerticalDistance(p, q, d)

`y(q) - y(p) = d`.
"""
struct VerticalDistance{T} <: Constraint
    a::PointId
    b::PointId
    d::T
end

"""
    Radius(c, r)
"""
struct Radius{T} <: Constraint
    c::RoundId
    r::T
end

"""
    Diameter(c, d)
"""
struct Diameter{T} <: Constraint
    c::RoundId
    d::T
end

"""
    Fix(id)

Fix all parameters of an entity (and of the points it is built from) at their current
values.
"""
struct Fix <: Constraint
    e::Id
    values::Vector{Float64}
end
Fix(e::Id) = Fix(e, Float64[])

# Implicit constraint of every arc: the end point lies on the circle through the start.
struct ArcRadius <: Constraint
    a::ArcId
end

# --- entity references and parameters --------------------------------------------------

_constrained(c::Constraint) = Id[getfield(c, f) for f in fieldnames(typeof(c)) if getfield(c, f) isa Id]

_params(s::Sketch, id::PointId) = (i = s[id].i; [i, i + 1])
_params(s::Sketch, id::LineId) = [_params(s, s[id].p); s[id].θ]
_params(s::Sketch, id::SegmentId) = [_params(s, s[id].p1); _params(s, s[id].p2)]
_params(s::Sketch, id::CircleId) = [_params(s, s[id].c); s[id].r]
_params(s::Sketch, id::ArcId) = [_params(s, s[id].c); _params(s, s[id].a); _params(s, s[id].b)]
_params(s::Sketch, c::Constraint) = unique!(reduce(vcat, (_params(s, e) for e in _constrained(c)); init = Int[]))

# --- value normalization (units → sketch numbers) -------------------------------------

_positive(v, what) = (v > 0 || throw(ArgumentError("$what must be positive")); v)
_nonneg(v, what) = (v >= 0 || throw(ArgumentError("$what must be non-negative")); v)

_normalize(s::Sketch, c::Constraint) = c
_normalize(s::Sketch, c::Angle) = Angle{Float64}(c.a, c.v, c.b, _ang(c.angle))
_normalize(s::Sketch, c::Distance) = Distance{Float64}(c.a, c.b, _nonneg(_len(s, c.d), "distance"))
_normalize(s::Sketch, c::HorizontalDistance) = HorizontalDistance{Float64}(c.a, c.b, _len(s, c.d))
_normalize(s::Sketch, c::VerticalDistance) = VerticalDistance{Float64}(c.a, c.b, _len(s, c.d))
_normalize(s::Sketch, c::Radius) = Radius{Float64}(c.c, _positive(_len(s, c.r), "radius"))
_normalize(s::Sketch, c::Diameter) = Diameter{Float64}(c.c, _positive(_len(s, c.d), "diameter"))
_normalize(s::Sketch, c::Fix) = isempty(c.values) ? Fix(c.e, s.x[_params(s, c.e)]) : c
function _normalize(s::Sketch, c::Tangent)
    c.sense != 0 && return c
    same, opp = Tangent(c.a, c.b, 1, c.at), Tangent(c.a, c.b, -1, c.at)
    abs(_res(s.x, s, same)[1]) <= abs(_res(s.x, s, opp)[1]) ? same : opp
end

function _validate(s::Sketch, c::Constraint)
    for e in _constrained(c)
        haskey(s, e) || throw(KeyError(e))
    end
    c isa Horizontal && c.a isa PointId && !(c.b isa PointId) && throw(ArgumentError("Horizontal needs a line or two points"))
    c isa Vertical && c.a isa PointId && !(c.b isa PointId) && throw(ArgumentError("Vertical needs a line or two points"))
    c isa Angle && ((c.v === nothing) != (c.a isa LinearId && c.b isa LinearId)) && throw(ArgumentError("Angle needs two lines or three points"))
    c isa Distance && c.a isa SegmentId && c.b !== nothing && throw(ArgumentError("Distance(segment, d) takes no second entity"))
    c isa Distance && c.a isa PointId && c.b === nothing && throw(ArgumentError("Distance needs a second entity"))
    c
end

"""
    constrain!(s, c::Constraint...) -> Id{:constraint} or Vector
    constrain!(s, c::Constraint; reference = false, name = nothing)

Add constraints to the sketch. Dimensions may be `Unitful` quantities, plain numbers in
the sketch unit (angles in radians) or expressions (strings, see [`parameter!`](@ref)),
which keep the dimension up to date with the names they refer to. The sketch is not
solved automatically; call [`solve!`](@ref).

A `reference` dimension does not constrain the sketch: it measures the geometry, and its
value is updated by every solve (its given value is ignored). A dimension can be given a
`name` for use in expressions; otherwise it is called `d<id>`, e.g. `d12`.
"""
function constrain!(s::Sketch, c::Constraint; reference::Bool = false, name::Union{Nothing,AbstractString} = nothing)
    _validate(s, c)
    (reference || name !== nothing) && !_isdim(c) && throw(ArgumentError("only dimensions can be references or have names"))
    n = s.next
    expr = _isdim(c) && _value(c) isa AbstractString ? String(_value(c)) : ""
    reference && (expr = "")
    _transaction(s) do
        if reference
            c = _withvalue(c, _isangle(c) ? 0.0 : 1.0)
            c = _withvalue(c, _measure(s.x, s, _normalize(s, c)))
        elseif !isempty(expr)
            c = _withvalue(c, _evaluate(s, expr, _dimkind(c), "d$n"))
            _ispure(expr) && (expr = "")
        end
        c = _normalize(s, c)
        s.next += 1
        s.constraints[n] = c
        name === nothing || name == "d$n" || _checkname(s, name)
        d = _Dim(name === nothing || name == "d$n" ? "" : String(name), expr, reference)
        _isdefault(d) || (s.dims[n] = d)
    end
    ConstraintId(n)
end
constrain!(s::Sketch, cs::Constraint...) = ConstraintId[constrain!(s, c) for c in cs]

"""
    constraints(s; on = nothing)

Ids of all constraints, or of those referring to the entity `on`.
"""
function constraints(s::Sketch; on::Union{Nothing,Id} = nothing)
    ids = ConstraintId[ConstraintId(n) for n in sort!(collect(keys(s.constraints)))]
    on === nothing ? ids : filter(i -> on in _constrained(s[i]), ids)
end

function Base.delete!(s::Sketch, id::ConstraintId)
    haskey(s, id) || throw(KeyError(id))
    _drop_constraint!(s, id.n)
    s
end

# Remove a constraint with its placement and extras; expressions that refer to it by name
# keep its last value instead.
function _drop_constraint!(s::Sketch, n::Int)
    c = s.constraints[n]
    _isdim(c) && _freeze!(s, _dimname(s, n), _literal(s, _value(c), _dimkind(c)))
    delete!(s.constraints, n)
    delete!(s.placements, n)
    delete!(s.dims, n)
    nothing
end

"""
    placement!(s, id::Id{:constraint}, p) -> id
    placement(s, id::Id{:constraint}) -> Dict{String,Float64}

Where a dimension is drawn, for front ends: a dictionary of numbers such as `"offset"`
(distance of a linear dimension from its geometry, in the sketch unit), `"angle"` (direction
of a radius leader, in radians) or `"radius"` (of an angle arc). Placements are saved with
the sketch and removed with their constraint; an empty placement restores the default.
"""
function placement!(s::Sketch, id::ConstraintId, p::AbstractDict)
    haskey(s, id) || throw(KeyError(id))
    vals = Dict{String,Float64}(string(k) => Float64(v) for (k, v) in p)
    all(isfinite, values(vals)) || throw(ArgumentError("placement values must be finite"))
    isempty(vals) ? delete!(s.placements, id.n) : (s.placements[id.n] = vals)
    id
end
placement(s::Sketch, id::ConstraintId) = (haskey(s, id) || throw(KeyError(id)); copy(get(s.placements, id.n, Dict{String,Float64}())))

const _Dimension = Union{Distance,HorizontalDistance,VerticalDistance,Radius,Diameter,Angle}
_isdim(c::Constraint) = c isa _Dimension
_isangle(c::Constraint) = c isa Angle
_dimkind(c::Constraint) = _isangle(c) ? :angle : :length

_value(c::Union{Distance,HorizontalDistance,VerticalDistance,Diameter}) = c.d
_value(c::Radius) = c.r
_value(c::Angle) = c.angle

_withvalue(c::Angle, v) = Angle(c.a, c.v, c.b, v)
_withvalue(c::Radius, v) = Radius(c.c, v)
_withvalue(c::Diameter, v) = Diameter(c.c, v)
_withvalue(c::Union{Distance,HorizontalDistance,VerticalDistance}, v) = typeof(c).name.wrapper(c.a, c.b, v)
_withvalue(c::Constraint, v) = throw(ArgumentError("$(nameof(typeof(c))) has no value"))

"""
    value(s, id::Id{:constraint})

The dimension of a dimensional constraint (distance, radius, diameter or angle).
"""
value(s::Sketch, id::ConstraintId) = (c = s[id]; c isa Angle ? _qang(c.angle) : _qlen(s, _value(c)))

"""
    value!(s, id::Id{:constraint}, v)

Change the dimension of a dimensional constraint to a number, quantity or expression
(see [`parameter!`](@ref)); call [`solve!`](@ref) afterwards. Dimensions that refer to
this one follow. Reference dimensions cannot be set.
"""
function value!(s::Sketch, id::ConstraintId, v)
    c = s[id]
    _isdim(c) || throw(ArgumentError("$(nameof(typeof(c))) has no value"))
    d = get(s.dims, id.n, _Dim())
    d.reference && throw(ArgumentError("$(_dimname(s, id.n)) is measured from the sketch and cannot be set"))
    expr = v isa AbstractString ? String(v) : ""
    _transaction(s) do
        if isempty(expr)
            s.constraints[id.n] = _normalize(s, _withvalue(c, v))
        else
            s.constraints[id.n] = _normalize(s, _withvalue(c, _evaluate(s, expr, _dimkind(c), _dimname(s, id.n))))
            _ispure(expr) && (expr = "")
        end
        _setdim!(s, id.n, _Dim(d.name, expr, false))
        _recompute!(s)
    end
    id
end

# --- generic geometry on the parameter vector --------------------------------------------

function _vec(x, s::Sketch, l::LinearId)
    if l isa LineId
        θ = x[s[l].θ]
        return (cos(θ), sin(θ))
    end
    (px, py), (qx, qy) = _xy(x, s, s[l].p1), _xy(x, s, s[l].p2)
    (qx - px, qy - py)
end
_unit((a, b)) = (n = sqrt(a^2 + b^2); (a / n, b / n))
_dir(x, s::Sketch, l::LinearId) = _unit(_vec(x, s, l))
_anchor(x, s::Sketch, l::LinearId) = _xy(x, s, _anchor(s, l))
_wedge(a, b) = a[1] * b[2] - a[2] * b[1]
_dot(a, b) = a[1] * b[1] + a[2] * b[2]

_center(x, s::Sketch, c::RoundId) = _xy(x, s, s[c].c)
_signedradius(x, s::Sketch, c::CircleId) = _radius(x, s, c)
_signedradius(x, s::Sketch, c::ArcId) = (s[c].ccw ? 1 : -1) * _radius(x, s, c)

function _cycle(x, s::Sketch, l::LinearId)
    (px, py), (dx, dy) = _anchor(x, s, l), _dir(x, s, l)
    LSG.Line(-dy, dx, -dy * px + dx * py)
end
_cycle(x, s::Sketch, c::RoundId) = LSG.Circle(_center(x, s, c)..., _signedradius(x, s, c))
_lie(a, b) = CliffordAlgebras.scalar(LSG.multivector(a) ⋅ LSG.multivector(b))

function _pgaline(x, s::Sketch, l::LinearId)
    (px, py), (dx, dy) = _anchor(x, s, l), _dir(x, s, l)
    PGA.Point(px, py) ∨ PGA.Point(px + dx, py + dy)
end

function _signed_distance(x, s::Sketch, p::PointId, l::LinearId)
    q, a, d = _xy(x, s, p), _anchor(x, s, l), _dir(x, s, l)
    _wedge(d, (q[1] - a[1], q[2] - a[2]))
end

# --- residuals -------------------------------------------------------------------------

_nres(::Constraint) = 1
_nres(::Union{Coincident,Midpoint,Collinear,Concentric,Symmetry}) = 2
_nres(c::Fix) = length(c.values)

function _res(x, s::Sketch, c::Coincident)
    (ax, ay), (bx, by) = _xy(x, s, c.a), _xy(x, s, c.b)
    (bx - ax, by - ay)
end

_res(x, s::Sketch, c::PointOn) = _pointon(x, s, c.p, c.c)
_pointon(x, s, p, l::LinearId) = (_signed_distance(x, s, p, l),)
function _pointon(x, s, p, c::RoundId)
    q, m = _xy(x, s, p), _center(x, s, c)
    (hypot(q[1] - m[1], q[2] - m[2]) - _radius(x, s, c),)
end

function _res(x, s::Sketch, c::Midpoint)
    (px, py), (ax, ay), (bx, by) = _xy(x, s, c.p), _xy(x, s, s[c.l].p1), _xy(x, s, s[c.l].p2)
    ((ax + bx) / 2 - px, (ay + by) / 2 - py)
end

_hv(x, s, a::LinearId, ::Nothing, k) = (a isa LineId ? _dir(x, s, a)[k] : _vec(x, s, a)[k],)
_hv(x, s, a::PointId, b::PointId, k) = (_xy(x, s, b)[k] - _xy(x, s, a)[k],)
_res(x, s::Sketch, c::Horizontal) = _hv(x, s, c.a, c.b, 2)
_res(x, s::Sketch, c::Vertical) = _hv(x, s, c.a, c.b, 1)

_res(x, s::Sketch, c::Parallel) = (_wedge(_dir(x, s, c.a), _dir(x, s, c.b)),)
_res(x, s::Sketch, c::Perpendicular) = (_dot(_dir(x, s, c.a), _dir(x, s, c.b)),)
_res(x, s::Sketch, c::Collinear) = (_wedge(_dir(x, s, c.a), _dir(x, s, c.b)), _signed_distance(x, s, _anchor(s, c.b), c.a))

function _res(x, s::Sketch, c::Angle)
    d1, d2 = if c.v === nothing
        _dir(x, s, c.a), _dir(x, s, c.b)
    else
        v, p, q = _xy(x, s, c.v), _xy(x, s, c.a), _xy(x, s, c.b)
        _unit((p[1] - v[1], p[2] - v[2])), _unit((q[1] - v[1], q[2] - v[2]))
    end
    sθ, cθ = sincos(c.angle)
    e = (cθ * d1[1] - sθ * d1[2], sθ * d1[1] + cθ * d1[2])
    # rotor from e to d2: (1 + e·d2) + (e∧d2) I; residual = bivector / scalar part · 2
    (2 * _wedge(e, d2) / max(1 + _dot(e, d2), 1e-9),)
end

_ends(s::Sketch, id::Union{SegmentId,ArcId}) = endpoints(s, id)
_ends(s::Sketch, ::Union{LineId,CircleId}) = ()
function _shared_end(s::Sketch, a, b)
    for p in _ends(s, a)
        p in _ends(s, b) && return p
    end
    nothing
end

function _res(x, s::Sketch, c::Tangent)
    # Curves joined at a shared end point: the Lie product has a vanishing gradient at
    # such a contact (distance and radius change together to first order), so use the
    # equivalent first-order condition instead: the radius is perpendicular to the line,
    # or both centers are collinear with the contact point.
    P = c.at === nothing ? _shared_end(s, c.a, c.b) : c.at
    if P !== nothing
        p = _xy(x, s, P)
        if c.a isa LinearId || c.b isa LinearId
            l, r = c.a isa LinearId ? (c.a, c.b) : (c.b, c.a)
            m = _center(x, s, r)
            return (_dot((p[1] - m[1], p[2] - m[2]), _dir(x, s, l)),)
        end
        m1, m2 = _center(x, s, c.a), _center(x, s, c.b)
        u, v = (p[1] - m1[1], p[2] - m1[2]), (p[1] - m2[1], p[2] - m2[2])
        return (_wedge(u, v) / (hypot(v...) + 1e-12),)
    end
    σ = c.sense == 0 ? 1 : c.sense
    a, b = c.a isa LinearId ? (c.a, c.b) : (c.b, c.a)
    A, B = _cycle(x, s, a), _cycle(x, s, b)
    B = σ < 0 ? LSG.flip(B) : B
    a isa LinearId && return (_lie(A, B),)          # signed distance minus signed radius
    # -2 A·B = d² - Δ² for the center distance d and signed radius difference Δ;
    # divide by d + |Δ| to obtain a residual in length units (d - |Δ|)
    m1, m2 = _center(x, s, a), _center(x, s, b)
    d = hypot(m1[1] - m2[1], m1[2] - m2[2])
    Δ = _signedradius(x, s, a) - σ * _signedradius(x, s, b)
    (-2 * _lie(A, B) / (d + abs(Δ) + 1e-12),)
end

function _res(x, s::Sketch, c::Concentric)
    (ax, ay), (bx, by) = _center(x, s, c.a), _center(x, s, c.b)
    (bx - ax, by - ay)
end

function _res(x, s::Sketch, c::Equal)
    c.a isa SegmentId && return (hypot(_vec(x, s, c.a)...) - hypot(_vec(x, s, c.b)...),)
    (_radius(x, s, c.a) - _radius(x, s, c.b),)
end

function _res(x, s::Sketch, c::Symmetry)
    r = PGA.coordinates(PGA.reflect(PGA.Point(_xy(x, s, c.p)...), _pgaline(x, s, c.axis)))
    q = _xy(x, s, c.q)
    (r[1] - q[1], r[2] - q[2])
end

function _res(x, s::Sketch, c::Distance)
    c.a isa SegmentId && return (hypot(_vec(x, s, c.a)...) - c.d,)
    c.b isa PointId && return (hypot((_xy(x, s, c.b) .- _xy(x, s, c.a))...) - c.d,)
    (abs(_signed_distance(x, s, c.a, c.b)) - c.d,)
end
_res(x, s::Sketch, c::HorizontalDistance) = (_xy(x, s, c.b)[1] - _xy(x, s, c.a)[1] - c.d,)
_res(x, s::Sketch, c::VerticalDistance) = (_xy(x, s, c.b)[2] - _xy(x, s, c.a)[2] - c.d,)
_res(x, s::Sketch, c::Radius) = (_radius(x, s, c.c) - c.r,)
_res(x, s::Sketch, c::Diameter) = (2 * _radius(x, s, c.c) - c.d,)
_res(x, s::Sketch, c::Fix) = Tuple(x[i] - v for (i, v) in zip(_params(s, c.e), c.values))

function _res(x, s::Sketch, c::ArcRadius)
    e = s[c.a]
    m, a, b = _xy(x, s, e.c), _xy(x, s, e.a), _xy(x, s, e.b)
    (hypot(b[1] - m[1], b[2] - m[2]) - hypot(a[1] - m[1], a[2] - m[2]),)
end

"""
    residual(s, id::Id{:constraint}) -> Vector{Float64}

Current residuals of a constraint (zero when satisfied).
"""
residual(s::Sketch, id::ConstraintId) = collect(Float64, _res(s.x, s, s[id]))
