# Conversion of sketch entities to geometric algebra objects, intersections and queries.

const PGA = CliffordGeometry.PGA2D
const CGA = CliffordGeometry.CGA2D
const LSG = CliffordGeometry.LSG2D

"""
    pga(s, id)

The entity as a `CliffordGeometry.PGA2D` object: a `Point` for points and a directed
`Line` for lines and segments.
"""
pga(s::Sketch, p::PointId) = PGA.Point(_xy(s, p)...)
function pga(s::Sketch, l::LinearId)
    (px, py), (dx, dy) = _xy(s, _anchor(s, l)), direction(s, l)
    PGA.Point(px, py) ∨ PGA.Point(px + dx, py + dy)
end

_anchor(s::Sketch, l::LineId) = s[l].p
_anchor(s::Sketch, l::SegmentId) = s[l].p1

"""
    cga(s, id)

The entity as a `CliffordGeometry.CGA2D` object: a `Point`, or a `Circle` (which is a
line for lines and segments). Arcs map to their full circle.
"""
cga(s::Sketch, p::PointId) = CGA.Point(_xy(s, p)...)
function cga(s::Sketch, l::LinearId)
    (px, py), (dx, dy) = _xy(s, _anchor(s, l)), direction(s, l)
    CGA.Line(-dy, dx, dy * px - dx * py)
end
cga(s::Sketch, c::RoundId) = CGA.Circle(CGA.Point(_xy(s, s[c].c)...), _radius(s.x, s, c))

"""
    cycle(s, id)

The entity as an oriented `CliffordGeometry.LSG2D.Cycle`. Lines and segments are oriented
along their direction, circles counterclockwise and arcs according to their orientation.
Two curves touching with matching orientation are tangent in the sense of Lie sphere
geometry (`LSG2D.istangent`).
"""
cycle(s::Sketch, p::PointId) = LSG.Point(_xy(s, p)...)
function cycle(s::Sketch, l::LinearId)
    (px, py), (dx, dy) = _xy(s, _anchor(s, l)), direction(s, l)
    LSG.Line(-dy, dx, -dy * px + dx * py)
end
cycle(s::Sketch, c::CircleId) = LSG.Circle(_xy(s, s[c].c)..., _radius(s.x, s, c))
cycle(s::Sketch, c::ArcId) = LSG.Circle(_xy(s, s[c].c)..., (s[c].ccw ? 1 : -1) * _radius(s.x, s, c))

# --- tolerances ----------------------------------------------------------------------

_tol(s::Sketch) = 1e-9 * max(1.0, maximum(abs, s.x; init = 0.0))

# --- point on curve ------------------------------------------------------------------

function _inarc(s::Sketch, id::ArcId, θ::Real, tol::Real)
    e = s[id]
    (cx, cy), (ax, ay) = _xy(s, e.c), _xy(s, e.a)
    θa = atan(ay - cy, ax - cx)
    sw = abs(_sweep(s.x, s, id))
    δ = mod(e.ccw ? θ - θa : θa - θ, 2π)
    δ <= sw + tol || δ >= 2π - tol
end

# Whether a point known to lie on the carrier of `id` lies within its extent.
_inextent(s::Sketch, ::Union{LineId,CircleId}, q, tol) = true
function _inextent(s::Sketch, id::SegmentId, q, tol)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    dx, dy = qx - px, qy - py
    L2 = dx^2 + dy^2
    t = ((q[1] - px) * dx + (q[2] - py) * dy) / L2
    -tol / sqrt(L2) <= t <= 1 + tol / sqrt(L2)
end
function _inextent(s::Sketch, id::ArcId, q, tol)
    cx, cy = _xy(s, s[id].c)
    _inarc(s, id, atan(q[2] - cy, q[1] - cx), tol / _radius(s.x, s, id))
end

# --- intersections -------------------------------------------------------------------

function _carrier_intersections(s::Sketch, a::LinearId, b::LinearId)
    m = meet(pga(s, a), pga(s, b))
    PGA.isideal(m) && return NTuple{2,Float64}[]
    [Tuple(PGA.coordinates(m))]
end

function _carrier_intersections(s::Sketch, a::CurveId, b::CurveId)
    A, B = cga(s, a), cga(s, b)
    pp = meet(A, B)
    tol = _tol(s)
    all(c -> abs(c) <= tol^2, CliffordAlgebras.coefficients(multivector(pp))) && return NTuple{2,Float64}[]
    if CGA.isimaginary(pp)
        # tangent contacts may come out slightly imaginary through rounding
        q = Tuple(CGA.coordinates(CGA.center(pp)))
        return all(c -> _oncarrier(s, c, q, sqrt(tol)), (a, b)) ? [q] : NTuple{2,Float64}[]
    end
    p1, p2 = CGA.points(pp)
    q1, q2 = Tuple(CGA.coordinates(p1)), Tuple(CGA.coordinates(p2))
    hypot((q1 .- q2)...) <= sqrt(tol) ? [(q1 .+ q2) ./ 2] : [q1, q2]
end

_oncarrier(s::Sketch, id::CurveId, q, tol) = abs(_carrier_distance(s, id, q)) <= tol
function _carrier_distance(s::Sketch, id::LinearId, q)
    (px, py), (dx, dy) = _xy(s, _anchor(s, id)), direction(s, id)
    dx * (q[2] - py) - dy * (q[1] - px)
end
function _carrier_distance(s::Sketch, id::RoundId, q)
    cx, cy = _xy(s, s[id].c)
    hypot(q[1] - cx, q[2] - cy) - _radius(s.x, s, id)
