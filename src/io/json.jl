# JSON document format.

const FORMAT_VERSION = 1

function _entitydict(s::Sketch, n::Int, e::PointEntity)
    x, y = _xy(s, PointId(n))
    Dict{String,Any}("id" => n, "type" => "point", "x" => x, "y" => y)
end
_entitydict(s::Sketch, n::Int, e::LineEntity) = Dict{String,Any}("id" => n, "type" => "line", "point" => e.p.n, "angle" => s.x[e.θ])
_entitydict(s::Sketch, n::Int, e::SegmentEntity) = Dict{String,Any}("id" => n, "type" => "segment", "start" => e.p1.n, "end" => e.p2.n)
_entitydict(s::Sketch, n::Int, e::CircleEntity) = Dict{String,Any}("id" => n, "type" => "circle", "center" => e.c.n, "radius" => s.x[e.r])
_entitydict(s::Sketch, n::Int, e::ArcEntity) =
    Dict{String,Any}("id" => n, "type" => "arc", "center" => e.c.n, "start" => e.a.n, "end" => e.b.n, "ccw" => e.ccw)

"""
    todict(s::Sketch) -> Dict

The sketch as a JSON-compatible dictionary. Lengths are plain numbers in the sketch unit
(stored under `"unit"`) and angles are in radians.
"""
function todict(s::Sketch)
    ents = Dict{String,Any}[]
    for n in sort!(collect(keys(s.entities)))
        e = s.entities[n]
        d = _entitydict(s, n, e)
        e.construction && (d["construction"] = true)
        push!(ents, d)
    end
    cons = Dict{String,Any}[]
    for n in sort!(collect(keys(s.constraints)))
        c = s.constraints[n]
        d = Dict{String,Any}("id" => n, "type" => string(nameof(typeof(c))))
        for f in fieldnames(typeof(c))
            v = getfield(c, f)
            d[string(f)] = v isa Id ? v.n : v
        end
        _dimfields!(d, s, n)
        push!(cons, d)
    end
    feats = Dict{String,Any}[]
    for n in sort!(collect(keys(s.features)))
        f = s.features[n]
        d = Dict{String,Any}("id" => n, "type" => string(nameof(typeof(f))))
        for name in fieldnames(typeof(f))
            v = getfield(f, name)
            d[string(name)] = v isa Id ? v.n : v isa AbstractVector{<:Id} ? [i.n for i in v] : v
        end
        haskey(s.fexprs, n) && (d["expr"] = copy(s.fexprs[n]))
        push!(feats, d)
    end
    Dict{String,Any}("format" => "Sketch2D", "version" => FORMAT_VERSION, "unit" => string(s.unit), "next" => s.next, "entities" => ents,
                     "constraints" => cons, "features" => feats,
                     "placements" => Dict{String,Any}(string(n) => copy(p) for (n, p) in s.placements),
                     "parameters" => Any[Dict{String,Any}("name" => p.name, "kind" => string(p.kind), "expr" => p.expr) for p in s.parameters],
                     "configurations" => Any[Dict{String,Any}("name" => c, "values" => copy(v)) for (c, v) in s.configurations],
                     (isempty(s.globals) ? () : ("globals" => Dict{String,Any}(k => v for (k, v) in s.globals),))...)
end

# the extras of a dimension, as stored in documents and shown to front ends
function _dimfields!(d::AbstractDict, s::Sketch, n::Int)
    m = get(s.dims, n, nothing)
    m === nothing && return d
    isempty(m.name) || (d["name"] = m.name)
    isempty(m.expr) || (d["expr"] = m.expr)
    m.reference && (d["reference"] = true)
    d
end

function _readdim!(s::Sketch, n::Int, d::AbstractDict)
    name, expr, ref = string(get(d, "name", "")), string(get(d, "expr", "")), Bool(get(d, "reference", false))
    (isempty(name) && isempty(expr) && !ref) && return
    _isdim(s.constraints[n]) || throw(ArgumentError("constraint $n is not a dimension"))
    isempty(name) || name == "d$n" || _checkname(s, name)
    isempty(expr) || _parse(s, expr)
    _setdim!(s, n, _Dim(name == "d$n" ? "" : name, ref ? "" : expr, ref))
