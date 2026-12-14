# Profiles (chains of segments and arcs) and regions with exact areas and centroids.

_reverse(sh::SegmentShape) = SegmentShape(sh.b, sh.a)
_reverse(sh::ArcShape) = ArcShape(sh.center, sh.radius, sh.start + sh.sweep, -sh.sweep)
_reverse(sh::CircleShape) = sh

_first(sh::Union{SegmentShape,ArcShape}) = endpoints(sh)[1]
_last(sh::Union{SegmentShape,ArcShape}) = endpoints(sh)[2]

"""
    Profile

A chain of [`Shape`](@ref)s joined end to end, oriented consistently, and either `closed`
or open. Lengths are in `unit`. See [`profiles`](@ref).
"""
struct Profile{U}
    shapes::Vector{Shape}
    closed::Bool
    unit::U
    tags::Vector{String}      # the source of each shape: an entity number, or "feature.k"
end
Profile{U}(shapes, closed, unit) where {U} = Profile{U}(shapes, closed, unit, fill("", length(shapes)))
Profile(shapes, closed, unit::U) where {U} = Profile{U}(shapes, closed, unit)

Base.show(io::IO, p::Profile) = print(io, p.closed ? "closed" : "open", " Profile(", length(p.shapes), " shapes)")

"""
    Region

A closed outer [`Profile`](@ref) with the closed profiles (holes) directly inside it.
"""
struct Region{U}
    outer::Profile{U}
    holes::Vector{Profile{U}}
end

Base.show(io::IO, r::Region) = print(io, "Region(", length(r.outer.shapes), " shapes, ", length(r.holes), " holes)")

function _all_shapes(s::Sketch; construction::Bool = false, features::Bool = true)
    shapes, tags = Shape[], String[]
    for id in entities(s)
        id isa Union{SegmentId,ArcId,CircleId} || continue
        !construction && isconstruction(s, id) && continue
        push!(shapes, shape(s, id))
        push!(tags, string(id.n))
    end
    if features
        for f in Sketch2D.features(s)
            g = something(geometry(s, f), Shape[])
            append!(shapes, g)
            append!(tags, ("$(f.n).$k" for k in eachindex(g)))
        end
    end
    shapes, tags
end

"""
    profiles(s; construction = false, features = true, tol) -> Vector{Profile}
    profiles(shapes, unit; tol) -> Vector{Profile}

Chain segments and arcs (of the sketch, optionally including construction geometry and
the geometry of derived features) into profiles by joining end points that coincide
within `tol`. Circles are closed profiles on their own. Chains stop at branch points where
more than two curves meet.
"""
function profiles(s::Sketch; construction::Bool = false, features::Bool = true, tol::Real = sqrt(_tol(s)))
    shapes, tags = _all_shapes(s; construction, features)
    profiles(shapes, s.unit; tol, tags)
end

function profiles(shapes::AbstractVector{<:Shape}, unit; tol::Real = 1e-7, tags = fill("", length(shapes)))
    out = Profile{typeof(unit)}[]
    open, otags = Shape[], String[]
    for (sh, tg) in zip(shapes, tags)
        sh isa CircleShape ? push!(out, Profile{typeof(unit)}(Shape[sh], true, unit, [tg])) : (push!(open, sh); push!(otags, tg))
    end
    # cluster end points into vertices
    verts = NTuple{2,Float64}[]
    vid(q) = (k = findfirst(v -> hypot((v .- q)...) <= tol, verts); k === nothing ? (push!(verts, q); length(verts)) : k)
    ends = [(vid(_first(sh)), vid(_last(sh))) for sh in open]
    incident = [Int[] for _ in verts]
    for (k, (a, b)) in enumerate(ends)
        push!(incident[a], k)
        b != a && push!(incident[b], k)
    end
    used = falses(length(open))
    # walk from vertex v along unused shapes as long as the chain does not branch
    function walk!(chain, ctags, v)
        while true
            length(incident[v]) == 2 || return v
            k = findfirst(i -> !used[i], incident[v])
            k === nothing && return v
            i = incident[v][k]
            used[i] = true
            a, b = ends[i]
            push!(chain, a == v ? open[i] : _reverse(open[i]))
            push!(ctags, otags[i])
            v = a == v ? b : a
        end
    end
    # open chains start at end points that are not degree two; the rest are cycles
    starts = [v for v in eachindex(verts) if length(incident[v]) != 2]
    for v in [starts; eachindex(verts)]
        for i in incident[v]
            used[i] && continue
            used[i] = true
            a, b = ends[i]
            chain = Shape[a == v ? open[i] : _reverse(open[i])]
            ctags = [otags[i]]
            w = walk!(chain, ctags, a == v ? b : a)
            push!(out, Profile{typeof(unit)}(chain, w == v && length(incident[v]) == 2, unit, ctags))
        end
    end
    out
