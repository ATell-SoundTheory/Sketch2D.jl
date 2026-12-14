# Named parameters, expressions and reference dimensions.
#
# Expressions are parsed and evaluated here (never by Julia), so documents cannot run code.
# Values carry their dimension, a power of length and a power of angle, so that adding a
# length to an angle is an error. Plain numbers are "free": next to a length they are in
# the sketch unit, next to an angle (or as the argument of sin, cos, tan) in degrees.

# --- values ----------------------------------------------------------------------------

struct _Q
    v::Float64
    L::Int                      # power of length (in the sketch unit)
    A::Int                      # power of angle (in radians)
    free::Bool                  # a plain number that adopts the unit it is combined with
    measured::String            # a reference dimension this value depends on, or ""
end
_Q(v, L, A, free, m1::_Q, m2::_Q = m1) = _Q(v, L, A, free, isempty(m1.measured) ? m2.measured : m1.measured)

_dims(q::_Q) = (q.L, q.A)
function _describe(L, A)
    (L, A) == (0, 0) && return "a number"
    (L, A) == (1, 0) && return "a length"
    (L, A) == (0, 1) && return "an angle"
    (L, A) == (2, 0) && return "an area"
    "a quantity of unit " * join(filter(!isempty, [L == 0 ? "" : L == 1 ? "length" : "length^$L",
                                                   A == 0 ? "" : A == 1 ? "angle" : "angle^$A"]), "·")
end
_describe(q::_Q) = _describe(q.L, q.A)

const _KINDS = (:length, :angle, :number)
const _KINDDIMS = Dict(:length => (1, 0), :angle => (0, 1), :number => (0, 0))

# a free number in the unit of `like`
_adopt(f::_Q, like) = _Q(like == (0, 1) ? deg2rad(f.v) : f.v, like..., false, f)

function _coerce(q::_Q, kind::Symbol, what)
    want = _KINDDIMS[kind]
    _dims(q) == want && return q
    q.free && _dims(q) == (0, 0) && return _adopt(q, want)
    throw(ArgumentError("$what should be $(_describe(want...)), but the expression gives $(_describe(q))"))
end

function _unify(a::_Q, b::_Q, op)
    _dims(a) == _dims(b) && return a, b
    a.free && _dims(a) == (0, 0) && return _adopt(a, _dims(b)), b
    b.free && _dims(b) == (0, 0) && return a, _adopt(b, _dims(a))
    throw(ArgumentError("cannot $op $(_describe(a)) and $(_describe(b))"))
end

# --- tokens and syntax -----------------------------------------------------------------

struct _Token
    kind::Symbol                # :num, :id, :op, :end
    text::String
    pos::Int                    # character position, for messages
end

_idstart(c::Char) = isletter(c) || c == '_' || c == '°'
_idchar(c::Char) = isletter(c) || isnumeric(c) || c == '_'

function _tokens(str::AbstractString)
    cs = collect(str)
    toks = _Token[]
    i = 1
    while i <= length(cs)
        c = cs[i]
        if isspace(c)
            i += 1
        elseif isdigit(c) || (c == '.' && i < length(cs) && isdigit(cs[i+1]))
            j = i
            while j <= length(cs) && (isdigit(cs[j]) || cs[j] == '.')
                j += 1
            end
            if j <= length(cs) && cs[j] in "eE" &&
               (j < length(cs) && isdigit(cs[j+1]) || j + 1 < length(cs) && cs[j+1] in "+-" && isdigit(cs[j+2]))
                j += 2
                while j <= length(cs) && isdigit(cs[j])
                    j += 1
                end
            end
            text = String(cs[i:j-1])
            tryparse(Float64, text) === nothing && throw(ArgumentError("\"$text\" is not a number"))
            push!(toks, _Token(:num, text, i))
            i = j
        elseif c == '°'
            push!(toks, _Token(:id, "°", i))
            i += 1
        elseif _idstart(c)
            j = i
            while j <= length(cs) && _idchar(cs[j])
                j += 1
            end
            push!(toks, _Token(:id, String(cs[i:j-1]), i))
            i = j
        elseif c in "+-*/^(),"
            push!(toks, _Token(:op, string(c), i))
            i += 1
        elseif c == '×' || c == '·'
            push!(toks, _Token(:op, "*", i))
            i += 1
        elseif c == '÷'
            push!(toks, _Token(:op, "/", i))
            i += 1
        else
            throw(ArgumentError("unexpected \"$c\" at position $i"))
        end
    end
    push!(toks, _Token(:end, "", length(cs) + 1))
    toks
