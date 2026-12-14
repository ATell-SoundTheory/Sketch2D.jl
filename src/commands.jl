# Command interface for interactive front ends: an Editor executes JSON-style commands
# transactionally, keeps an undo history and reports what changed.

# --- JSON-compatible descriptions of the current state ------------------------------

_pt(q) = Any[q[1], q[2]]

function _shapeview(sh::SegmentShape)
    Dict{String,Any}("type" => "segment", "a" => _pt(sh.a), "b" => _pt(sh.b))
end
_shapeview(sh::ArcShape) = Dict{String,Any}("type" => "arc", "center" => _pt(sh.center), "radius" => sh.radius,
                                            "start" => sh.start, "sweep" => sh.sweep)
_shapeview(sh::CircleShape) = Dict{String,Any}("type" => "circle", "center" => _pt(sh.center), "radius" => sh.radius)

function _entityview(s::Sketch, id::Id)
    e = s[id]
    d = Dict{String,Any}("id" => id.n, "type" => string(kind(id)), "construction" => e.construction)
    if id isa PointId
        d["xy"] = _pt(_xy(s, id))
    elseif id isa LineId
        d["point"] = e.p.n
        d["xy"] = _pt(_xy(s, e.p))
        d["angle"] = s.x[e.θ]
    else
        id isa SegmentId && (d["start"] = e.p1.n; d["end"] = e.p2.n)
        id isa CircleId && (d["center"] = e.c.n)
        id isa ArcId && (d["center"] = e.c.n; d["start"] = e.a.n; d["end"] = e.b.n; d["ccw"] = e.ccw)
        d["shape"] = _shapeview(shape(s, id))
    end
    d
end

function _constraintview(s::Sketch, id::ConstraintId)
    c = s[id]
    d = Dict{String,Any}("id" => id.n, "type" => string(nameof(typeof(c))))
    haskey(s.placements, id.n) && (d["place"] = copy(s.placements[id.n]))
    for f in fieldnames(typeof(c))
        v = getfield(c, f)
        d[string(f)] = v isa Id ? v.n : v
    end
    _dimfields!(d, s, id.n)
    _isdim(c) && (d["name"] = _dimname(s, id.n))
    d
end

function _parameterviews(s::Sketch)
    env = _Env(s)
    map(s.parameters) do p
        d = Dict{String,Any}("name" => p.name, "kind" => string(p.kind), "expr" => p.expr)
        try
            d["value"] = _lookup(env, p.name).v
        catch err
            err isa ArgumentError || rethrow()
            d["error"] = err.msg
        end
        d
    end
end

function _featureview(s::Sketch, id::FeatureId)
    f = s[id]
    d = Dict{String,Any}("id" => id.n, "type" => string(nameof(typeof(f))))
    for name in fieldnames(typeof(f))
        v = getfield(f, name)
        d[string(name)] = v isa Id ? v.n : v isa AbstractVector{<:Id} ? [i.n for i in v] : v isa Symbol ? string(v) : v
    end
    haskey(s.fexprs, id.n) && (d["expr"] = copy(s.fexprs[id.n]))
    g = geometry(s, id)
    d["shapes"] = g === nothing ? nothing : [_shapeview(sh) for sh in g]
    d
end

"""
    state(s::Sketch; status = nothing) -> Dict

A JSON-compatible description of the current state for front ends: every entity with its
coordinates (and the shape of curves), every constraint (dimensions with their `"name"`,
and `"expr"` and `"reference"` where set), every feature with its current geometry, the
`"parameters"` (name, kind, expression and value, or an `"error"`), and optionally the constraint `status` of each entity (`"full"`, `"under"` or
`"over"`, see [`constrained_status`](@ref)).
"""
function state(s::Sketch; status::Union{Nothing,AbstractDict} = nothing)
    ents = Dict{String,Any}()
    for id in entities(s)
        d = _entityview(s, id)
        status === nothing || (d["status"] = string(get(status, id, :under)))
        ents[string(id.n)] = d
    end
    Dict{String,Any}("unit" => string(s.unit),
                     "parameters" => _parameterviews(s),
                     "globals" => Any[Dict{String,Any}("name" => k, "value" => s.globals[k]) for k in sort!(collect(keys(s.globals)))],
                     "configurations" => Any[Dict{String,Any}("name" => c, "values" => copy(v), "active" => _isactive(s, v))
                                             for (c, v) in s.configurations],
                     "entities" => ents,
                     "constraints" => Dict{String,Any}(string(c.n) => _constraintview(s, c) for c in constraints(s)),
                     "features" => Dict{String,Any}(string(f.n) => _featureview(s, f) for f in features(s)))
