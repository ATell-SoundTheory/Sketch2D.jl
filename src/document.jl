# Sketch document: parameter vector, entities and stable ids.

"""
    Id{K}

Stable handle of a sketch entity of kind `K` (`:point`, `:line`, `:segment`, `:circle` or
`:arc`). Ids are never reused within a sketch and survive JSON round trips.
"""
struct Id{K}
    n::Int
end

const PointId = Id{:point}
const LineId = Id{:line}
const SegmentId = Id{:segment}
const CircleId = Id{:circle}
const ArcId = Id{:arc}
const LinearId = Union{LineId,SegmentId}
const RoundId = Union{CircleId,ArcId}
const CurveId = Union{LineId,SegmentId,CircleId,ArcId}

kind(::Id{K}) where {K} = K
Base.show(io::IO, id::Id{K}) where {K} = print(io, K, '#', id.n)

abstract type Entity end
abstract type Constraint end
abstract type Feature end

const ConstraintId = Id{:constraint}
const FeatureId = Id{:feature}

# Each entity stores the indices of its parameters in the sketch's parameter vector and
# the ids of the entities it is built from.
struct PointEntity <: Entity
    i::Int                      # x = x[i], y = x[i+1]
    construction::Bool
end
struct LineEntity <: Entity
    p::PointId
    θ::Int                      # direction angle in radians
    construction::Bool
end
struct SegmentEntity <: Entity
    p1::PointId
    p2::PointId
    construction::Bool
end
struct CircleEntity <: Entity
    c::PointId
    r::Int                      # radius
    construction::Bool
end
struct ArcEntity <: Entity
    c::PointId
    a::PointId                  # start point; the radius is |a - c|
    b::PointId                  # end point
    ccw::Bool
    construction::Bool
end

_kind(::PointEntity) = :point
_kind(::LineEntity) = :line
_kind(::SegmentEntity) = :segment
_kind(::CircleEntity) = :circle
_kind(::ArcEntity) = :arc

_refs(::PointEntity) = PointId[]
_refs(e::LineEntity) = [e.p]
_refs(e::SegmentEntity) = [e.p1, e.p2]
_refs(e::CircleEntity) = [e.c]
_refs(e::ArcEntity) = [e.c, e.a, e.b]

_setconstruction(e::PointEntity, f) = PointEntity(e.i, f)
_setconstruction(e::LineEntity, f) = LineEntity(e.p, e.θ, f)
_setconstruction(e::SegmentEntity, f) = SegmentEntity(e.p1, e.p2, f)
_setconstruction(e::CircleEntity, f) = CircleEntity(e.c, e.r, f)
_setconstruction(e::ArcEntity, f) = ArcEntity(e.c, e.a, e.b, e.ccw, f)

# A named value that dimensions can refer to; see parameter!.
struct Parameter
    name::String
    kind::Symbol                # :length, :angle or :number
    expr::String
end

# Optional extras of a dimension: a custom name (default "d<id>"), the expression that
# drives its value, and whether it only measures the geometry (reference dimension).
struct _Dim
    name::String
    expr::String
    reference::Bool
end
_Dim() = _Dim("", "", false)
_isdefault(d::_Dim) = isempty(d.name) && isempty(d.expr) && !d.reference

"""
    Sketch(; unit = u"mm")

An empty parametric sketch whose lengths are stored in `unit`.

All functions taking lengths accept `Unitful` lengths or plain numbers, which are
interpreted in the sketch unit; angles may be given as `Unitful` angles (`30u"°"`) or as
plain numbers in radians. Measurements are returned as `Unitful` quantities.
"""
mutable struct Sketch{U<:Unitful.Units}
    unit::U
    x::Vector{Float64}
    entities::Dict{Int,Entity}
    constraints::Dict{Int,Constraint}
    features::Dict{Int,Feature}
    placements::Dict{Int,Dict{String,Float64}}  # where dimensions are drawn, see placement!
    parameters::Vector{Parameter}               # see parameter!
    dims::Dict{Int,_Dim}                        # names, expressions, reference flags
    fexprs::Dict{Int,Dict{String,String}}       # expressions of feature values
    configurations::Vector{Pair{String,Dict{String,String}}}  # named sets of parameter values
    globals::Dict{String,Float64}               # values from a host application, see globals!
    next::Int
    cache::Any                  # evaluated feature graph, see features.jl
    function Sketch(; unit::Unitful.Units = u"mm")
        dimension(unit) == dimension(u"m") || throw(ArgumentError("sketch unit must be a length unit, got $unit"))
        new{typeof(unit)}(unit, Float64[], Dict{Int,Entity}(), Dict{Int,Constraint}(), Dict{Int,Feature}(), Dict{Int,Dict{String,Float64}}(), Parameter[], Dict{Int,_Dim}(), Dict{Int,Dict{String,String}}(), Pair{String,Dict{String,String}}[], Dict{String,Float64}(), 1, nothing)
    end