end

const _ANGLE_UNITS = Dict("deg" => π / 180, "°" => π / 180, "rad" => 1.0)
const _CONSTANTS = Dict("pi" => Float64(π), "π" => Float64(π))
const _FUNCTIONS = ("sin", "cos", "tan", "asin", "acos", "atan", "sqrt", "abs", "min", "max")

_isunit(s::Sketch, name) = haskey(_ANGLE_UNITS, name) || haskey(_LENGTH_UNITS, name) || name == "in" || name == string(s.unit)
_reserved(name) = haskey(_ANGLE_UNITS, name) || haskey(_LENGTH_UNITS, name) || name == "in" || haskey(_CONSTANTS, name) || name in _FUNCTIONS

mutable struct _Parser
    toks::Vector{_Token}
    i::Int
    s::Sketch
end
_peek(p::_Parser) = p.toks[p.i]
_next!(p::_Parser) = (t = p.toks[p.i]; p.i += 1; t)
_isop(t::_Token, op) = t.kind == :op && t.text == op
function _expect!(p::_Parser, op)
    t = _next!(p)
    _isop(t, op) || throw(ArgumentError(t.kind == :end ? "expected \"$op\" at the end" : "expected \"$op\" at position $(t.pos)"))
end
_unexpected(t::_Token) = ArgumentError(t.kind == :end ? "the expression is incomplete" : "unexpected \"$(t.text)\" at position $(t.pos)")

# Syntax trees are tuples: (:num, v), (:name, s), (:unit, s), (:neg, x), (:op, x, y), (:call, f, args).
function _parse(s::Sketch, str::AbstractString)
    p = _Parser(_tokens(str), 1, s)
    _peek(p).kind == :end && throw(ArgumentError("the expression is empty"))
    x = _sum!(p)
    t = _peek(p)
    t.kind == :end || throw(_unexpected(t))
    x
end

function _sum!(p)
    x = _product!(p)
    while _isop(_peek(p), "+") || _isop(_peek(p), "-")
        x = (Symbol(_next!(p).text), x, _product!(p))
    end
    x
end
function _product!(p)
    x = _unary!(p)
    while _isop(_peek(p), "*") || _isop(_peek(p), "/")
        x = (Symbol(_next!(p).text), x, _unary!(p))
    end
    x
end
function _unary!(p)
    _isop(_peek(p), "-") && (_next!(p); return (:neg, _unary!(p)))
    _isop(_peek(p), "+") && (_next!(p); return _unary!(p))
    _power!(p)
end
function _power!(p)
    x = _postfix!(p)
    _isop(_peek(p), "^") ? (_next!(p); (:^, x, _unary!(p))) : x
end
# a unit after a value multiplies it: 3 mm, 30°, (a + b) inch
function _postfix!(p)
    x = _primary!(p)
    while _peek(p).kind == :id && _isunit(p.s, _peek(p).text)
        x = (:*, x, (:unit, _next!(p).text))
    end
    x
end
function _primary!(p)
    t = _next!(p)
    t.kind == :num && return (:num, parse(Float64, t.text))
    if _isop(t, "(")
        x = _sum!(p)
        _expect!(p, ")")
        return x
    end
    t.kind == :id || throw(_unexpected(t))
    if t.text in _FUNCTIONS
        _expect!(p, "(")
        args = Any[_sum!(p)]
        while _isop(_peek(p), ",")
            _next!(p)
            push!(args, _sum!(p))
        end
        _expect!(p, ")")
        return (:call, t.text, args)
    end
    _isunit(p.s, t.text) && return (:unit, t.text)
    (:name, t.text)
