@testset "document" begin
    s = Sketch()
    a = point!(s, 0, 0)
    b = point!(s, 4u"cm", 30u"mm")
    @test coordinates(s, b) == (40.0u"mm", 30.0u"mm")
    ab = segment!(s, a, b)
    @test ab isa SegmentId && kind(ab) == :segment
    @test length(s, ab) ≈ 50u"mm"
    @test endpoints(s, ab) == (a, b)
    @test midpoint(s, ab) == (20.0u"mm", 15.0u"mm")
    @test all(direction(s, ab) .≈ (0.8, 0.6))

    @test_throws ArgumentError Sketch(; unit = u"s")
    @test_throws Unitful.DimensionError point!(s, 1u"s", 0)

    c = circle!(s, (10, 10), 5)
    @test radius(s, c) == 5u"mm"
    @test length(s, c) ≈ 10π * u"mm"
    radius!(s, c, 0.5u"cm")
    @test radius(s, c) ≈ 5u"mm"
    @test_throws ArgumentError circle!(s, a, 0)
    @test isconstruction(s, center(s, c))

    l = line!(s, a, 30u"°")
    @test isconstruction(s, l)
    @test angle(s, l) ≈ (π / 6) * u"rad"
    angle!(s, l, π / 4)
    @test all(direction(s, l) .≈ (√0.5, √0.5))

    ccw = arc!(s, (0, 0), 2, 0, 3π / 2)
    cw = arc!(s, (0, 0), 2, 0, 3π / 2; ccw = false)
    @test sweep(s, ccw) ≈ (3π / 2) * u"rad"
    @test sweep(s, cw) ≈ (-π / 2) * u"rad"
    @test length(s, cw) ≈ π * u"mm"
    @test qapprox(midpoint(s, ccw), (-√2, √2) .* u"mm")
    @test qapprox(midpoint(s, cw), (√2, -√2) .* u"mm")

    move!(s, b, 3, 4)
    @test length(s, ab) ≈ 5u"mm"

    # deletion respects dependencies
    @test dependents(s, a) == Id[ab, l]
    @test_throws ArgumentError delete!(s, a)
    delete!(s, a; cascade = true)
    @test !haskey(s, a) && !haskey(s, ab) && !haskey(s, l) && haskey(s, b)
    @test_throws KeyError s[ab]
    @test_throws KeyError segment!(s, a, b)

    construction!(s, c)
    @test isconstruction(s, c)
    @test entities(s; kind = :arc) == Id[ccw, cw]
    @test sprint(show, ccw) == "arc#$(ccw.n)"
    @test occursin("2 arcs", sprint(show, s))

    t = Sketch(; unit = u"inch")
    @test coordinates(t, point!(t, 25.4u"mm", 1))[1] ≈ 1u"inch"
end
