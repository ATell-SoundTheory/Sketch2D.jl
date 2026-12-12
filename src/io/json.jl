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
    Dict{String,Any}("format" => "Sketch2D", "version" => FORMAT_VERSION, "unit" => string(s.unit), "entities" => ents)
end

"""
    fromdict(d) -> Sketch

Rebuild a sketch from [`todict`](@ref) output (e.g. parsed JSON). Entity ids are preserved.
"""
function fromdict(d::AbstractDict)
    get(d, "format", nothing) == "Sketch2D" || throw(ArgumentError("not a Sketch2D document"))
    v = d["version"]
    v <= FORMAT_VERSION || throw(ArgumentError("document version $v is newer than supported version $FORMAT_VERSION"))
    s = Sketch(; unit = Unitful.uparse(d["unit"]))
    maxid = 0
    for ed in sort(d["entities"]; by = e -> e["id"])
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
    s.next = maxid + 1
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