end

_names!(out, x) = (x[1] == :name ? push!(out, x[2]) : x[1] == :call ? foreach(a -> _names!(out, a), x[3]) :
                   x[1] in (:num, :unit) ? nothing : foreach(a -> _names!(out, a), x[2:end]); out)
_names(s::Sketch, expr::AbstractString) = unique!(_names!(String[], _parse(s, expr)))

# an expression that is just a number, which need not be kept
_ispure(expr::AbstractString) = (t = _tokens(expr); length(t) == 2 && t[1].kind == :num)

# --- evaluation ------------------------------------------------------------------------

# Evaluates names on demand, each once; `stack` detects circular references.
struct _Env
    s::Sketch
    dimnames::Dict{String,Int}
    cache::Dict{String,_Q}
    stack::Vector{String}
end
_Env(s::Sketch) = _Env(s, Dict(_dimname(s, n) => n for (n, c) in s.constraints if _isdim(c)), Dict{String,_Q}(), String[])

function _eval(env::_Env, x)
    h = x[1]
    h == :num && return _Q(x[2], 0, 0, true, "")
    if h == :unit
        u = x[2]
        haskey(_ANGLE_UNITS, u) && return _Q(_ANGLE_UNITS[u], 0, 1, false, "")
        unit = u == "in" ? u"inch" : get(_LENGTH_UNITS, u, env.s.unit)
        return _Q(Float64(ustrip(env.s.unit, 1.0 * unit)), 1, 0, false, "")
    end
    h == :name && return _lookup(env, x[2])
    h == :neg && (a = _eval(env, x[2]); return _Q(-a.v, a.L, a.A, a.free, a))
    h == :call && return _call(x[2], [_eval(env, a) for a in x[3]])
    a, b = _eval(env, x[2]), _eval(env, x[3])
    if h in (:+, :-)
        a, b = _unify(a, b, h == :+ ? "add" : "subtract")
        return _Q(h == :+ ? a.v + b.v : a.v - b.v, a.L, a.A, a.free && b.free, a, b)
    elseif h == :*
        return _Q(a.v * b.v, a.L + b.L, _absorb(a.L + b.L, a.A + b.A), a.free && b.free, a, b)
    elseif h == :/
        return _Q(a.v / b.v, a.L - b.L, _absorb(a.L - b.L, a.A - b.A), a.free && b.free, a, b)
    else
        _dims(b) == (0, 0) || throw(ArgumentError("an exponent must be a number, not $(_describe(b))"))
        _dims(a) != (0, 0) && !isinteger(b.v) && throw(ArgumentError("$(_describe(a)) can only be raised to a whole power"))
        return _Q(a.v^b.v, a.L * Int(isinteger(b.v) ? b.v : 0), a.A * Int(isinteger(b.v) ? b.v : 0), a.free && b.free, a, b)
    end
end

# Radians are ratios of lengths: next to a length they drop out, so that the arc length
# r * θ is a length (an angle on its own is still not a length).
_absorb(L, A) = L == 0 ? A : 0