end

function Base.copy(s::Sketch)
    t = Sketch(; unit = s.unit)
    t.x, t.entities, t.constraints, t.features, t.next = copy(s.x), copy(s.entities), copy(s.constraints), copy(s.features), s.next
    t.placements = Dict(k => copy(v) for (k, v) in s.placements)
    t.parameters, t.dims, t.fexprs, t.configurations = copy(s.parameters), copy(s.dims), copy(s.fexprs), copy(s.configurations)
    t.globals = copy(s.globals)
    t
end

function Base.show(io::IO, s::Sketch)
    counts = Dict{Symbol,Int}()
    for e in values(s.entities)
        counts[_kind(e)] = get(counts, _kind(e), 0) + 1
    end
    isempty(s.constraints) || (counts[:constraint] = length(s.constraints))
    isempty(s.features) || (counts[:feature] = length(s.features))
    parts = ["$(counts[k]) $(k)$(counts[k] == 1 ? "" : "s")" for k in (:point, :line, :segment, :circle, :arc, :constraint, :feature) if haskey(counts, k)]
    print(io, "Sketch(", s.unit, isempty(parts) ? "" : ": " * join(parts, ", "), ")")
end

# --- units ---------------------------------------------------------------------------

const _LENGTH_UNITS = Dict{String,Unitful.Units}("mm" => u"mm", "cm" => u"cm", "dm" => u"dm", "m" => u"m",
    "km" => u"km", "μm" => u"μm", "µm" => u"μm", "nm" => u"nm", "inch" => u"inch", "ft" => u"ft",
    "yd" => u"yd", "mi" => u"mi", "mil" => u"mil")

# parse a length unit name; common ones without `uparse`, which evaluates code
_parse_unit(str::AbstractString) = get(() -> Unitful.uparse(str), _LENGTH_UNITS, str)

_len(s::Sketch, v::Real) = Float64(v)
_len(s::Sketch, v::Unitful.Quantity) = Float64(ustrip(s.unit, v))
_ang(v::Real) = Float64(v)
_ang(v::Unitful.Quantity) = Float64(ustrip(u"rad", v))
_qlen(s::Sketch, v::Real) = (v + zero(v)) * s.unit  # avoid -0.0
_qang(v::Real) = v * u"rad"

# --- lookup --------------------------------------------------------------------------

function Base.getindex(s::Sketch, id::Id{K}) where {K}
    e = get(s.entities, id.n, nothing)
    (e === nothing || _kind(e) != K) && throw(KeyError(id))
    e
end
Base.haskey(s::Sketch, id::Id{K}) where {K} = (e = get(s.entities, id.n, nothing); e !== nothing && _kind(e) == K)

_id(n::Int, e::Entity) = Id{_kind(e)}(n)

"""
    entities(s::Sketch; kind = nothing)

The ids of all entities in creation order, optionally only those of one `kind`.
"""
function entities(s::Sketch; kind::Union{Nothing,Symbol} = nothing)
    ids = Id[_id(n, s.entities[n]) for n in sort!(collect(keys(s.entities)))]
    kind === nothing ? ids : filter(i -> Sketch2D.kind(i) == kind, ids)
end

"""
    dependents(s::Sketch, id)

Ids of the entities that are built from `id`.
"""
dependents(s::Sketch, id::Id) = Id[_id(n, e) for (n, e) in sort!(collect(s.entities); by = first) if id in _refs(e)]

isconstruction(s::Sketch, id::Id) = s[id].construction

"""
    construction!(s, id, flag = true)

Mark an entity as construction (helper) geometry. Construction geometry takes part in
constraints but not in profiles and exports.
"""
construction!(s::Sketch, id::Id, flag::Bool = true) = (s.entities[id.n] = _setconstruction(s[id], flag); id)