end

const _CONSTRAINT_TYPES = Dict{String,DataType}(
    string(nameof(T)) => (T isa UnionAll ? T{Float64} : T) for T in (Coincident, PointOn, Midpoint, Horizontal, Vertical,
        Parallel, Perpendicular, Collinear, Angle, Tangent, Concentric, Equal, Symmetry, Distance, HorizontalDistance,
        VerticalDistance, Radius, Diameter, Fix))

# a field of a constraint or feature specification; optional fields may be omitted
function _field(d::AbstractDict, f::Symbol, FT)
    haskey(d, string(f)) && return d[string(f)]
    Nothing <: FT && return nothing
    FT <: AbstractVector && return Any[]
    FT == Int && return 0
    throw(ArgumentError("$(get(d, "type", "specification")) needs the field \"$f\""))
end

const _FEATURE_TYPES = Dict{String,DataType}(string(nameof(T)) => T for T in (MirrorFeature, LinearPatternFeature,
    CircularPatternFeature, FilletFeature, ChamferFeature, OffsetFeature))

function _resolve(s::Sketch, n::Integer, owner)
    e = get(s.entities, Int(n), nothing)
    e !== nothing && return _id(Int(n), e)
    haskey(s.features, Int(n)) && return FeatureId(Int(n))
    throw(ArgumentError("$owner refers to missing id $n"))
end

# A feature from its specification, and the expressions of its values: given as strings
# in place of numbers, or stored under "expr" (with the numbers) in documents.
function _feature(s::Sketch, d::AbstractDict)
    T = get(_FEATURE_TYPES, d["type"]) do
        throw(ArgumentError("unknown feature type $(d["type"])"))
    end
    exprs = Pair{Symbol,Any}[Symbol(k) => string(v) for (k, v) in get(d, "expr", Dict())]
    foreach(((k, _),) -> _fkind(T, k) === nothing && throw(ArgumentError("$(nameof(T)) has no value \"$k\"")), exprs)
    args = map(fieldnames(T)) do f
        FT = fieldtype(T, f)
        v = _field(d, f, FT)
        if v isa AbstractString && _fkind(T, f) !== nothing
            push!(exprs, f => v)
            _fval(s, v, _fkind(T, f), string(f))
        elseif FT <: AbstractVector{Id}
            Id[_resolve(s, i, strip("feature $(get(d, "id", ""))")) for i in v]
        elseif typeintersect(FT, Id) !== Union{}
            _resolve(s, v, strip("feature $(get(d, "id", ""))"))
        else
            FT === Symbol ? Symbol(v) : FT(v)
        end
    end
    _checkfeature(T(args...)), exprs
end

function _constraint(s::Sketch, d::AbstractDict)
    T = get(_CONSTRAINT_TYPES, d["type"]) do
        throw(ArgumentError("unknown constraint type $(d["type"])"))
    end
    args = map(fieldnames(T)) do f
        FT = fieldtype(T, f)
        # the value of a reference dimension is measured
        v = FT == Float64 && !haskey(d, string(f)) && get(d, "reference", false) == true ? 0.0 : _field(d, f, FT)
        if v isa Integer && typeintersect(FT, Id) !== Union{}
            e = get(s.entities, Int(v), nothing)
            e === nothing && throw(ArgumentError(join(("constraint", get(d, "id", "")), " ") |> strip |> x -> "$x refers to missing entity $v"))
            _id(Int(v), e)
        elseif v isa AbstractVector
            Float64.(v)
        elseif v isa Real && FT == Float64
            Float64(v)
        else
            v
        end
    end
    # expressions (strings) as values, see constrain!
    any(a -> a isa AbstractString, args) ? T.name.wrapper(args...) : T(args...)
end