function _call(f, args::Vector{_Q})
    n = length(args)
    if f in ("min", "max")
        n >= 1 || throw(ArgumentError("$f needs at least one value"))
        q = args[1]
        for b in args[2:end]
            q, b = _unify(q, b, "compare")
            v = f == "min" ? min(q.v, b.v) : max(q.v, b.v)
            q = _Q(v, q.L, q.A, q.free && b.free, q, b)
        end
        return q
    end
    f == "atan" && n == 2 && ((y, x) = _unify(args[1], args[2], "compare"); return _Q(atan(y.v, x.v), 0, 1, false, y, x))
    n == 1 || throw(ArgumentError("$f takes one value"))
    a = args[1]
    if f in ("sin", "cos", "tan")
        a = _dims(a) == (0, 0) && a.free ? _adopt(a, (0, 1)) : a
        _dims(a) in ((0, 1), (0, 0)) || throw(ArgumentError("$f needs an angle, not $(_describe(a))"))
        return _Q(f == "sin" ? sin(a.v) : f == "cos" ? cos(a.v) : tan(a.v), 0, 0, false, a)
    elseif f in ("asin", "acos", "atan")
        _dims(a) == (0, 0) || throw(ArgumentError("$f needs a number, not $(_describe(a))"))
        abs(a.v) <= 1 || f == "atan" || throw(ArgumentError("$f needs a number between -1 and 1"))
        return _Q(f == "asin" ? asin(a.v) : f == "acos" ? acos(a.v) : atan(a.v), 0, 1, false, a)
    elseif f == "sqrt"
        iseven(a.L) && iseven(a.A) || throw(ArgumentError("cannot take the square root of $(_describe(a))"))
        a.v >= 0 || throw(ArgumentError("cannot take the square root of a negative value"))
        return _Q(sqrt(a.v), a.L ÷ 2, a.A ÷ 2, a.free, a)
    else # abs
        return _Q(abs(a.v), a.L, a.A, a.free, a)
    end
end

function _lookup(env::_Env, name::String)
    haskey(env.cache, name) && return env.cache[name]
    haskey(_CONSTANTS, name) && return _Q(_CONSTANTS[name], 0, 0, false, "")
    if name in env.stack
        throw(ArgumentError("circular reference: " * join([env.stack[findfirst(==(name), env.stack):end]; name], " → ")))
    end
    s = env.s
    k = findfirst(p -> p.name == name, s.parameters)
    q = if k !== nothing
        par = s.parameters[k]
        push!(env.stack, name)
        q = _coerce(_eval(env, _parse(s, par.expr)), par.kind, name)
        pop!(env.stack)
        q
    elseif haskey(env.dimnames, name)
        n = env.dimnames[name]
        c, d = s.constraints[n], get(s.dims, n, _Dim())
        kind = _dimkind(c)
        if d.reference
            _Q(_value(c), _KINDDIMS[kind]..., false, name)
        elseif !isempty(d.expr)
            push!(env.stack, name)
            q = _coerce(_eval(env, _parse(s, d.expr)), kind, name)
            pop!(env.stack)
            q
        else
            _Q(_value(c), _KINDDIMS[kind]..., false, "")
        end
    elseif haskey(s.globals, name)
        _Q(s.globals[name], 0, 0, true, "")       # a plain number, like a literal
    else
        throw(ArgumentError("unknown name \"$name\""))
    end
    isfinite(q.v) || throw(ArgumentError("$name is not a finite number"))
    env.cache[name] = q
end

# the value of an expression in the sketch, as a plain number of the given kind
function _evaluate(s::Sketch, expr::AbstractString, kind::Symbol, what = "the value"; env = _Env(s))
    q = _coerce(_eval(env, _parse(s, expr)), kind, what)
    isfinite(q.v) || throw(ArgumentError("$what is not a finite number"))
    q.v
end

# Write the values of all dimensions with expressions; dimensions that drive the sketch
# must not depend on measured ones, whose values are only known after solving.
function _recompute!(s::Sketch)
    env = _Env(s)
    for p in s.parameters
        _lookup(env, p.name)
    end
    for n in sort!(collect(keys(s.dims)))
        d = s.dims[n]
        (d.reference || isempty(d.expr)) && continue
        name = _dimname(s, n)
        q = _lookup(env, name)
        isempty(q.measured) ||
            throw(ArgumentError("$name cannot use $(q.measured): it is measured from the sketch, so it cannot drive dimensions"))
        s.constraints[n] = _normalize(s, _withvalue(s.constraints[n], q.v))
    end
    _recompute_features!(s, env)
    s
