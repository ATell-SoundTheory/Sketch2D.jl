function rectangle(; fix = true)
    s = Sketch()
    a, b, c, d = point!(s, 0, 0), point!(s, 38, 3), point!(s, 41, 22), point!(s, 2, 19)
    ab, bc, cd, da = segment!(s, a, b), segment!(s, b, c), segment!(s, c, d), segment!(s, d, a)
    fix && constrain!(s, Fix(a))
    constrain!(s, Horizontal(ab), Vertical(bc), Horizontal(cd), Vertical(da), Distance(ab, 40), Distance(bc, 2u"cm"))
    s, (a, b, c, d), (ab, bc, cd, da)
end

satisfied(s) = all(id -> maximum(abs, residual(s, id); init = 0.0) < 1e-9, constraints(s))

@testset "solver" begin
    @testset "rectangle" begin
        s, (a, b, c, d), (ab, bc, cd, da) = rectangle()
        r = solve!(s)
        @test r.status == :ok && r.dof == 0 && isempty(r.redundant)
        @test qapprox(coordinates(s, c), (40, 20) .* u"mm")
        @test all(==(:full), values(constrained_status(s)))

        # implied constraint: redundant but consistent
        p = constrain!(s, Parallel(ab, cd))
        r = solve!(s)
        @test r.status == :ok && r.redundant == [p]
        delete!(s, p)

        # contradiction: reported, geometry left unchanged
        before = copy(s.x)
        h = constrain!(s, Horizontal(da))
        r = solve!(s)
        @test r.status == :conflict && h in r.conflicting
        @test s.x == before
        delete!(s, h)
        # impossible dimension (nonlinear infeasibility)
        k = constrain!(s, Distance(a, c, 10))
        r = solve!(s)
        @test r.status == :conflict && k in r.conflicting
        @test s.x == before
        r = solve!(s; rollback = false)
        @test s.x != before
        delete!(s, k)
        @test solve!(s).status == :ok

        # dimensions can be edited
        v = constraints(s; on = ab)
        dist = only(filter(i -> s[i] isa Distance, v))
        @test value(s, dist) == 40u"mm"
        value!(s, dist, 5u"cm")
        solve!(s)
        @test qapprox(coordinates(s, c), (50, 20) .* u"mm")
        @test_throws ArgumentError value!(s, first(constraints(s; on = bc)), 3)

        u, _, _ = rectangle(; fix = false)
        @test solve!(u).dof == 2
        @test all(==(:under), values(constrained_status(u)))
    end

    @testset "degrees of freedom" begin
        s = Sketch()
        p = point!(s, 1, 2)
        @test dof(s) == 2
        segment!(s, p, (3, 4))
        circle!(s, (0, 0), 1)
        line!(s, (5, 5), 0.3)
        arc!(s, (0, 0), 2, 0, 1)
        @test dof(s) == 4 + 3 + 3 + 5   # the arc end point is bound to the circle
        constrain!(s, Fix(p))
        @test dof(s) == 13
    end

    @testset "constraint types" begin
        s = Sketch()
        p, q = point!(s, 1, 1), point!(s, 4, 3)
        seg = segment!(s, (0, 0), (10, 1))
        seg2 = segment!(s, (2, 5), (9, 8))
        circ = circle!(s, (20, 5), 3)
        circ2 = circle!(s, (30, 9), 2)
        constrain!(s, Coincident(p, endpoints(s, seg2)[1]), PointOn(q, circ), Parallel(seg, seg2),
                   Equal(circ, circ2), HorizontalDistance(p, q, 7), VerticalDistance(p, q, -2))
        @test solve!(s).status == :ok && satisfied(s)
        @test coordinates(s, p) == coordinates(s, endpoints(s, seg2)[1])
        @test abs(_wedge(direction(s, seg), direction(s, seg2))) < 1e-9
        @test radius(s, circ) ≈ radius(s, circ2)

        m = point!(s, 0, 0)
        ax = line!(s, (0, 0), π / 3)
        r1, r2 = point!(s, 5, 1), point!(s, 1, 6)
        constrain!(s, Midpoint(m, seg), Symmetry(r1, r2, ax), Perpendicular(seg, segment!(s, (0, 10), (1, 13))),
                   Collinear(seg2, segment!(s, (20, 20), (25, 22))), Diameter(circ2, 5), Concentric(circ, circle!(s, (21, 6), 1)))
        r = solve!(s)
        @test r.status == :ok && satisfied(s)
        @test radius(s, circ2) ≈ 2.5u"mm"
        @test qapprox(midpoint(s, seg), coordinates(s, m))
        # the reflection of r1 in the axis is r2
        P = CliffordGeometry.PGA2D
        @test all(isapprox.(P.coordinates(P.reflect(pga(s, r1), pga(s, ax))), ustrip.(u"mm", coordinates(s, r2)); atol = 1e-8))

        @test_throws ArgumentError Tangent(seg, seg2)
        @test_throws ArgumentError Equal(seg, circ)
        @test_throws ArgumentError constrain!(s, Distance(p, q, -1))
        @test_throws ArgumentError constrain!(s, Radius(circ, 0))
        @test_throws ArgumentError constrain!(s, Horizontal(p, nothing))
        @test_throws KeyError constrain!(s, Coincident(p, PointId(999)))

        # inches in a millimetre sketch
        constrain!(s, Distance(endpoints(s, seg)..., 1u"inch"))
        solve!(s)
        @test length(s, seg) ≈ 25.4u"mm"
    end

    @testset "angles" begin
        s = Sketch()
        l1 = segment!(s, (0, 0), (10, 0))
        l2 = segment!(s, (0, 0), (-8, -3))       # about 200° from l1
        constrain!(s, Fix(l1), Fix(endpoints(s, l2)[1]), Angle(l1, l2, 30u"°"))
        @test solve!(s).status == :ok
        @test angle(s, l2) ≈ (π / 6) * u"rad"    # not the opposite direction 210°

        v, a, b = point!(s, 0, 0), point!(s, 5, 0), point!(s, 0, 5)
        constrain!(s, Fix(v), Fix(a), Angle(a, v, b, -45u"°"), Distance(v, b, 5))
        @test solve!(s).status == :ok
        @test qapprox(coordinates(s, b), (5 / √2, -5 / √2) .* u"mm")
        @test_throws ArgumentError constrain!(s, Angle(a, nothing, b, 1.0))
    end

    @testset "tangency" begin
        s = Sketch()
        base = segment!(s, (-10, 0), (10, 0))
        back = segment!(s, (10, -20), (-10, -20))    # oriented right to left
        c1, c2 = circle!(s, (0, 8), 5), circle!(s, (0, -14), 3)
        constrain!(s, Fix(base), Fix(back), Radius(c1, 5), Radius(c2, 3))
        t1 = constrain!(s, Tangent(base, c1))
        t2 = constrain!(s, Tangent(back, c2))
        @test s[t1].sense == 1 && s[t2].sense == -1
        @test solve!(s).status == :ok
        # each circle stays on its side of its line
        @test coordinates(s, center(s, c1))[2] ≈ 5u"mm"
        @test coordinates(s, center(s, c2))[2] ≈ -17u"mm"
        @test LSG.istangent(cycle(s, c1), cycle(s, base))

        # internal and external tangency of circles, chosen from the configuration
        u = Sketch()
        big = circle!(u, (0, 0), 10)
        inner, outer = circle!(u, (3, 0), 4), circle!(u, (15, 0), 3)
        constrain!(u, Fix(big), Radius(inner, 4), Radius(outer, 3), Horizontal(center(u, big), center(u, inner)),
                   Horizontal(center(u, big), center(u, outer)))
        ti, to = constrain!(u, Tangent(big, inner), Tangent(big, outer))
        @test u[ti].sense == 1 && u[to].sense == -1
        @test solve!(u).status == :ok
        @test qapprox(coordinates(u, center(u, inner)), (6, 0) .* u"mm"; atol = 1e-8u"mm")
        @test qapprox(coordinates(u, center(u, outer)), (13, 0) .* u"mm"; atol = 1e-8u"mm")
        @test_throws ArgumentError Tangent(big, inner; sense = :sideways)
    end

    @testset "arcs" begin
        s = Sketch()
        a = arc!(s, (0, 0), (5, 0), (0, 7))     # end point off the circle
        @test solve!(s).status == :ok
        e1, e2 = endpoints(s, a)
        @test hypot((coordinates(s, e2) .- coordinates(s, center(s, a)))...) ≈ radius(s, a)
        seg = segment!(s, e2, (-10, 5))
        constrain!(s, Tangent(seg, a), Fix(center(s, a)), Radius(a, 5))
        @test solve!(s).status == :ok
        @test LSG.istangent(cycle(s, a), cycle(s, seg)) || LSG.istangent(cycle(s, a), LSG.flip(cycle(s, seg)))
    end

    @testset "dragging" begin
        s = Sketch()
        c = circle!(s, (0, 0), 5)
        p = point!(s, 5, 0)
        constrain!(s, Fix(c), PointOn(p, c))
        r = drag!(s, p, (0, 20))
        @test r.status == :ok
        @test qapprox(coordinates(s, p), (0, 5) .* u"mm"; atol = 1e-6u"mm")
        free = point!(s, 1, 1)
        drag!(s, free, (7u"mm", 8u"mm"))
        @test coordinates(s, free) == (7.0u"mm", 8.0u"mm")

        t, (a, b, cc, d), _ = rectangle()
        solve!(t)
        before = coordinates(t, cc)
        drag!(t, cc, (60, 30))
        @test qapprox(coordinates(t, cc), before; atol = 1e-8u"mm")
    end

    @testset "long chains" begin
        # a chain of distance and angle constraints curls up by four radians; a monotone
        # Levenberg–Marquardt crawls here, minimum-norm Gauss–Newton converges quickly
        s = Sketch()
        prev = point!(s, 0, 0)
        constrain!(s, Fix(prev))
        segs = SegmentId[]
        for i in 1:40
            q = point!(s, 10i + 0.3, 2sin(i))
            push!(segs, segment!(s, prev, q))
            constrain!(s, Distance(segs[end], 10))
            i > 1 && constrain!(s, Angle(segs[end-1], segs[end], 0.1))
            prev = q
        end
        r = solve!(s)
        @test r.status == :ok && r.dof == 1 && r.iterations < 30
        @test all(length(s, l) ≈ 10u"mm" for l in segs)
        # dragging the free end swings the chain; everything else follows
        @test drag!(s, prev, (0, 100)).status == :ok
        @test all(length(s, l) ≈ 10u"mm" for l in segs)
        @test satisfied(s)
    end

    @testset "dragging moves dependents" begin
        s = Sketch()
        a, b = point!(s, 0, 0), point!(s, 10, 0)
        ab = segment!(s, a, b)
        c = circle!(s, (5, 3), 3)
        constrain!(s, Fix(a), Distance(ab, 10), Tangent(ab, c), Radius(c, 3), Midpoint(point!(s, 5, 0), ab))
        solve!(s)
        @test drag!(s, b, (0, 20)).status == :ok
        @test qapprox(coordinates(s, b), (0, 10) .* u"mm"; atol = 1e-6u"mm")
        # the circle stayed tangent on the same side of the rotated segment
        @test LSG.istangent(cycle(s, c), cycle(s, ab))
    end

    @testset "deleting entities removes their constraints" begin
        s, (a, b, c, d), (ab, bc, cd, da) = rectangle()
        n = length(constraints(s))
        @test length(constraints(s; on = ab)) == 2
        delete!(s, ab)
        @test length(constraints(s)) == n - 2
    end

    @testset "json" begin
        s, (a, b, c, d), (ab, bc, cd, da) = rectangle()
        circ = circle!(s, (10, 8), 4)
        constrain!(s, Tangent(ab, circ), Tangent(da, circ), Angle(a, b, c, -π / 2), Horizontal(a, b), Symmetry(a, b, line!(s, (20, 0), π / 2)))
        @test solve!(s).status == :ok
        t = read_json(IOBuffer(sprint(write_json, s)))
        @test todict(t) == todict(s)
        @test [typeof(t[i]) for i in constraints(t)] == [typeof(s[i]) for i in constraints(s)]
        @test solve!(t).status == :ok
        bad = todict(s)
        bad["constraints"][1]["type"] = "Bogus"
        @test_throws ArgumentError fromdict(bad)
    end
end