"""
    fromdict(d) -> Sketch

Rebuild a sketch from [`todict`](@ref) output (e.g. parsed JSON). Entity ids are preserved.
"""
function fromdict(d::AbstractDict)
    get(d, "format", nothing) == "Sketch2D" || throw(ArgumentError("not a Sketch2D document"))
    v = d["version"]
    v <= FORMAT_VERSION || throw(ArgumentError("document version $v is newer than supported version $FORMAT_VERSION"))
    s = Sketch(; unit = _parse_unit(d["unit"]))
    maxid = 0
    # points first: edits such as fillets make older entities refer to newer points
    for ed in sort(d["entities"]; by = e -> (e["type"] != "point", e["id"]))
        n = Int(ed["id"])
        haskey(s.entities, n) && throw(ArgumentError("duplicate entity id $n"))
        c = Bool(get(ed, "construction", false))
        t = ed["type"]
        P(k) = (p = PointId(Int(ed[k])); haskey(s, p) || throw(ArgumentError("entity $n refers to missing point $(p.n)")); p)
        s.entities[n] = if t == "point"
            PointEntity(_param!(s, Float64(ed["x"]), Float64(ed["y"])), c)
        elseif t == "line"
            LineEntity(P("point"), _param!(s, Float64(ed["angle"])), c)
        elseif t == "segment"
            SegmentEntity(P("start"), P("end"), c)
        elseif t == "circle"
            CircleEntity(P("center"), _param!(s, Float64(ed["radius"])), c)
        elseif t == "arc"
            ArcEntity(P("center"), P("start"), P("end"), Bool(ed["ccw"]), c)
        else
            throw(ArgumentError("unknown entity type $t"))
        end
        maxid = max(maxid, n)
    end
    for cd in sort(get(d, "constraints", Any[]); by = c -> c["id"])
        n = Int(cd["id"])
        (haskey(s.entities, n) || haskey(s.constraints, n)) && throw(ArgumentError("duplicate id $n"))
        s.constraints[n] = _validate(s, _constraint(s, cd))
        _readdim!(s, n, cd)
        maxid = max(maxid, n)
    end
    for pd in get(d, "parameters", Any[])
        name, kind = string(pd["name"]), Symbol(get(pd, "kind", "length"))
        _checkname(s, name)
        kind in _KINDS || throw(ArgumentError("unknown parameter kind $kind"))
        push!(s.parameters, Parameter(name, kind, string(pd["expr"])))
        _parse(s, pd["expr"])
    end
    for cd in get(d, "configurations", Any[])
        push!(s.configurations, string(cd["name"]) => Dict{String,String}(string(k) => string(v) for (k, v) in cd["values"]))
    end
    for fd in sort(get(d, "features", Any[]); by = f -> f["id"])
        n = Int(fd["id"])
        (haskey(s.entities, n) || haskey(s.constraints, n) || haskey(s.features, n)) && throw(ArgumentError("duplicate id $n"))
        f, exprs = _feature(s, fd)
        foreach(src -> haskey(s, src) || throw(ArgumentError("feature $n refers to missing $src")), _sources(f))
        s.features[n] = f
        _fexprs!(s, n, exprs...)
        maxid = max(maxid, n)
    end
    for (k, p) in get(d, "placements", Dict{String,Any}())
        haskey(s.constraints, parse(Int, k)) || throw(ArgumentError("placement for missing constraint $k"))
        s.placements[parse(Int, k)] = Dict{String,Float64}(string(a) => Float64(b) for (a, b) in p)
    end
    s.next = max(maxid + 1, Int(get(d, "next", 0)))
    s.globals = Dict{String,Float64}(string(k) => Float64(v) for (k, v) in get(d, "globals", Dict{String,Any}()))
    _recompute!(s)
    s
end

"""
    write_json(io_or_path, s::Sketch)
"""
write_json(io::IO, s::Sketch) = (JSON.json(io, todict(s); pretty = true); nothing)
write_json(path::AbstractString, s::Sketch) = open(io -> write_json(io, s), path, "w")

"""
    read_json(io_or_path) -> Sketch
"""
read_json(io::IO) = fromdict(JSON.parse(read(io, String); dicttype = Dict{String,Any}))
read_json(path::AbstractString) = open(read_json, path)