end

# Run `f`, restoring the constraints, features, parameters and expressions if it throws.
function _transaction(f, s::Sketch)
    cons, feats, pars, dims, fex, next = copy(s.constraints), copy(s.features), copy(s.parameters), copy(s.dims), copy(s.fexprs), s.next
    try
        f()
    catch
        s.constraints, s.features, s.parameters, s.dims, s.fexprs, s.next = cons, feats, pars, dims, fex, next
        rethrow()
    end
end

# --- names -----------------------------------------------------------------------------

_dimname(s::Sketch, n::Int) = (d = get(s.dims, n, nothing); d === nothing || isempty(d.name) ? "d$n" : d.name)
_isreference(s::Sketch, n::Int) = (d = get(s.dims, n, nothing); d !== nothing && d.reference)
_setdim!(s::Sketch, n::Int, d::_Dim) = (_isdefault(d) ? delete!(s.dims, n) : (s.dims[n] = d); d)

_isname(name) = !isempty(name) && _idstart(first(name)) && first(name) != '°' && all(_idchar, name)

function _checkname(s::Sketch, name::AbstractString; except = nothing)
    _isname(name) || throw(ArgumentError("\"$name\" is not a valid name: use letters, digits and _, starting with a letter"))
    _reserved(name) && throw(ArgumentError("\"$name\" is reserved for a unit, constant or function"))
    occursin(r"^d\d+$", name) && throw(ArgumentError("names like \"$name\" are reserved for dimensions"))
    name == except && return name
    any(p -> p.name == name, s.parameters) && throw(ArgumentError("there is already a parameter \"$name\""))
    any(((n, d),) -> d.name == name, s.dims) && throw(ArgumentError("there is already a dimension \"$name\""))
    name
end

# Which parameters and dimensions refer to `name`.
function _users(s::Sketch, name::AbstractString)
    out = String[]
    for p in s.parameters
        name in _names(s, p.expr) && push!(out, p.name)
    end
    for n in sort!(collect(keys(s.dims)))
        d = s.dims[n]
        isempty(d.expr) || !(name in _names(s, d.expr)) || push!(out, _dimname(s, n))
    end
    for n in sort!(collect(keys(s.fexprs)))
        any(e -> name in _names(s, e), values(s.fexprs[n])) && push!(out, _fname(s, n))
    end
    out
end

# Replace the identifier `old` in an expression by `new` (a name or a parenthesized value).
function _rename(expr::String, old::AbstractString, new::AbstractString)
    cs = collect(expr)
    out = IOBuffer()
    last = 1
    for t in _tokens(expr)
        t.kind == :id && t.text == old || continue
        print(out, String(cs[last:t.pos-1]), new)
        last = t.pos + length(t.text)
    end
    print(out, String(cs[last:end]))
    String(take!(out))
end

function _rewrite!(s::Sketch, old, new)
    s.parameters = [Parameter(p.name, p.kind, _rename(p.expr, old, new)) for p in s.parameters]
    for (n, d) in s.dims
        isempty(d.expr) || (s.dims[n] = _Dim(d.name, _rename(d.expr, old, new), d.reference))
    end
    for (n, ex) in s.fexprs
        s.fexprs[n] = Dict(k => _rename(e, old, new) for (k, e) in ex)
    end
    s.configurations = [c => Dict((k == old && _isname(new) ? String(new) : k) => _rename(e, old, new) for (k, e) in vals)
                        for (c, vals) in s.configurations]
end

# a value as expression text, e.g. "(12.5 mm)" or "(30 deg)"
function _literal(s::Sketch, v::Real, kind::Symbol)
    v = kind == :angle ? rad2deg(v) : v
    num = string(round(v; sigdigits = 12))
    endswith(num, ".0") && (num = num[1:end-2])
    kind == :length ? "($num $(s.unit))" : kind == :angle ? "($num deg)" : "($num)"