end

# --- exact integrals over closed profiles (Green's theorem) ----------------------------
# ∬ dA = ½∮ x∧dx, ∬ x dA = ∮ x²/2 dy, ∬ y dA = -∮ y²/2 dx; segments and arcs exactly.

function _integrals(sh::SegmentShape)
    (x0, y0), (x1, y1) = sh.a, sh.b
    A = (x0 * y1 - x1 * y0) / 2
    Mx = (y1 - y0) * (x0^2 + x0 * x1 + x1^2) / 6
    My = -(x1 - x0) * (y0^2 + y0 * y1 + y1^2) / 6
    A, Mx, My
end

function _integrals(sh::Union{ArcShape,CircleShape})
    (cx, cy), r = sh.center, sh.radius
    θ0, φ = sh isa CircleShape ? (0.0, 2π) : (sh.start, sh.sweep)
    θ1 = θ0 + φ
    # area: ½ (r c∧(u1 - u0) + r² φ)
    A = (r * (cx * (sin(θ1) - sin(θ0)) - cy * (cos(θ1) - cos(θ0))) + r^2 * φ) / 2
    Fx(θ) = r / 2 * (cx^2 * sin(θ) + 2cx * r * (θ / 2 + sin(2θ) / 4) + r^2 * (sin(θ) - sin(θ)^3 / 3))
    Fy(θ) = r / 2 * (-cy^2 * cos(θ) + 2cy * r * (θ / 2 - sin(2θ) / 4) + r^2 * (-cos(θ) + cos(θ)^3 / 3))
    A, Fx(θ1) - Fx(θ0), Fy(θ1) - Fy(θ0)
end

function _moments(p::Profile)
    p.closed || throw(ArgumentError("the profile is not closed"))
    A = Mx = My = 0.0
    for sh in p.shapes
        a, mx, my = _integrals(sh)
        A, Mx, My = A + a, Mx + mx, My + my
    end
    A, Mx, My
end

"""
    area(p::Profile; signed = false)
    area(r::Region)

Exact enclosed area (positive for counterclockwise profiles when `signed`). For a region,
the outer area minus the holes.
"""
area(p::Profile; signed::Bool = false) = (A = _moments(p)[1]; (signed ? A : abs(A)) * p.unit^2)
area(r::Region) = area(r.outer) - sum((area(h) for h in r.holes); init = 0 * r.outer.unit^2)

"""
    centroid(p::Profile)
    centroid(r::Region)

Centroid of the enclosed area, as an `(x, y)` tuple.
"""
function centroid(p::Profile)
    A, Mx, My = _moments(p)
    (Mx / A, My / A) .* p.unit
end
function centroid(r::Region)
    A0, Mx0, My0 = _moments(r.outer)
    σ = sign(A0)
    A, Mx, My = abs(A0), σ * Mx0, σ * My0
    for h in r.holes
        a, mx, my = _moments(h)
        A, Mx, My = A - abs(a), Mx - sign(a) * mx, My - sign(a) * my
    end
    (Mx / A, My / A) .* r.outer.unit