end

"""
    intersections(s, a, b) -> Vector{(x, y)}

The intersection points of two curves (lines, segments, circles or arcs), restricted to
the extent of segments and arcs. Lines and segments are intersected with the projective
meet of PGA2D, everything involving circles with the conformal meet of CGA2D, whose point
pair also detects tangency (one point) and misses (no points). Overlapping curves have no
isolated intersections and return an empty vector.
"""
intersections(s::Sketch, a::CurveId, b::CurveId) = [_qlen.(Ref(s), q) for q in _isects(s, a, b)]

# Intersections in sketch numbers; `extent_a = false` intersects the carrier of `a`.
function _isects(s::Sketch, a::CurveId, b::CurveId; extent_a::Bool = true)
    tol = sqrt(_tol(s))
    filter(q -> (!extent_a || _inextent(s, a, q, tol)) && _inextent(s, b, q, tol), _carrier_intersections(s, a, b))
end

# --- nearest points and hit testing ----------------------------------------------------

function _closest(s::Sketch, id::PointId, q)
    _xy(s, id)
end
function _closest(s::Sketch, id::LineId, q)
    (px, py), (dx, dy) = _xy(s, _anchor(s, id)), direction(s, id)
    t = (q[1] - px) * dx + (q[2] - py) * dy
    (px + t * dx, py + t * dy)
end
function _closest(s::Sketch, id::SegmentId, q)
    (px, py), (qx, qy) = _xy(s, s[id].p1), _xy(s, s[id].p2)
    dx, dy = qx - px, qy - py
    t = clamp(((q[1] - px) * dx + (q[2] - py) * dy) / (dx^2 + dy^2), 0, 1)
    (px + t * dx, py + t * dy)
end
function _closest(s::Sketch, id::RoundId, q)
    (cx, cy), r = _xy(s, s[id].c), _radius(s.x, s, id)
    d = hypot(q[1] - cx, q[2] - cy)
    u = iszero(d) ? (1.0, 0.0) : ((q[1] - cx) / d, (q[2] - cy) / d)
    p = (cx + r * u[1], cy + r * u[2])
    id isa CircleId && return p
    _inarc(s, id, atan(u[2], u[1]), 0.0) && return p
    a, b = _xy(s, s[id].a), _xy(s, s[id].b)
    hypot((a .- q)...) <= hypot((b .- q)...) ? a : b
end

_tuple(s::Sketch, q::Tuple{Any,Any}) = (_len(s, q[1]), _len(s, q[2]))

"""
    closest_point(s, id, (x, y)) -> (x, y)

The point of the entity closest to `(x, y)`.
"""
closest_point(s::Sketch, id::Id, q::Tuple{Any,Any}) = _qlen.(Ref(s), _closest(s, id, _tuple(s, q)))

"""
    distance(s, id, (x, y))

Distance from `(x, y)` to the entity.
"""
function distance(s::Sketch, id::Id, q::Tuple{Any,Any})
    q = _tuple(s, q)
    _qlen(s, hypot((_closest(s, id, q) .- q)...))
end

"""
    hit(s, (x, y); tolerance, construction = true) -> Union{Id, Nothing}

The entity nearest to `(x, y)` within `tolerance`, preferring points over curves, or
`nothing`. Useful for picking in interactive front ends.
"""
function hit(s::Sketch, q::Tuple{Any,Any}; tolerance, construction::Bool = true)
    q, tol = _tuple(s, q), _len(s, tolerance)
    best, bestd, bestpt = nothing, Inf, false
    for id in entities(s)
        !construction && isconstruction(s, id) && continue
        d = hypot((_closest(s, id, q) .- q)...)
        d <= tol || continue
        ispt = id isa PointId
        if (ispt && !bestpt) || (ispt == bestpt && d < bestd)
            best, bestd, bestpt = id, d, ispt
        end
    end
    best
end

# --- extents -------------------------------------------------------------------------

function _extent_points(s::Sketch, id::PointId)
    [_xy(s, id)]
end
_extent_points(s::Sketch, id::LineId) = NTuple{2,Float64}[]
_extent_points(s::Sketch, id::SegmentId) = [_xy(s, s[id].p1), _xy(s, s[id].p2)]
function _extent_points(s::Sketch, id::RoundId)
    (cx, cy), r = _xy(s, s[id].c), _radius(s.x, s, id)
    pts = [(cx + r * cos(θ), cy + r * sin(θ)) for θ in (0, π / 2, π, -π / 2) if id isa CircleId || _inarc(s, id, θ, 0.0)]
    id isa ArcId && append!(pts, [_xy(s, s[id].a), _xy(s, s[id].b)])
    pts
end

function _bbox(s::Sketch; construction::Bool = true)
    pts = NTuple{2,Float64}[]
    for id in entities(s)
        !construction && isconstruction(s, id) && continue
        append!(pts, _extent_points(s, id))
    end
    isempty(pts) && return nothing
    (minimum(first, pts), minimum(last, pts)), (maximum(first, pts), maximum(last, pts))
end

"""
    boundingbox(s; construction = true) -> ((xmin, ymin), (xmax, ymax)) or nothing

Bounding box of the finite geometry (infinite lines contribute only their points).
"""
function boundingbox(s::Sketch; construction::Bool = true)
    b = _bbox(s; construction)
    b === nothing ? nothing : (_qlen.(Ref(s), b[1]), _qlen.(Ref(s), b[2]))
end