function _push!(s::Sketch, e::Entity)
    for r in _refs(e)
        haskey(s, r) || throw(KeyError(r))
    end
    n = s.next
    s.next += 1
    s.entities[n] = e
    _id(n, e)
end

function _param!(s::Sketch, vals::Float64...)
    i = length(s.x) + 1
    append!(s.x, vals)
    i
end

"""
    delete!(s::Sketch, id; cascade = false)

Remove an entity together with the constraints that refer to it. Throws an
`ArgumentError` if other entities are built from it, unless `cascade = true`, which
removes those as well.
"""
function Base.delete!(s::Sketch, id::Id; cascade::Bool = false)
    haskey(s, id) || throw(KeyError(id))
    deps = dependents(s, id)
    if !isempty(deps)
        cascade || throw(ArgumentError("$id is used by $(join(deps, ", ")); use cascade = true"))
        foreach(d -> haskey(s, d) && delete!(s, d; cascade = true), deps)
    end
    delete!(s.entities, id.n)
    foreach(n -> _drop_constraint!(s, n), [n for (n, c) in s.constraints if id in _constrained(c)])
    _drop_features!(s, id)
    s
end

# --- creation ------------------------------------------------------------------------

"""
    point!(s, x, y; construction = false) -> Id{:point}
"""
point!(s::Sketch, x, y; construction::Bool = false) =
    _push!(s, PointEntity(_param!(s, _len(s, x), _len(s, y)), construction))

_point!(s::Sketch, p::PointId; construction = false) = p
_point!(s::Sketch, p::Tuple{Any,Any}; construction = false) = point!(s, p...; construction)

"""
    line!(s, p, θ; construction = true) -> Id{:line}

An infinite line through the point `p` (an id or an `(x, y)` tuple) with direction angle
`θ`. Lines are construction geometry by default.
"""
line!(s::Sketch, p, θ; construction::Bool = true) =
    _push!(s, LineEntity(_point!(s, p; construction), _param!(s, _ang(θ)), construction))

"""
    segment!(s, p, q; construction = false) -> Id{:segment}

The directed segment from `p` to `q`, given as point ids or `(x, y)` tuples.
"""
segment!(s::Sketch, p, q; construction::Bool = false) =
    _push!(s, SegmentEntity(_point!(s, p; construction), _point!(s, q; construction), construction))

"""
    circle!(s, c, r; construction = false) -> Id{:circle}

A circle with center `c` (a point id or `(x, y)` tuple) and radius `r`, oriented
counterclockwise.
"""
function circle!(s::Sketch, c, r; construction::Bool = false)
    r = _len(s, r)
    r > 0 || throw(ArgumentError("radius must be positive"))
    _push!(s, CircleEntity(_point!(s, c; construction = true), _param!(s, r), construction))
end

"""
    arc!(s, c, a, b; ccw = true, construction = false) -> Id{:arc}
    arc!(s, c, r, θ1, θ2; ccw = true, construction = false) -> Id{:arc}

A circular arc around the center `c` from the point `a` to the point `b`, counterclockwise
if `ccw`. The radius is the distance from `c` to `a`; the end point `b` is expected to lie
on the same circle (the constraint solver enforces this). The second form creates the end
points from a radius and two angles.
"""
function arc!(s::Sketch, c, a, b; ccw::Bool = true, construction::Bool = false)
    _push!(s, ArcEntity(_point!(s, c; construction = true), _point!(s, a; construction), _point!(s, b; construction), ccw, construction))
end
function arc!(s::Sketch, c, r, θ1, θ2; ccw::Bool = true, construction::Bool = false)
    c = _point!(s, c; construction = true)
    cx, cy = _xy(s, c)
    r, θ1, θ2 = _len(s, r), _ang(θ1), _ang(θ2)
    a = point!(s, cx + r * cos(θ1), cy + r * sin(θ1); construction)
    b = point!(s, cx + r * cos(θ2), cy + r * sin(θ2); construction)
    arc!(s, c, a, b; ccw, construction)
end

# --- raw parameter access (generic in the element type for automatic differentiation) --

_xy(x::AbstractVector, s::Sketch, p::PointId) = (i = s[p].i; (x[i], x[i+1]))
_xy(s::Sketch, p::PointId) = _xy(s.x, s, p)

function _set!(s::Sketch, p::PointId, x::Real, y::Real)
    i = s[p].i
    s.x[i], s.x[i+1] = x, y
end

# --- measurements and editing --------------------------------------------------------

