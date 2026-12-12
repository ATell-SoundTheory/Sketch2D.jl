# DXF export (R12 ASCII: LINE, CIRCLE and ARC entities).

const _DXF_UNITS = Dict("inch" => 1, "ft" => 2, "mi" => 3, "mm" => 4, "cm" => 5, "m" => 6, "km" => 7,
                        "μm" => 13, "µm" => 13, "nm" => 12, "dm" => 14)

_dxfnum(v::Real) = string(round(Float64(v); sigdigits = 15))

function _dxf(io, code, value)
    println(io, code)
    println(io, value isa Integer ? string(value) : value isa Real ? _dxfnum(value) : value)
end

function _dxfshape(io, sh::SegmentShape, layer)
    _dxf(io, 0, "LINE"); _dxf(io, 8, layer)
    _dxf(io, 10, sh.a[1]); _dxf(io, 20, sh.a[2]); _dxf(io, 30, 0.0)
    _dxf(io, 11, sh.b[1]); _dxf(io, 21, sh.b[2]); _dxf(io, 31, 0.0)
end
function _dxfshape(io, sh::CircleShape, layer)
    _dxf(io, 0, "CIRCLE"); _dxf(io, 8, layer)
    _dxf(io, 10, sh.center[1]); _dxf(io, 20, sh.center[2]); _dxf(io, 30, 0.0); _dxf(io, 40, sh.radius)
end
function _dxfshape(io, sh::ArcShape, layer)
    abs(sh.sweep) >= 2π - 1e-12 && return _dxfshape(io, CircleShape(sh.center, sh.radius), layer)
    # DXF arcs run counterclockwise from the start to the end angle (in degrees)
    a, b = sh.sweep > 0 ? (sh.start, sh.start + sh.sweep) : (sh.start + sh.sweep, sh.start)
    _dxf(io, 0, "ARC"); _dxf(io, 8, layer)
    _dxf(io, 10, sh.center[1]); _dxf(io, 20, sh.center[2]); _dxf(io, 30, 0.0); _dxf(io, 40, sh.radius)
    _dxf(io, 50, mod(rad2deg(a), 360)); _dxf(io, 51, mod(rad2deg(b), 360))
end

"""
    write_dxf(io_or_path, s::Sketch; construction = false, features = true)

Write the sketch as an ASCII DXF (R12) drawing with `LINE`, `CIRCLE` and `ARC` entities
in the sketch unit, as accepted by CAD programs, laser cutters and CNC software.
Construction geometry (on layer `CONSTRUCTION`) is omitted unless `construction = true`;
the geometry of derived features goes to layer `FEATURES`. Infinite lines are not
exported.
"""
function write_dxf(io::IO, s::Sketch; construction::Bool = false, features::Bool = true)
    _dxf(io, 0, "SECTION"); _dxf(io, 2, "HEADER")
    _dxf(io, 9, "\$ACADVER"); _dxf(io, 1, "AC1009")
    u = get(_DXF_UNITS, string(s.unit), nothing)
    u === nothing || (_dxf(io, 9, "\$INSUNITS"); _dxf(io, 70, u))
    _dxf(io, 0, "ENDSEC")
    _dxf(io, 0, "SECTION"); _dxf(io, 2, "ENTITIES")
    for id in entities(s)
        id isa Union{SegmentId,ArcId,CircleId} || continue
        c = isconstruction(s, id)
        (c && !construction) && continue
        _dxfshape(io, shape(s, id), c ? "CONSTRUCTION" : "0")
    end
    if features
        for f in Sketch2D.features(s), sh in something(geometry(s, f), Shape[])
            _dxfshape(io, sh, "FEATURES")
        end
    end
    _dxf(io, 0, "ENDSEC")
    _dxf(io, 0, "EOF")
    nothing
end
write_dxf(path::AbstractString, s::Sketch; kwargs...) = open(io -> write_dxf(io, s; kwargs...), path, "w")
