@testset "features" begin
    s = Sketch()
    a, b, c = point!(s, 0, 0), point!(s, 40, 0), point!(s, 40, 25)
    ab, bc = segment!(s, a, b), segment!(s, b, c)
    f = fillet(s, ab, bc; radius = 5)
    g = geometry(s, f)
    @test g[1] == SegmentShape((0.0, 0.0), (35.0, 0.0))
    @test g[2].center == (35.0, 5.0) && g[2].sweep ≈ π / 2
    @test g[3] == SegmentShape((40.0, 5.0), (40.0, 25.0))
    @test length(s.entities) == 5                     # nothing added to the sketch

    # live: follows edits and solves
    move!(s, c, 40, 50)
    @test geometry(s, f)[3].b == (40.0, 50.0)
    constrain!(s, Fix(b), Vertical(bc), Distance(b, c, 30))
    solve!(s)
    @test geometry(s, f)[3].b[2] ≈ 30
    # undefined when the fillet no longer fits
    move!(s, c, 40, 2)
    @test geometry(s, f) === nothing
    move!(s, c, 40, 25)
    @test geometry(s, f) !== nothing

    ch = chamfer(s, ab, bc; distance = 2)
    segapprox(g, a, b) = g isa SegmentShape && all(isapprox.(g.a, a; atol = 1e-9)) && all(isapprox.(g.b, b; atol = 1e-9))
    @test segapprox(geometry(s, ch)[2], (38, 0), (40, 2))

    # chained: mirror a fillet feature together with an entity
    axis = line!(s, (0, 0), π / 2)
    m = mirror(s, [f, ab], axis)
    gm = geometry(s, m)
    @test length(gm) == 4
    @test gm[2] isa ArcShape && gm[2].center[1] ≈ -35 && gm[2].sweep ≈ -π / 2
    @test segapprox(gm[4], (0, 0), (-40, 0))

    circ = circle!(s, (10, 10), 1)
    lp = linear_pattern(s, [circ], (3, 0), 4)
    @test [sh.center[1] for sh in geometry(s, lp)] ≈ [13, 16, 19]
    cp = circular_pattern(s, [circ], a, 4)
    @test length(geometry(s, cp)) == 3
    @test all(isapprox.(geometry(s, cp)[1].center, (-10, 10); atol = 1e-12))
    move!(s, a, 1, 0)
    @test all(isapprox.(geometry(s, cp)[1].center, (-9, 9); atol = 1e-12))
    move!(s, a, 0, 0)

    @test shape(s, circ) == CircleShape((10.0, 10.0), 1.0)
    @test_throws ArgumentError fillet(s, ab, circ |> _ -> segment!(s, (0, 5), (5, 5)); radius = 1)

    # JSON and SVG
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test todict(t) == todict(s)
    @test geometry(t, m) == geometry(s, m)
    str = svg(s)
    @test occursin("data-feature=\"$(m.n)\"", str)
    @test !occursin("data-feature", svg(s; features = false))

    # deleting sources removes dependent features, recursively
    delete!(s, bc; cascade = true)
    @test !haskey(s, f) && !haskey(s, ch) && !haskey(s, m)
    @test haskey(s, lp)
    delete!(s, lp)
    @test features(s) == [cp]
end