end

"""
    changes(old, new) -> Dict

What differs between two [`state`](@ref)s: for entities, constraints and features the
added or modified items (`"updated"`) and the ids of removed ones (`"removed"`).
"""
function changes(old::AbstractDict, new::AbstractDict)
    out = Dict{String,Any}()
    for key in ("entities", "constraints", "features")
        o, n = old[key], new[key]
        out[key] = Dict{String,Any}("updated" => Any[v for (k, v) in n if get(o, k, nothing) != v],
                                    "removed" => Any[parse(Int, k) for k in keys(o) if !haskey(n, k)])
    end
    old["unit"] == new["unit"] || (out["unit"] = new["unit"])
    get(old, "parameters", nothing) == new["parameters"] || (out["parameters"] = new["parameters"])
    get(old, "globals", nothing) == get(new, "globals", nothing) || (out["globals"] = get(new, "globals", Any[]))
    get(old, "configurations", nothing) == new["configurations"] || (out["configurations"] = new["configurations"])
    out
end

# --- the editor --------------------------------------------------------------------------

"""
    Editor(s = Sketch(); autosolve = true, history = 200)

An interactive editing session around a sketch, as used by front ends: [`execute!`](@ref)
runs commands (dictionaries as parsed from JSON) transactionally, solving after every
change if `autosolve`, and answers with the changes; [`undo!`](@ref) and
[`redo!`](@ref) step through up to `history` states.
"""
mutable struct Editor
    sketch::Sketch
    autosolve::Bool
    history::Int
    undo::Vector{Dict{String,Any}}
    redo::Vector{Dict{String,Any}}
    dragging::Bool
    last::Dict{String,Any}
    status::Dict{Id,Symbol}
    dof::Int
end

function Editor(s::Sketch = Sketch(); autosolve::Bool = true, history::Integer = 200)
    ed = Editor(s, autosolve, history, Dict{String,Any}[], Dict{String,Any}[], false, Dict{String,Any}(), Dict{Id,Symbol}(), 0)
    ed.status, ed.dof = _status_dof(s)
    ed.last = state(s; status = ed.status)
    ed
end

Base.show(io::IO, ed::Editor) = print(io, "Editor(", ed.sketch, ", ", length(ed.undo), " undo steps)")

_snapshot(s::Sketch) = todict(s)

# ids are never reused: the restored sketch continues counting from the newest state
function _restore!(ed::Editor, snap::AbstractDict)
    next, g = ed.sketch.next, ed.sketch.globals
    ed.sketch = fromdict(snap)
    ed.sketch.next = max(ed.sketch.next, next)
    # the host's values are current, not those of the snapshot
    if ed.sketch.globals != g
        try
            globals!(ed.sketch, g)
            ed.autosolve && solve!(ed.sketch)
        catch err
            err isa ArgumentError || rethrow()
        end
    end
    ed
end

_solveview(r::SolveResult) = Dict{String,Any}("status" => string(r.status), "dof" => r.dof, "residual" => r.residual,
                                              "redundant" => [c.n for c in r.redundant], "conflicting" => [c.n for c in r.conflicting])

# Report the changes since the last answer; `analyze` recomputes the constraint status.
function _respond(ed::Editor, result; solved = nothing, analyze::Bool = true)
    s = ed.sketch
    if analyze
        ed.status, ed.dof = _status_dof(s)
    else
        # keep the previous status for existing entities, e.g. while dragging
        filter!(((id, _),) -> haskey(s, id), ed.status)
    end
    new = state(s; status = ed.status)
    resp = Dict{String,Any}("ok" => true, "result" => result, "changes" => changes(ed.last, new),
                            "undo" => length(ed.undo), "redo" => length(ed.redo))
    analyze && (resp["dof"] = ed.dof)
    solved === nothing || (resp["solve"] = _solveview(solved))
    ed.last = new
    resp
end

_arg(d::AbstractDict, k) = haskey(d, k) ? d[k] : throw(ArgumentError("missing argument \"$k\""))
_num(v) = Float64(v)
_entity(s::Sketch, v) = _resolve(s, Int(v), "command")
_ids(s::Sketch, vs) = Id[_entity(s, v) for v in vs]
# a point given as an id or as [x, y]
_pointarg(s::Sketch, v) = v isa Integer ? _entity(s, v)::PointId : (_num(v[1]), _num(v[2]))
_xyarg(v) = (_num(v[1]), _num(v[2]))
_idjson(x) = x isa Id ? x.n : x isa Tuple || x isa AbstractVector ? Any[_idjson(y) for y in x] : x

