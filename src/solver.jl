# Constraint solver: Levenberg–Marquardt on connected components, dragging and
# degree-of-freedom analysis.

"""
    SolveResult

Outcome of [`solve!`](@ref) or [`drag!`](@ref).

- `status`: `:ok` (all constraints satisfied), `:conflict` (no configuration satisfies
  all constraints; the least-squares compromise is kept) or `:diverged`
- `residual`: largest absolute residual after solving
- `iterations`: total solver iterations
- `dof`: remaining degrees of freedom (`nothing` if not analyzed)
- `redundant`: constraints implied by earlier ones
- `conflicting`: constraints that could not be satisfied
"""
struct SolveResult
    status::Symbol
    residual::Float64
    iterations::Int
    dof::Union{Int,Nothing}
    redundant::Vector{ConstraintId}
    conflicting::Vector{ConstraintId}
end

function Base.show(io::IO, r::SolveResult)
    print(io, "SolveResult(:", r.status, r.dof === nothing ? "" : ", dof = $(r.dof)")
    isempty(r.redundant) || print(io, ", redundant = ", r.redundant)
    isempty(r.conflicting) || print(io, ", conflicting = ", r.conflicting)
    print(io, ")")
end

# All equations: implicit arc constraints first (id 0), then user constraints in order.
function _equations(s::Sketch)
    eqs = Pair{Int,Constraint}[0 => ArcRadius(a) for a in entities(s; kind = :arc)]
    for n in sort!(collect(keys(s.constraints)))
        _isreference(s, n) && continue
        push!(eqs, n => s.constraints[n])
    end
    eqs
end

_live_params(s::Sketch) = sort!(unique!(reduce(vcat, (_params(s, id) for id in entities(s)); init = Int[])))

function _residuals(x::AbstractVector{T}, s::Sketch, eqs) where {T}
    r = T[]
    for (_, c) in eqs
        append!(r, _res(x, s, c))
    end
    r
end

# The full parameter vector with a few entries replaced by (dual) values: lets each
# constraint be differentiated with respect to its own handful of parameters only.
struct _Overlay{T,V<:AbstractVector{T}} <: AbstractVector{T}
    base::Vector{Float64}
    idx::Vector{Int}
    vals::V
end
Base.size(o::_Overlay) = size(o.base)
@inline function Base.getindex(o::_Overlay{T}, i::Int) where {T}
    @inbounds for k in eachindex(o.idx)
        o.idx[k] == i && return o.vals[k]
    end
    T(o.base[i])
end

# Sparse-by-construction Jacobian: one small ForwardDiff call per equation.
function _jacobian(x::Vector{Float64}, s::Sketch, eqs, eqparams, col::Dict{Int,Int}, ncols::Int)
    blocks = map(eachindex(eqs)) do k
        c, ps = eqs[k][2], eqparams[k]
        ForwardDiff.jacobian(z -> collect(_res(_Overlay(x, ps, z), s, c)), x[ps])
    end
    I, Jc, V = Int[], Int[], Float64[]
    row = 0
    for (k, b) in enumerate(blocks)
        for (j, p) in enumerate(eqparams[k]), i in axes(b, 1)
            iszero(b[i, j]) && continue
            push!(I, row + i); push!(Jc, col[p]); push!(V, b[i, j])
        end
        row += size(b, 1)
    end
    sparse(I, Jc, V, row, ncols)
end

# Solve the symmetric positive (semi)definite system (A + εI) y = b, sparse or dense.
function _spd_solve(A, ε, b)
    M = A + ε * I
    if M isa SparseMatrixCSC
        try
            return cholesky(Symmetric(M)) \ b
        catch err
            err isa Union{PosDefException,ZeroPivotException,LinearAlgebra.SingularException} || rethrow()
            return lu(M) \ b
        end
    end
    LinearAlgebra.Symmetric(M) \ b
end

# Connected components of equations that share parameters.
function _components(s::Sketch, eqs)
    parent = collect(1:length(eqs))
    find(i) = (while parent[i] != i; parent[i] = parent[parent[i]]; i = parent[i]; end; i)
    owner = Dict{Int,Int}()
    params = [_params(s, c) for (_, c) in eqs]
    for (k, ps) in enumerate(params), p in ps
        j = get!(owner, p, k)
        parent[find(k)] = find(j)
    end
    groups = Dict{Int,Vector{Int}}()
    for k in eachindex(eqs)
        push!(get!(groups, find(k), Int[]), k)
    end
    [(eqs[ks], sort!(unique!(reduce(vcat, params[ks])))) for ks in values(groups)]
end

