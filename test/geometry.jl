@testset "geometry" begin
    s = Sketch()
    ab = segment!(s, (0, 0), (40, 0))
    c = circle!(s, (20, 0), 15)
    arc = arc!(s, (20, 0), 10, 0, π / 2)
    l = line!(s, (0, 0), π / 6)

    @test qapprox(sort(intersections(s, ab, c)), [(5, 0), (35, 0)] .|> p -> p .* u"mm")
    @test qapprox(intersections(s, ab, arc), [(30, 0) .* u"mm"])
    # the line touches the arc's circle at 120°, outside the arc's sweep
    @test isempty(intersections(s, l, arc))
    t = circle!(s, (20, 0), 10)
    @test qapprox(intersections(s, l, t), [(15, 5√3) .* u"mm"]; atol = 1e-6u"mm")

    # segments: intersection restricted to their extent
    cd = segment!(s, (10, -5), (10, 5))
    ef = segment!(s, (50, -5), (50, 5))
    @test qapprox(intersections(s, ab, cd), [(10, 0) .* u"mm"])
    @test isempty(intersections(s, ab, ef))
    @test isempty(intersections(s, ab, segment!(s, (0, 1), (40, 1))))   # parallel

    # circles: two points, tangent, disjoint, concentric
    c1 = circle!(s, (0, 0), 2)
    @test length(intersections(s, c1, circle!(s, (3, 0), 2))) == 2
    @test qapprox(intersections(s, c1, circle!(s, (5, 0), 3)), [(2, 0) .* u"mm"]; atol = 1e-6u"mm")
    @test isempty(intersections(s, c1, circle!(s, (10, 0), 1)))
    @test isempty(intersections(s, c1, circle!(s, (0, 0), 1)))
    @test isempty(intersections(s, c1, c1))

    # arcs against arcs
    a1 = arc!(s, (0, 0), 5, 0, π)
    a2 = arc!(s, (6, 0), 5, π / 2, 3π / 2)
    @test qapprox(intersections(s, a1, a2), [(3, 4) .* u"mm"])

    # GA conversions and oriented tangency
    u = Sketch()
    base = segment!(u, (-10, 0), (10, 0))
    back = segment!(u, (10, 0), (-10, 0))
    wheel = circle!(u, (0, 5), 5)
    @test LSG.istangent(cycle(u, wheel), cycle(u, base))
    @test !LSG.istangent(cycle(u, wheel), cycle(u, back))
    @test LSG.istangent(cycle(u, arc!(u, (0, 5), 5, π, 2π; ccw = false)), cycle(u, back))
    @test CliffordGeometry.PGA2D.coordinates(meet(pga(u, base), pga(u, segment!(u, (3, -1), (3, 1))))) == (3.0, 0.0)
    @test radius(cga(u, wheel)) ≈ 5

    # nearest points and picking
    @test qapprox(closest_point(s, arc, (0, -5)), (20, 10) .* u"mm")
    @test qapprox(closest_point(s, arc, (40, 20)), (20 + 5√2, 5√2) .* u"mm")
    @test qapprox(closest_point(s, ab, (-3, 4)), (0, 0) .* u"mm")
    @test distance(s, c, (20, 0)) ≈ 15u"mm"
    @test distance(s, l, (0, 2u"cm")) ≈ 10√3 * u"mm"
    q = Sketch()
    p = point!(q, 0, 0)
    seg = segment!(q, p, (10, 0))
    @test hit(q, (0.1, 0.05); tolerance = 0.5) == p
    @test hit(q, (5, 0.2); tolerance = 0.5) == seg
    @test hit(q, (5, 3); tolerance = 0.5) === nothing

    @test boundingbox(Sketch()) === nothing
    bb = boundingbox(s; construction = false)
    @test qapprox(bb[1], (-5, -15) .* u"mm") && qapprox(bb[2], (50, 15) .* u"mm")   # segment ef at x = 50
end