# a number, or an expression (string)
_numexpr(v) = v isa AbstractString ? String(v) : _num(v)

# set_value: a dimension (optionally renamed with "name") or a value ("field") of a feature
function _setvalue!(s::Sketch, a)
    n, v = Int(_arg(a, "id")), _numexpr(_arg(a, "value"))
    haskey(s.features, n) && return value!(s, FeatureId(n), Symbol(_arg(a, "field")), v)
    id = ConstraintId(n)
    haskey(a, "name") && rename!(s, dimname(s, id), string(a["name"]))
    value!(s, id, v)
end

const _COMMANDS = Dict{String,Function}(
    "point" => (s, a) -> point!(s, _num(_arg(a, "x")), _num(_arg(a, "y")); construction = get(a, "construction", false)),
    "line" => (s, a) -> line!(s, _pointarg(s, _arg(a, "point")), _num(_arg(a, "angle")); construction = get(a, "construction", true)),
    "segment" => (s, a) -> segment!(s, _pointarg(s, _arg(a, "start")), _pointarg(s, _arg(a, "end")); construction = get(a, "construction", false)),
    "circle" => (s, a) -> circle!(s, _pointarg(s, _arg(a, "center")), _num(_arg(a, "radius")); construction = get(a, "construction", false)),
    "arc" => (s, a) -> arc!(s, _pointarg(s, _arg(a, "center")), _pointarg(s, _arg(a, "start")), _pointarg(s, _arg(a, "end"));
                            ccw = get(a, "ccw", true), construction = get(a, "construction", false)),
    "delete" => (s, a) -> (delete!(s, _entity(s, _arg(a, "id")); cascade = get(a, "cascade", false)); nothing),
    "move" => (s, a) -> move!(s, _entity(s, _arg(a, "id"))::PointId, _num(_arg(a, "x")), _num(_arg(a, "y"))),
    "construction" => (s, a) -> construction!(s, _entity(s, _arg(a, "id")), get(a, "value", true)),
    "constrain" => (s, a) -> (spec = _arg(a, "constraint");
                              id = constrain!(s, _validate(s, _constraint(s, spec)); reference = Bool(get(spec, "reference", false)),
                                              name = haskey(spec, "name") ? string(spec["name"]) : nothing);
                              haskey(spec, "place") && placement!(s, id, spec["place"]);
                              id),
    "delete_constraint" => (s, a) -> (delete!(s, ConstraintId(Int(_arg(a, "id")))); nothing),
    "set_value" => (s, a) -> _setvalue!(s, a),
    "reference" => (s, a) -> reference!(s, ConstraintId(Int(_arg(a, "id"))), Bool(get(a, "value", true))),
    "parameter" => (s, a) -> (v = _arg(a, "expr"); parameter!(s, string(_arg(a, "name")), v isa AbstractString ? v : _num(v);
                                                             kind = haskey(a, "kind") ? Symbol(a["kind"]) : nothing)),
    "delete_parameter" => (s, a) -> (delete!(s, string(_arg(a, "name"))); nothing),
    "rename" => (s, a) -> rename!(s, string(_arg(a, "old")), string(_arg(a, "new"))),
    "save_configuration" => (s, a) -> configuration!(s, string(_arg(a, "name"))),
    "apply_configuration" => (s, a) -> (apply!(s, string(_arg(a, "name"))); nothing),
    "delete_configuration" => (s, a) -> (delete_configuration!(s, string(_arg(a, "name"))); nothing),
    "place" => (s, a) -> placement!(s, ConstraintId(Int(_arg(a, "id"))), _arg(a, "place")),
    "split" => (s, a) -> split!(s, _entity(s, _arg(a, "id")), _pointarg(s, _arg(a, "at"))),
    "trim" => (s, a) -> trim!(s, _entity(s, _arg(a, "id")), _xyarg(_arg(a, "at"))),
    "extend" => (s, a) -> extend!(s, _entity(s, _arg(a, "id")), _xyarg(_arg(a, "at"))),
    "fillet" => (s, a) -> fillet!(s, _entity(s, _arg(a, "a")), _entity(s, _arg(a, "b")); radius = _numexpr(_arg(a, "radius"))),
    "chamfer" => (s, a) -> chamfer!(s, _entity(s, _arg(a, "a")), _entity(s, _arg(a, "b")); distance = _numexpr(_arg(a, "distance")),
                                    distance2 = _numexpr(get(a, "distance2", a["distance"]))),
    "mirror" => (s, a) -> mirror!(s, _ids(s, _arg(a, "ids")), _entity(s, _arg(a, "axis")); constrain = get(a, "constrain", true)),
    "linear_pattern" => (s, a) -> linear_pattern!(s, _ids(s, _arg(a, "ids")), _xyarg(_arg(a, "step")), Int(_arg(a, "n"))),
    "circular_pattern" => (s, a) -> circular_pattern!(s, _ids(s, _arg(a, "ids")), _pointarg(s, _arg(a, "center")), Int(_arg(a, "n"));
                                                      angle = _num(get(a, "angle", 2π))),
    "tangent_line" => (s, a) -> tangent_line!(s, _entity(s, _arg(a, "a")), _entity(s, _arg(a, "b"));
                                              near = haskey(a, "near") ? _xyarg(a["near"]) : nothing),
    "tangent_circle" => (s, a) -> tangent_circle!(s, _entity(s, _arg(a, "a")), _entity(s, _arg(a, "b")), _entity(s, _arg(a, "c"));
                                                  near = haskey(a, "near") ? _xyarg(a["near"]) : nothing),
    "feature" => (s, a) -> ((f, exprs) = _feature(s, _arg(a, "feature")); _withexprs!(s, f, exprs...)),
    "delete_feature" => (s, a) -> (delete!(s, FeatureId(Int(_arg(a, "id")))); nothing),
)