# Minimum-norm Gauss–Newton: δ = -W⁻¹Jᵀ(JW⁻¹Jᵀ + εI)⁻¹ r moves the parameters as little as
# possible (in the metric W) to satisfy the linearized constraints. Full steps converge
# quadratically and, unlike a monotone method, cross the curved valleys typical of chains
# of distance and angle constraints. Returns the best point found.
function _newton!(z::Vector{Float64}, f, jac, tol; w = nothing, maxiter = 50)
    r = f(z)
    best, bestres = copy(z), maximum(abs, r; init = 0.0)
    res0 = bestres
    iters = 0
    while iters < maxiter && bestres > 1e-4 * tol
        iters += 1
        J = jac(z)
        JW = w === nothing ? J : J * Diagonal(1 ./ w)
        A = JW * J'
        ε = 1e-14 * max(1.0, tr(A) / max(size(A, 1), 1))
        δ = -(JW' * _spd_solve(A, ε, r))
        z .+= δ
        r = f(z)
        res = maximum(abs, r; init = 0.0)
        (isfinite(res) && res < 1e8 * max(res0, 1.0)) || break     # diverging
        improved = res < bestres
        floor = res <= tol && res > 0.1 * bestres                   # rounding floor reached
        improved && (best = copy(z); bestres = res)
        floor && break
    end
    z .= best
    bestres <= tol, iters, best
end

# Levenberg–Marquardt with identity damping as a robust fallback; for under-determined
# systems its steps also tend to the minimum-norm step.
function _lm!(z::Vector{Float64}, f, jac, tol; maxiter = 200)
    r = f(z)
    cost = sum(abs2, r)
    λ = 1e-6
    for it in 1:maxiter
        maximum(abs, r; init = 0.0) <= 1e-4 * tol && return true, it - 1
        J = jac(z)
        m, n = size(J)
        # with fewer equations than unknowns use the row form Jᵀ(JJᵀ + λI)⁻¹r, which is
        # the same step but well conditioned when JᵀJ is singular
        A = m <= n ? J * J' : J' * J
        g = m <= n ? r : J' * r
        improved = false
        while λ < 1e12
            y = _spd_solve(A, λ, g)
            δ = m <= n ? -(J' * y) : -y
            z2 = z + δ
            r2 = f(z2)
            c2 = sum(abs2, r2)
            if isfinite(c2) && c2 < cost
                stalled = cost - c2 <= 1e-12 * cost && norm(δ) <= 1e-9 * max(1.0, norm(z))
                z .= z2
                r, cost, λ = r2, c2, max(λ / 5, 1e-12)
                improved = !stalled
                break
            end
            λ *= 8
        end
        improved || return maximum(abs, r; init = 0.0) <= tol, it
    end
    maximum(abs, r; init = 0.0) <= tol, maxiter
end

# `heavy`: parameters that should move as little as possible (the dragged point).
function _solve_eqs!(s::Sketch, eqs, tol; heavy = Int[], weight = 1e3, fallback = true, maxiter = 50)
    ok, iters = true, 0
    for (ceqs, idx) in _components(s, eqs)
        eqparams = [_params(s, c) for (_, c) in ceqs]
        col = Dict(p => j for (j, p) in enumerate(idx))
        y = copy(s.x)
        put(z) = (y[idx] .= z; y)
        f = z -> _residuals(put(z), s, ceqs)
        jac = z -> _jacobian(put(z), s, ceqs, eqparams, col, length(idx))
        w = isempty(heavy) ? nothing : [p in heavy ? weight : 1.0 for p in idx]
        z = s.x[idx]
        conv, it, _ = _newton!(z, f, jac, tol; w, maxiter)
        if !conv && fallback
            conv, it2 = _lm!(z, f, jac, tol)
            it += it2
        end
        s.x[idx] .= z
        ok &= conv
        iters += it
    end
    ok, iters
end

_maxres(s::Sketch, eqs) = maximum(abs, _residuals(s.x, s, eqs); init = 0.0)

"""
    solve!(s; tol = 1e-10, analyze = true, rollback = true) -> SolveResult

Move the sketch geometry so that all constraints are satisfied, changing the parameters
as little as possible. With `analyze = true` the result reports the remaining degrees of
freedom and redundant constraints. If the constraints cannot be satisfied, the result
lists the conflicting ones and, with `rollback = true`, the geometry is left unchanged;
otherwise the least-squares compromise is kept.
"""
function solve!(s::Sketch; tol::Real = 1e-10, analyze::Bool = true, rollback::Bool = true)
    eqs = _equations(s)
    t = tol * max(1.0, maximum(abs, s.x; init = 0.0))
    x0 = copy(s.x)
    ok, iters = _solve_eqs!(s, eqs, t)
    _result(s, eqs, iters, t, analyze, rollback ? x0 : nothing)
end

function _result(s, eqs, iters, t, analyze, x0)
    res = _maxres(s, eqs)
    status = res <= t ? :ok : (isfinite(res) ? :conflict : :diverged)
    r = if analyze || status != :ok
        a = _analysis(s, eqs, t)
        SolveResult(status, res, iters, a.dof, a.redundant, status == :ok ? ConstraintId[] : a.conflicting)
    else
        SolveResult(status, res, iters, nothing, ConstraintId[], ConstraintId[])
    end
    status != :ok && x0 !== nothing && (s.x .= x0)
    _measure!(s)
    r
end

"""
    drag!(s, p::Id{:point}, (x, y); tol = 1e-10) -> SolveResult

Move the point `p` towards `(x, y)` while keeping all constraints satisfied. The point is
placed at the target and the constraints are then enforced with a weighted minimum-norm
solve in which `p` is much heavier than the other parameters, so that it stays as close
to the target as the constraints allow and the rest of the sketch follows. If the
constraints cannot be satisfied the sketch is left unchanged.
"""
function drag!(s::Sketch, p::PointId, target::Tuple{Any,Any}; tol::Real = 1e-10, analyze::Bool = false)
    x0 = copy(s.x)
    tx, ty = _tuple(s, target)
    i = s[p].i
    eqs = _equations(s)
    t = tol * max(1.0, maximum(abs, s.x; init = 0.0), abs(tx), abs(ty))
    free = isempty(eqs) || i ∉ reduce(vcat, (_params(s, c) for (_, c) in eqs))
    if free
        _set!(s, p, tx, ty)
        return _result(s, eqs, 0, t, analyze, x0)
    end
    # a moderately heavy point lets the rest of the sketch follow robustly; a second pass
    # from there with a nearly rigid point puts it as close to the target as possible
    _set!(s, p, tx, ty)
    ok, iters = _solve_eqs!(s, eqs, t; heavy = [i, i + 1], weight = 1e3)
    if ok
        x1 = copy(s.x)
        _set!(s, p, tx, ty)
        ok2, it2 = _solve_eqs!(s, eqs, t; heavy = [i, i + 1], weight = 1e8, fallback = false, maxiter = 10)
        iters += it2
        ok2 || (s.x .= x1)
    end
    _result(s, eqs, iters, t, analyze, x0)
end

# --- analysis --------------------------------------------------------------------------

# Per connected component: an orthonormal basis B of the row space of the Jacobian, built
# by Gram–Schmidt over the rows in constraint order. A constraint whose rows add no new
# direction is implied by the earlier ones (redundant); a parameter is determined by the
# constraints exactly when its unit vector lies in the row space (row norm of B is 1).
function _analysis(s::Sketch, eqs, t)
    redundant, conflicting = ConstraintId[], ConstraintId[]
    comps = Tuple{Vector{Int},Matrix{Float64}}[]
    live = _live_params(s)
    covered = 0
    rank = 0
    for (ceqs, idx) in _components(s, eqs)
        col = Dict(p => j for (j, p) in enumerate(idx))
        J = Matrix(_jacobian(s.x, s, ceqs, [_params(s, c) for (_, c) in ceqs], col, length(idx)))
        B = zeros(length(idx), min(size(J)...))
        r = 0
        k = 0
        for (n, c) in ceqs
            m = length(_res(s.x, s, c))
            added = 0
            for i in k+1:k+m
                v = J[i, :]
                nv = norm(v)
                for _ in 1:2
                    r > 0 && mul!(v, view(B, :, 1:r), view(B, :, 1:r)' * v, -1.0, 1.0)
                end
                if norm(v) > 1e-8 * max(1.0, nv) && r < size(B, 2)
                    r += 1
                    B[:, r] .= v ./ norm(v)
                    added += 1
                end
            end
            if added < m && n != 0
                id = ConstraintId(n)
                push!(redundant, id)
                maximum(abs, _res(s.x, s, c); init = 0.0) > t && push!(conflicting, id)
            end
            k += m
        end
        push!(comps, (idx, B[:, 1:r]))
        covered += length(idx)
        rank += r
    end
    if isempty(conflicting)
        # nonlinear infeasibility (e.g. a distance longer than possible): report the
        # constraints that remain violated
        for (n, c) in eqs
            n != 0 && maximum(abs, _res(s.x, s, c); init = 0.0) > t && push!(conflicting, ConstraintId(n))
        end
    end
    sort!(redundant; by = c -> c.n)
    sort!(conflicting; by = c -> c.n)
    (dof = length(live) - rank, redundant, conflicting, comps)
end

"""
    dof(s) -> Int

Remaining degrees of freedom of the sketch at its current configuration.
"""
dof(s::Sketch) = _analysis(s, _equations(s), 0.0).dof

"""
    constrained_status(s) -> Dict{Id, Symbol}

For every entity, `:full` if the constraints determine it completely (no motion of its
parameters is compatible with them) and `:under` otherwise, e.g. for coloring entities
in an editor. Entities involved in conflicting constraints are marked `:over`.
"""
constrained_status(s::Sketch; tol::Real = 1e-10) = first(_status_dof(s; tol))

# constraint status of every entity and the degrees of freedom, from one analysis
function _status_dof(s::Sketch; tol::Real = 1e-10)
    eqs = _equations(s)
    t = tol * max(1.0, maximum(abs, s.x; init = 0.0))
    a = _analysis(s, eqs, t)
    determined = Set{Int}()
    for (idx, B) in a.comps, (j, p) in enumerate(idx)
        sum(abs2, view(B, j, :)) > 1 - 1e-8 && push!(determined, p)
    end
    over = Set{Id}()
    for c in a.conflicting
        union!(over, _constrained(s[c]))
    end
    st = Dict{Id,Symbol}()
    for id in entities(s)
        st[id] = id in over ? :over : all(in(determined), _params(s, id)) ? :full : :under
    end
    st, a.dof
end