end

# References to a removed dimension keep its last value.
function _freeze!(s::Sketch, name, literal)
    isempty(_users(s, name)) && return
    _rewrite!(s, name, literal)
end

# --- reference dimensions --------------------------------------------------------------

function _measure(x, s::Sketch, c::Angle)
    d1, d2 = if c.v === nothing
        _dir(x, s, c.a), _dir(x, s, c.b)
    else
        v, p, q = _xy(x, s, c.v), _xy(x, s, c.a), _xy(x, s, c.b)
        _unit((p[1] - v[1], p[2] - v[2])), _unit((q[1] - v[1], q[2] - v[2]))
    end
    θ = atan(_wedge(d1, d2), _dot(d1, d2))
    c.angle + rem2pi(θ - c.angle, RoundNearest)
end
_measure(x, s::Sketch, c::Constraint) = _res(x, s, c)[1] + _value(c)

function _measure!(s::Sketch)
    for (n, d) in s.dims
        d.reference || continue
        c = s.constraints[n]
        v = _measure(s.x, s, c)
        isfinite(v) && (s.constraints[n] = _withvalue(c, v))
    end
    s
end

"""
    reference!(s, id::Id{:constraint}, flag = true) -> id
    isreference(s, id::Id{:constraint})

Make a dimension a reference dimension, which measures the geometry instead of
constraining it (its value is updated by every [`solve!`](@ref)), or a driving one again
(keeping its current value). Dimensions that drive the sketch cannot refer to reference
dimensions.
"""
function reference!(s::Sketch, id::ConstraintId, flag::Bool = true)
    c = s[id]
    _isdim(c) || throw(ArgumentError("only dimensions can be references"))
    d = get(s.dims, id.n, _Dim())
    d.reference == flag && return id
    _transaction(s) do
        _setdim!(s, id.n, _Dim(d.name, "", flag))
        flag && (s.constraints[id.n] = _withvalue(c, _measure(s.x, s, c)))
        _recompute!(s)
    end
    id
end
isreference(s::Sketch, id::ConstraintId) = (haskey(s, id) || throw(KeyError(id)); _isreference(s, id.n))

# --- public API ------------------------------------------------------------------------

"""
    parameter!(s, name, value; kind = :length) -> name

Create or change a named parameter. Its `value` is an expression (a string) or a number
or quantity; `kind` is `:length`, `:angle` or `:number` (when changing a parameter it
defaults to its current kind). Dimensions refer to parameters and to each other by name
in their expressions (see [`value!`](@ref)) and follow when they change; call
[`solve!`](@ref) afterwards.

Expressions use `+ - * / ^`, parentheses, `pi`, the functions `sqrt`, `abs`, `min`, `max`,
`sin`, `cos`, `tan`, `asin`, `acos`, `atan` (also `atan(y, x)`), names, and units after
numbers or parenthesized expressions: lengths (`mm`, `cm`, `m`, `in`, `inch`, `ft`, …)
and angles (`deg`, `°`, `rad`), e.g. `"width / 2 - 3 mm"` or `"2 * atan(h, w)"`. Lengths
and angles cannot be added, and a length cannot be used where an angle is expected; a
length times an angle is a length (in radians), e.g. the arc length `"r * 90°"`. A
plain number takes the unit it is combined with: the sketch unit next to a length, degrees
next to an angle or in `sin`, `cos` and `tan`. So `"80"` is 80 mm for a length and 80° for
an angle.
"""
function parameter!(s::Sketch, name::AbstractString, value; kind::Union{Nothing,Symbol} = nothing)
    k = findfirst(p -> p.name == name, s.parameters)
    k === nothing && _checkname(s, name)
    kind = something(kind, k === nothing ? :length : s.parameters[k].kind)
    kind in _KINDS || throw(ArgumentError("kind must be :length, :angle or :number"))
    expr = value isa AbstractString ? String(value) :
           chop(_literal(s, value isa Unitful.Quantity ? (kind == :angle ? _ang(value) : _len(s, value)) : Float64(value), kind); head = 1, tail = 1)
    _parse(s, expr)
    _transaction(s) do
        p = Parameter(String(name), kind, expr)
        k === nothing ? push!(s.parameters, p) : (s.parameters[k] = p)
        _recompute!(s)
    end
    String(name)