"""
    execute!(ed::Editor, command::AbstractDict) -> Dict

Run a command, given as a dictionary with an `"op"` and its arguments (lengths are plain
numbers in the sketch unit, angles in radians, entities are ids, points are ids or
`[x, y]`). Editing commands are transactional: if one fails, the sketch is left
unchanged and the answer has `"ok" => false` and an `"error"` message. Otherwise the
answer contains the `"result"` (e.g. new ids), the `"changes"` since the previous answer
(see [`changes`](@ref)), the outcome of the automatic `"solve"`, the remaining degrees of
freedom (`"dof"`, except while dragging), and the number of available undo and redo
steps.

Editing operations: `point`, `line`, `segment`, `circle`, `arc`, `delete`, `move`,
`construction`, `place` (`id`, `place`: where a dimension is drawn, see [`placement!`](@ref)),
`constrain` (with a `"constraint"` specification as in JSON documents,
e.g. `{"type": "Tangent", "a": 3, "b": 7}`; dimension values may be expressions, and
`"reference": true` makes a measuring dimension, `"name"` names it and `"place"` places it),
`delete_constraint`,
`set_value` (`id`, `value`: a number or an expression; `name` renames the dimension, and
for a feature `field` says which value, see [`value!`](@ref)), `reference` (`id`, `value`),
`parameter` (`name`, `expr`, `kind`: create or change a parameter, see [`parameter!`](@ref)),
`delete_parameter` (`name`), `rename` (`old`, `new`: a parameter or dimension),
`save_configuration`, `apply_configuration`, `delete_configuration` (`name`, see
[`configuration!`](@ref)), `split`,
`trim`, `extend`, `fillet`, `chamfer`, `mirror`, `linear_pattern`, `circular_pattern`,
`tangent_line`, `tangent_circle`, `feature` (with a `"feature"` specification) and
`delete_feature`.

Session commands: `drag` (`id`, `x`, `y`; consecutive drags form one undo step, ended by
`drag_end`), `solve`, `undo`, `redo`, `new` (`unit`), `load` (`document`).

Queries (no state change): `state` (the full [`state`](@ref)), `hit` (`at`, `tolerance`),
`evaluate` (`expr`, `kind`: the value of an expression, in the sketch unit or radians),
`export` (`format`: `"json"`, `"svg"` or `"dxf"`).
"""
function execute!(ed::Editor, cmd::AbstractDict)
    op = string(get(cmd, "op", ""))
    try
        return _execute!(ed, op, cmd)
    catch err
        err isa InterruptException && rethrow()
        return Dict{String,Any}("ok" => false, "op" => op, "error" => sprint(showerror, err))
    end
end

