xy(s, p) = ustrip.(u"mm", coordinates(s, p))

@testset "operations" begin
    @testset "split" begin
        s = Sketch()
        seg = segment!(s, (0, 0), (10, 0))
        a, b = split!(s, seg, (4, 1))
        @test a == seg && endpoints(s, a)[2] == endpoints(s, b)[1]
        @test length(s, a) ≈ 4u"mm" && length(s, b) ≈ 6u"mm"
        @test any(i -> s[i] isa Collinear, constraints(s; on = b))
        arc = arc!(s, (0, 0), 5, 0, π)
        a1, a2 = split!(s, arc, (0, 7))
        @test sweep(s, a1) ≈ (π / 2) * u"rad" && sweep(s, a2) ≈ (π / 2) * u"rad"
        @test center(s, a1) == center(s, a2)
        @test solve!(s).status == :ok
    end

    @testset "trim" begin
        s = Sketch()
        h = segment!(s, (0, 0), (10, 0))
        v1, v2 = segment!(s, (3, -2), (3, 2)), segment!(s, (7, -2), (7, 2))
        pieces = trim!(s, h, (5, 0))
        @test length(pieces) == 2
        @test qapprox(coordinates(s, endpoints(s, pieces[1])[2]), (3, 0) .* u"mm")
        @test qapprox(coordinates(s, endpoints(s, pieces[2])[1]), (7, 0) .* u"mm")
        @test count(i -> s[i] isa PointOn, constraints(s)) == 2
        # trimming an end
        h2 = segment!(s, (0, 1), (10, 1))
        @test trim!(s, h2, (1, 1)) == [h2]
        @test qapprox(coordinates(s, endpoints(s, h2)[1]), (3, 1) .* u"mm")
        # a piece without inner intersections is removed
        @test isempty(trim!(s, pieces[1], (1, 0)))
        # nothing left to cut against: deleted
        u = Sketch()
        lone = segment!(u, (0, 0), (1, 0))
        @test isempty(trim!(u, lone, (0.5, 0))) && !haskey(u, lone)
        # a circle becomes an arc; its constraints move along
        c = circle!(u, (0, 0), 5)
        segment!(u, (-10, 0), (10, 0))
        constrain!(u, Radius(c, 5))
        arc = only(trim!(u, c, (0, 5)))
        @test arc isa ArcId && !haskey(u, c)
        @test sweep(u, arc) ≈ π * u"rad"
        @test qapprox(midpoint(u, arc), (0, -5) .* u"mm")
        @test any(i -> u[i] isa Radius, constraints(u; on = arc))
        @test solve!(u).status == :ok
        @test_throws ArgumentError trim!(u, circle!(u, (0, 50), 1), (0, 51))
    end

    @testset "extend" begin
        s = Sketch()
        h = segment!(s, (0, 0), (4, 0))
        wall = segment!(s, (10, -5), (10, 5))
        segment!(s, (20, -5), (20, 5))
        extend!(s, h, (3, 0))
        @test qapprox(coordinates(s, endpoints(s, h)[2]), (10, 0) .* u"mm")
        @test any(i -> s[i] isa PointOn && s[i].c == wall, constraints(s))
        arc = arc!(s, (0, 0), 5, 0, π / 4)
        segment!(s, (-3, -10), (-3, 10))
        extend!(s, arc, (4, 4))
        @test qapprox(coordinates(s, endpoints(s, arc)[2]), (-3, 4) .* u"mm")
        @test_throws ArgumentError extend!(s, segment!(s, (100, 100), (101, 100)), (101, 100))
    end

    @testset "fillet and chamfer" begin
        s = Sketch()
        a, b, c = point!(s, 0, 0), point!(s, 40, 0), point!(s, 40, 25)
        ab, bc = segment!(s, a, b), segment!(s, b, c)
        constrain!(s, Fix(a), Horizontal(ab), Vertical(bc), Distance(a, b, 40), Distance(b, c, 25))
        arc, rc = fillet!(s, ab, bc; radius = 5)
        @test qapprox(coordinates(s, center(s, arc)), (35, 5) .* u"mm")
        @test sweep(s, arc) ≈ (π / 2) * u"rad"
        @test isconstruction(s, b) && haskey(s, b)             # virtual corner kept
        r = solve!(s)
        @test r.status == :ok && r.dof == 0 && isempty(r.redundant)
        value!(s, rc, 8)
        @test solve!(s).status == :ok
        @test qapprox(coordinates(s, center(s, arc)), (32, 8) .* u"mm"; atol = 1e-8u"mm")
        @test LSG.istangent(cycle(s, arc), cycle(s, ab)) || LSG.istangent(cycle(s, arc), LSG.flip(cycle(s, ab)))
        @test_throws ArgumentError fillet!(s, ab, bc; radius = 5)       # no longer share an end point

        t = Sketch()
        p, q, r2 = point!(t, 0, 0), point!(t, 10, 0), point!(t, 10, 10)
        e1, e2 = segment!(t, p, q), segment!(t, q, r2)
        @test_throws ArgumentError fillet!(t, e1, e2; radius = 50)
        seg, (d1, d2) = chamfer!(t, e1, e2; distance = 2, distance2 = 3)
        @test qapprox(coordinates(t, endpoints(t, seg)[1]), (8, 0) .* u"mm")
        @test qapprox(coordinates(t, endpoints(t, seg)[2]), (10, 3) .* u"mm")
        constrain!(t, Fix(p), Fix(r2), Horizontal(e1), Vertical(e2))
        value!(t, d1, 4)
        @test solve!(t).status == :ok
        @test qapprox(coordinates(t, endpoints(t, seg)[1]), (6, 0) .* u"mm"; atol = 1e-8u"mm")

        # segment–arc fillet
        u = Sketch()
        m, a0, a1 = point!(u, 0, 0), point!(u, 10, 0), point!(u, 0, 10)
        arc0 = arc!(u, m, a0, a1)
        seg0 = segment!(u, (20, 0), a0)
        farc, _ = fillet!(u, seg0, arc0; radius = 2)
        @test LSG.istangent(cycle(u, farc), cycle(u, arc0)) || LSG.istangent(cycle(u, farc), LSG.flip(cycle(u, arc0)))
        @test solve!(u).status == :ok
    end

    @testset "mirror and patterns" begin
        s = Sketch()
        axis = line!(s, (0, 0), π / 2)
        on = point!(s, 0, 5)
        seg = segment!(s, on, (4, 1))
        arc = arc!(s, (6, 0), 2, 0, π / 2)
        circ = circle!(s, (3, 3), 1)
        ms, ma, mc = mirror!(s, [seg, arc, circ], axis)
        @test endpoints(s, ms)[1] == on                           # shared on the axis
        @test qapprox(coordinates(s, endpoints(s, ms)[2]), (-4, 1) .* u"mm")
        @test sweep(s, ma) ≈ -sweep(s, arc)
        @test radius(s, mc) == radius(s, circ)
        @test solve!(s).status == :ok
        # the copy follows the original
        constrain!(s, Fix(axis), Fix(endpoints(s, seg)[2], [7.0, 2.0]))
        solve!(s)
        @test qapprox(coordinates(s, endpoints(s, ms)[2]), (-7, 2) .* u"mm"; atol = 1e-8u"mm")

        t = Sketch()
        c = circle!(t, (10, 0), 1)
        copies = linear_pattern!(t, [c], (5, 0), 3)
        @test length(copies) == 2
        @test qapprox(coordinates(t, center(t, only(copies[2]))), (20, 0) .* u"mm")
        rot = circular_pattern!(t, [c], (0, 0), 4)
        @test qapprox(coordinates(t, center(t, only(rot[1]))), (0, 10) .* u"mm"; atol = 1e-9u"mm")
        half = circular_pattern!(t, [c], (0, 0), 3; angle = 180u"°")
        @test qapprox(coordinates(t, center(t, only(half[2]))), (-10, 0) .* u"mm"; atol = 1e-9u"mm")
        l = line!(t, (0, 0), 0)
        @test angle(t, only(circular_pattern!(t, [l], (0, 0), 4)[1])) ≈ (π / 2) * u"rad"
    end

    @testset "tangent constructions" begin
        s = Sketch()
        c1, c2 = circle!(s, (0, 0), 3), circle!(s, (20, 0), 5)
        @test length(tangent_lines(s, c1, c2)) == 4
        p = point!(s, 0, 10)
        @test length(tangent_lines(s, p, c1)) == 2
        seg = tangent_line!(s, c1, c2; near = (10, 5))
        @test all(q -> q[2] > 0u"mm", coordinates.(Ref(s), endpoints(s, seg)))
        constrain!(s, Fix(c1), Fix(c2))
        r = solve!(s)
        @test r.status == :ok && isempty(r.redundant)
        @test dof(s) == 2 + 0                                     # only the free point p
        @test drag!(s, endpoints(s, seg)[1], (0, 10)).status == :ok
        @test all(q -> q[2] > 0u"mm", coordinates.(Ref(s), endpoints(s, seg)))

        u = Sketch()
        a, b, c = circle!(u, (-4, 0), 1), circle!(u, (4, 0), 1), circle!(u, (0, 6), 1)
        @test length(tangent_circles(u, a, b, c)) == 8
        q = point!(u, 0, -3)
        l = line!(u, (0, -6), 0)
        @test !isempty(tangent_circles(u, a, q, l))
        circ = tangent_circle!(u, a, b, c; near = (0, 1.5))
        constrain!(u, Fix(a), Fix(b), Fix(c))
        @test solve!(u).status == :ok
        @test all(x -> LSG.istangent(cycle(u, circ), cycle(u, x)) || LSG.istangent(cycle(u, circ), LSG.flip(cycle(u, x))), (a, b, c))
    end
end