end

"""
    globals!(s, values) -> s
    globals(s) -> Dict{String,Float64}

Set (or get) values that an application hosting the sketch provides, such as the
parameters of a 3D design: expressions can use them by name like parameters (the
sketch's own parameters and dimensions take precedence). They are plain numbers, so they
take the unit they are used with: `"width / 2"` is in the sketch unit for a distance, and
a value of 30 is 30° for an angle. Dimensions that use them follow; call
[`solve!`](@ref) afterwards. The values are saved with the sketch (see [`todict`](@ref)),
so that it loads without the host.
"""
function globals!(s::Sketch, vals::AbstractDict)
    g = Dict{String,Float64}(string(k) => Float64(v) for (k, v) in vals)
    all(isfinite, values(g)) || throw(ArgumentError("the values must be finite"))
    old = s.globals
    _transaction(s) do
        s.globals = g
        try
            _recompute!(s)
        catch
            s.globals = old
            rethrow()
        end
    end
    s
end
globals(s::Sketch) = copy(s.globals)

"""
    parameters(s) -> Vector{String}
    parameter(s, name)
    expression(s, name_or_id)

The names of the parameters in order of creation; the current value of a parameter or
named dimension (a `Unitful` length or angle, or a plain number); the expression that
defines a parameter or drives a dimension (`nothing` for a dimension without one).
"""
parameters(s::Sketch) = [p.name for p in s.parameters]
function parameter(s::Sketch, name::AbstractString)
    env = _Env(s)
    q = _lookup(env, String(name))
    (q.L, q.A) == (1, 0) ? _qlen(s, q.v) : (q.L, q.A) == (0, 1) ? _qang(q.v) : q.v
end
function expression(s::Sketch, name::AbstractString)
    k = findfirst(p -> p.name == name, s.parameters)
    k === nothing && throw(ArgumentError("unknown parameter \"$name\""))
    s.parameters[k].expr
end
expression(s::Sketch, id::ConstraintId) = (s[id]; d = get(s.dims, id.n, _Dim()); isempty(d.expr) ? nothing : d.expr)

"""
    evaluate(s, expr; kind = nothing)

The value of an expression in the sketch, as a `Unitful` length or angle or a plain
number. With a `kind` (`:length`, `:angle`, `:number`) it is checked and plain numbers
take the corresponding unit, as in dimensions.
"""
function evaluate(s::Sketch, expr::AbstractString; kind::Union{Nothing,Symbol} = nothing)
    q = _eval(_Env(s), _parse(s, expr))
    kind === nothing || (q = _coerce(q, kind, "the value"))
    isfinite(q.v) || throw(ArgumentError("the value is not a finite number"))
    (q.L, q.A) == (1, 0) ? _qlen(s, q.v) : (q.L, q.A) == (0, 1) ? _qang(q.v) : (q.L, q.A) == (0, 0) ? q.v :
        throw(ArgumentError("the value is $(_describe(q))"))
end

"""
    dimname(s, id::Id{:constraint}) -> String

The name of a dimension in expressions: the one given with [`rename!`](@ref) or
`constrain!(…; name)`, or `d<id>`.
"""
dimname(s::Sketch, id::ConstraintId) = (_isdim(s[id]) || throw(ArgumentError("$id is not a dimension")); _dimname(s, id.n))