function _execute!(ed::Editor, op::String, cmd)
    s = ed.sketch
    # queries
    op == "state" && return Dict{String,Any}("ok" => true, "result" => ed.last)
    if op == "hit"
        id = hit(s, _xyarg(_arg(cmd, "at")); tolerance = _num(_arg(cmd, "tolerance")))
        return Dict{String,Any}("ok" => true, "result" => id === nothing ? nothing : Dict("id" => id.n, "type" => string(kind(id))))
    end
    if op == "evaluate"
        q = evaluate(s, string(_arg(cmd, "expr")); kind = haskey(cmd, "kind") ? Symbol(cmd["kind"]) : nothing)
        v = q isa Unitful.Quantity ? (dimension(q) == dimension(u"m") ? _len(s, q) : _ang(q)) : q
        return Dict{String,Any}("ok" => true, "result" => v)
    end
    if op == "export"
        fmt = string(get(cmd, "format", "json"))
        str = fmt == "json" ? sprint(write_json, s) : fmt == "svg" ? svg(s) : fmt == "dxf" ? sprint(write_dxf, s) :
              throw(ArgumentError("unknown export format $fmt"))
        return Dict{String,Any}("ok" => true, "result" => str)
    end
    op == "undo" && return undo!(ed)
    op == "redo" && return redo!(ed)
    if op == "drag_end"
        ed.dragging = false
        return _respond(ed, nothing)
    end
    if op == "drag"
        p = _entity(s, _arg(cmd, "id"))
        p isa PointId || throw(ArgumentError("only points can be dragged"))
        if !ed.dragging
            _push_undo!(ed)
            ed.dragging = true
        end
        r = drag!(s, p, _xyarg((_arg(cmd, "x"), _arg(cmd, "y"))))
        return _respond(ed, nothing; solved = r, analyze = false)
    end
    ed.dragging = false
    snap = _snapshot(s)
    try
        result, solved = if op == "solve"
            nothing, solve!(s)
        elseif op == "new"
            ed.sketch = Sketch(; unit = _parse_unit(string(get(cmd, "unit", "mm"))))
            nothing, nothing
        elseif op == "load"
            ed.sketch = fromdict(_arg(cmd, "document"))
            nothing, nothing
        else
            f = get(_COMMANDS, op, nothing)
            f === nothing && throw(ArgumentError("unknown command \"$op\""))
            res = f(s, cmd)
            res, ed.autosolve ? solve!(s) : nothing
        end
        _push_undo!(ed, snap)
        return _respond(ed, _idjson(result); solved)
    catch
        _restore!(ed, snap)
        rethrow()
    end
end

function _push_undo!(ed::Editor, snap = _snapshot(ed.sketch))
    push!(ed.undo, snap)
    length(ed.undo) > ed.history && popfirst!(ed.undo)
    empty!(ed.redo)
end

"""
    globals!(ed::Editor, values) -> Dict

Set the host's values of the editor's sketch (see [`globals!`](@ref)) and solve (if
`autosolve`), without an undo step; the answer reports the changes like
[`execute!`](@ref), for the host to pass on to front ends. Nothing changes if the values
are the same.
"""
function globals!(ed::Editor, vals::AbstractDict)
    g = Dict{String,Float64}(string(k) => Float64(v) for (k, v) in vals)
    g == ed.sketch.globals && return Dict{String,Any}("ok" => true, "result" => nothing)
    try
        globals!(ed.sketch, g)
        solved = ed.autosolve ? solve!(ed.sketch) : nothing
        _respond(ed, nothing; solved)
    catch err
        err isa ArgumentError || rethrow()
        Dict{String,Any}("ok" => false, "op" => "globals", "error" => err.msg)
    end
end

"""
    undo!(ed::Editor) -> Dict
    redo!(ed::Editor) -> Dict

Step back or forward through the edit history; the answer reports the changes like
[`execute!`](@ref).
"""
function undo!(ed::Editor)
    isempty(ed.undo) && return Dict{String,Any}("ok" => false, "op" => "undo", "error" => "nothing to undo")
    push!(ed.redo, _snapshot(ed.sketch))
    _restore!(ed, pop!(ed.undo))
    ed.dragging = false
    _respond(ed, nothing)
end
function redo!(ed::Editor)
    isempty(ed.redo) && return Dict{String,Any}("ok" => false, "op" => "redo", "error" => "nothing to redo")
    push!(ed.undo, _snapshot(ed.sketch))
    _restore!(ed, pop!(ed.redo))
    ed.dragging = false
    _respond(ed, nothing)
end
@doc (@doc undo!) redo!

"""
    execute!(ed::Editor, json::AbstractString) -> String

Run a command given as JSON text and answer with JSON text.
"""
execute!(ed::Editor, json::AbstractString) = JSON.json(execute!(ed, JSON.parse(json; dicttype = Dict{String,Any})))
