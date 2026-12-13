# Values of derived features (offset distance, pattern spacing and count, …): reading and
# changing them, and expressions that keep them up to date like those of dimensions.

const _FEATURE_VALUES = Dict{DataType,Vector{Pair{Symbol,Symbol}}}(
    OffsetFeature => [:distance => :length],
    LinearPatternFeature => [:dx => :length, :dy => :length, :n => :count],
    CircularPatternFeature => [:n => :count, :angle => :angle],
    FilletFeature => [:radius => :length],
    ChamferFeature => [:d1 => :length, :d2 => :length],
)

_fkind(T::Type, field::Symbol) = (k = findfirst(p -> p.first == field, get(_FEATURE_VALUES, T, Pair{Symbol,Symbol}[]));
                                  k === nothing ? nothing : _FEATURE_VALUES[T][k].second)
function _fkind(f::Feature, field::Symbol)
    k = _fkind(typeof(f), field)
    k === nothing && throw(ArgumentError("$(nameof(typeof(f))) has no value \"$field\""))
    k
end

function _count(v::Real, what)
    (isfinite(v) && abs(v - round(v)) < 1e-9 && round(v) >= 1) || throw(ArgumentError("$what must be a whole number of at least 1"))
    Int(round(v))
end

# a value given as a number, quantity or expression, in sketch numbers
function _fval(s::Sketch, v, kind::Symbol, what; env = nothing)
    if v isa AbstractString
        x = _evaluate(s, v, kind == :count ? :number : kind, what; env = something(env, _Env(s)))
        return kind == :count ? _count(x, what) : x
    end
    kind == :count ? _count(v, what) : kind == :angle ? _ang(v) : _len(s, v)
end

function _checkfeature(f::Feature)
    f isa FilletFeature && _positive(f.radius, "radius")
    f isa ChamferFeature && (_positive(f.d1, "distance"); _positive(f.d2, "distance"))
    f isa Union{LinearPatternFeature,CircularPatternFeature} && f.n < 1 && throw(ArgumentError("n must be positive"))
    f
end

function _setfield(f::Feature, field::Symbol, v)
    T = typeof(f)
    _checkfeature(T((g == field ? convert(fieldtype(T, g), v) : getfield(f, g) for g in fieldnames(T))...))
end

# remember the expressions among `pairs` (field => value) for a feature
function _fexprs!(s::Sketch, n::Int, pairs...)
    ex = copy(get(s.fexprs, n, Dict{String,String}()))
    for (field, v) in pairs
        v isa AbstractString && !_ispure(v) ? (ex[string(field)] = String(v)) : delete!(ex, string(field))
    end
    isempty(ex) ? delete!(s.fexprs, n) : (s.fexprs[n] = ex)
    nothing
end

_fname(s::Sketch, n::Int) = "feature $n"

function _recompute_features!(s::Sketch, env::_Env)
    for n in sort!(collect(keys(s.fexprs)))
        f = s.features[n]
        for (field, expr) in s.fexprs[n]
            kind, what = _fkind(f, Symbol(field)), "$(field) of $(_fname(s, n))"
            q = _coerce(_eval(env, _parse(s, expr)), kind == :count ? :number : kind, what)
            isfinite(q.v) || throw(ArgumentError("$what is not a finite number"))
            isempty(q.measured) ||
                throw(ArgumentError("$what cannot use $(q.measured): it is measured from the sketch, so it cannot drive features"))
            f = _setfield(f, Symbol(field), kind == :count ? _count(q.v, what) : q.v)
        end
        s.features[n] = f
    end
end

"""
    value(s, id::Id{:feature}, field)
    value!(s, id::Id{:feature}, field, v) -> id
    expression(s, id::Id{:feature}, field)

Read or change a value of a derived feature: `:distance` of an offset, `:dx`, `:dy` and
`:n` of a linear pattern, `:n` and `:angle` of a circular pattern, `:radius` of a fillet,
`:d1` and `:d2` of a chamfer. `v` is a number, quantity or expression (see
[`parameter!`](@ref)) that keeps the feature up to date with the names it refers to;
`expression` returns it, or `nothing`.
"""
function value(s::Sketch, id::FeatureId, field)
    f = s[id]
    kind = _fkind(f, Symbol(field))
    v = getfield(f, Symbol(field))
    kind == :count ? v : kind == :angle ? _qang(v) : _qlen(s, v)
end
function value!(s::Sketch, id::FeatureId, field, v)
    f, field = s[id], Symbol(field)
    kind = _fkind(f, field)
    _transaction(s) do
        s.features[id.n] = _setfield(f, field, _fval(s, v, kind, "$field of $(_fname(s, id.n))"))
        _fexprs!(s, id.n, field => v)
        _recompute!(s)
    end
    id
end
function expression(s::Sketch, id::FeatureId, field)
    _fkind(s[id], Symbol(field))
    get(get(s.fexprs, id.n, Dict{String,String}()), string(field), nothing)
end