"""
    rename!(s, old, new) -> new

Rename a parameter, a dimension or a value of the host (see [`globals!`](@ref));
expressions that refer to it are updated. A dimension gets its default name `d<id>` back
when renamed to that (or to `""`).
"""
function rename!(s::Sketch, old::AbstractString, new::AbstractString)
    old == new && return String(new)
    k = findfirst(p -> p.name == old, s.parameters)
    n = k === nothing ? get(_Env(s).dimnames, old, nothing) : nothing
    if k === nothing && n === nothing && haskey(s.globals, old)
        # the host renamed one of its values: follow in the expressions
        _checkname(s, new)
        g = copy(s.globals)
        g[String(new)] = pop!(g, old)
        oldg = s.globals
        _transaction(s) do
            s.globals = g
            try
                _rewrite!(s, old, new)
                _recompute!(s)
            catch
                s.globals = oldg
                rethrow()
            end
        end
        return String(new)
    end
    k === nothing && n === nothing && throw(ArgumentError("unknown name \"$old\""))
    reset = n !== nothing && (new == "" || new == "d$n")
    reset || _checkname(s, new)
    new = reset ? "d$n" : String(new)
    _transaction(s) do
        if k !== nothing
            p = s.parameters[k]
            s.parameters[k] = Parameter(new, p.kind, p.expr)
        else
            d = get(s.dims, n, _Dim())
            _setdim!(s, n, _Dim(reset ? "" : new, d.expr, d.reference))
        end
        _rewrite!(s, old, new)
        _recompute!(s)
    end
    new
end

"""
    delete!(s, name::AbstractString)

Remove a parameter. It must not be used by other parameters or dimensions.
"""
function Base.delete!(s::Sketch, name::AbstractString)
    k = findfirst(p -> p.name == name, s.parameters)
    k === nothing && throw(ArgumentError("unknown parameter \"$name\""))
    users = _users(s, name)
    isempty(users) || throw(ArgumentError("$name is used by $(join(users, ", "))"))
    deleteat!(s.parameters, k)
    s.configurations = [c => filter(((p, _),) -> p != name, vals) for (c, vals) in s.configurations]
    s
end

# --- configurations ----------------------------------------------------------------------

"""
    configuration!(s, name) -> name
    apply!(s, name) -> s
    configurations(s) -> Vector{String}
    configuration(s, name) -> Dict{String,String}
    delete_configuration!(s, name)

Named sets of parameter values, e.g. the sizes of a part family. `configuration!` saves
(or overwrites) the current expressions of all parameters under `name`; `apply!` sets the
parameters to a saved set (parameters added since keep their values) and updates the
dimensions and features that use them; call [`solve!`](@ref) afterwards.
"""
function configuration!(s::Sketch, name::AbstractString)
    isempty(strip(name)) && throw(ArgumentError("a configuration needs a name"))
    vals = Dict(p.name => p.expr for p in s.parameters)
    k = findfirst(c -> c.first == name, s.configurations)
    k === nothing ? push!(s.configurations, String(name) => vals) : (s.configurations[k] = String(name) => vals)
    String(name)
end
configurations(s::Sketch) = [c.first for c in s.configurations]
function configuration(s::Sketch, name::AbstractString)
    k = findfirst(c -> c.first == name, s.configurations)
    k === nothing && throw(ArgumentError("unknown configuration \"$name\""))
    copy(s.configurations[k].second)
end
function apply!(s::Sketch, name::AbstractString)
    vals = configuration(s, name)
    _transaction(s) do
        s.parameters = [Parameter(p.name, p.kind, get(vals, p.name, p.expr)) for p in s.parameters]
        _recompute!(s)
    end
    s
end
function delete_configuration!(s::Sketch, name::AbstractString)
    configuration(s, name)
    filter!(c -> c.first != name, s.configurations)
    s
end
@doc (@doc configuration!) apply!
@doc (@doc configuration!) configurations
@doc (@doc configuration!) configuration
@doc (@doc configuration!) delete_configuration!

# whether the parameters currently have the values of a configuration
_isactive(s::Sketch, vals) = all(p -> get(vals, p.name, p.expr) == p.expr, s.parameters)