"""
    coordinates(s, p::Id{:point}) -> (x, y)
"""
coordinates(s::Sketch, p::PointId) = _qlen.(Ref(s), _xy(s, p))

"""
    move!(s, p::Id{:point}, x, y)
"""
move!(s::Sketch, p::PointId, x, y) = (_set!(s, p, _len(s, x), _len(s, y)); p)

center(s::Sketch, c::RoundId) = s[c].c
radius(s::Sketch, c::RoundId) = _qlen(s, _radius(s.x, s, c))
_radius(x::AbstractVector, s::Sketch, c::CircleId) = x[s[c].r]
function _radius(x::AbstractVector, s::Sketch, c::ArcId)
    e = s[c]
    (cx, cy), (ax, ay) = _xy(x, s, e.c), _xy(x, s, e.a)
    hypot(ax - cx, ay - cy)
end

"""
    radius!(s, c::Id{:circle}, r)
"""
function radius!(s::Sketch, c::CircleId, r)
    r = _len(s, r)
    r > 0 || throw(ArgumentError("radius must be positive"))
    s.x[s[c].r] = r
    c
end

"""
    endpoints(s, id) -> (p, q)

Start and end point ids of a segment or arc.
"""
endpoints(s::Sketch, id::SegmentId) = (e = s[id]; (e.p1, e.p2))
endpoints(s::Sketch, id::ArcId) = (e = s[id]; (e.a, e.b))

"""
    point(s, line::Id{:line})

The point id a line passes through.
"""
point(s::Sketch, l::LineId) = s[l].p

_angle(x::AbstractVector, s::Sketch, l::LineId) = x[s[l].θ]
function _angle(x::AbstractVector, s::Sketch, l::SegmentId)
    (px, py), (qx, qy) = _xy(x, s, s[l].p1), _xy(x, s, s[l].p2)
    atan(qy - py, qx - px)
end

"""
    angle(s, l) -> θ

Direction angle of a line or segment.
"""
Base.angle(s::Sketch, l::LinearId) = _qang(_angle(s.x, s, l))

"""
    angle!(s, l::Id{:line}, θ)
"""
angle!(s::Sketch, l::LineId, θ) = (s.x[s[l].θ] = _ang(θ); l)

"""
    direction(s, l) -> (dx, dy)

Unit direction vector of a line or segment (dimensionless).
"""
direction(s::Sketch, l::LinearId) = (θ = _angle(s.x, s, l); (cos(θ), sin(θ)))

# Signed sweep angle from start to end: in (0, 2π] for ccw arcs and [-2π, 0) for cw arcs.
function _sweep(x::AbstractVector, s::Sketch, id::ArcId)
    e = s[id]
    (cx, cy), (ax, ay), (bx, by) = _xy(x, s, e.c), _xy(x, s, e.a), _xy(x, s, e.b)
    θa, θb = atan(ay - cy, ax - cx), atan(by - cy, bx - cx)
    δ = mod(e.ccw ? θb - θa : θa - θb, 2π)
    δ = iszero(δ) ? oftype(δ, 2π) : δ
    e.ccw ? δ : -δ
end

"""
    sweep(s, a::Id{:arc}) -> angle

Signed sweep angle of an arc, positive for counterclockwise arcs.
"""
sweep(s::Sketch, a::ArcId) = _qang(_sweep(s.x, s, a))

"""
    length(s, id)

Length of a segment, arc or circle.
"""
function Base.length(s::Sketch, id::SegmentId)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    _qlen(s, hypot(qx - px, qy - py))
end
Base.length(s::Sketch, id::CircleId) = 2π * radius(s, id)
Base.length(s::Sketch, id::ArcId) = abs(_sweep(s.x, s, id)) * radius(s, id)

"""
    midpoint(s, id) -> (x, y)

Midpoint of a segment or arc (on the arc).
"""
function midpoint(s::Sketch, id::SegmentId)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    _qlen.(Ref(s), ((px + qx) / 2, (py + qy) / 2))
end
function midpoint(s::Sketch, id::ArcId)
    e = s[id]
    (cx, cy), (ax, ay) = _xy(s, e.c), _xy(s, e.a)
    θ = atan(ay - cy, ax - cx) + _sweep(s.x, s, id) / 2
    r = _radius(s.x, s, id)
    _qlen.(Ref(s), (cx + r * cos(θ), cy + r * sin(θ)))
end