end

_length(sh::SegmentShape) = hypot((sh.b .- sh.a)...)
_length(sh::ArcShape) = abs(sh.sweep) * sh.radius
_length(sh::CircleShape) = 2π * sh.radius

"""
    perimeter(p::Profile)
    perimeter(r::Region)

Length of a profile, or of a region's outer boundary and holes.
"""
perimeter(p::Profile) = sum(_length, p.shapes; init = 0.0) * p.unit
perimeter(r::Region) = perimeter(r.outer) + sum((perimeter(h) for h in r.holes); init = 0 * r.outer.unit)

# winding number of a closed profile around q, from signed crossings of the ray y = q_y,
# x > q_x (half-open rule at end points)
function _crossings(sh::SegmentShape, q)
    (x0, y0), (x1, y1) = sh.a, sh.b
    (y0 <= q[2]) == (y1 <= q[2]) && return 0
    x = x0 + (q[2] - y0) * (x1 - x0) / (y1 - y0)
    x > q[1] ? (y1 > y0 ? 1 : -1) : 0
end
function _crossings(sh::Union{ArcShape,CircleShape}, q)
    (cx, cy), r = sh.center, sh.radius
    θ0, φ = sh isa CircleShape ? (0.0, 2π) : (sh.start, sh.sweep)
    h = (q[2] - cy) / r
    abs(h) >= 1 && return 0
    n = 0
    for θ in (asin(h), π - asin(h))
        cx + r * cos(θ) > q[1] || continue
        δ = mod(sign(φ) * (θ - θ0), 2π)
        # half-open: count the start of the arc but not its end
        δ < abs(φ) || continue
        n += sign(φ) * cos(θ) > 0 ? 1 : -1
    end
    n
end

"""
    winding(p::Profile, (x, y)) -> Int

Winding number of a closed profile around a point.
"""
winding(p::Profile, q::Tuple{Any,Any}) = sum(sh -> _crossings(sh, _tupleunit(p.unit, q)), p.shapes; init = 0)
_tupleunit(u, q) = map(v -> v isa Unitful.Quantity ? Float64(ustrip(u, v)) : Float64(v), q)

"""
    in((x, y), p::Profile)
    in((x, y), r::Region)

Whether a point lies inside a closed profile, or inside a region but not in its holes.
"""
Base.in(q::Tuple{Any,Any}, p::Profile) = p.closed && winding(p, q) != 0
Base.in(q::Tuple{Any,Any}, r::Region) = q in r.outer && !any(h -> q in h, r.holes)

_inside(a::Profile, b::Profile) = _first_point(a) in b
_first_point(p::Profile) = (sh = p.shapes[1]; sh isa CircleShape ? (sh.center[1] + sh.radius, sh.center[2]) : _first(sh))

"""
    regions(s; kwargs...) -> Vector{Region}
    regions(profiles) -> Vector{Region}

Group the closed profiles into regions: every profile at even nesting depth is an outer
boundary, and the profiles directly inside it are its holes. Islands inside holes form
regions of their own.
"""
regions(s::Sketch; kwargs...) = regions(profiles(s; kwargs...))
function regions(ps::AbstractVector{<:Profile})
    closed = filter(p -> p.closed, ps)
    isempty(closed) && return Region[]
    areas = [abs(_moments(p)[1]) for p in closed]
    order = sortperm(areas; rev = true)
    # parent: the smallest profile containing it
    parent = zeros(Int, length(closed))
    for (k, i) in enumerate(order)
        for j in reverse(order[1:k-1])
            if _inside(closed[i], closed[j])
                parent[i] = j
                break
            end
        end
    end
    depth(i) = parent[i] == 0 ? 0 : 1 + depth(parent[i])
    U = typeof(closed[1].unit)
    [Region{U}(closed[i], [closed[j] for j in eachindex(closed) if parent[j] == i]) for i in order if iseven(depth(i))]
end
