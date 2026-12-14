function lshape()
    s = Sketch()
    p = [point!(s, x, y) for (x, y) in ((0, 0), (60, 0), (60, 20), (25, 20), (25, 45), (0, 45))]
    segs = [segment!(s, p[i], p[mod1(i + 1, 6)]) for i in 1:6]
    s, p, segs
end

@testset "topology" begin
    s, p, segs = lshape()
    ps = profiles(s)
    @test length(ps) == 1 && ps[1].closed && length(ps[1].shapes) == 6
    @test area(ps[1]) ≈ 1825u"mm^2"
    # each shape remembers its entity: a stable name for what is made from it
    @test sort(ps[1].tags) == sort([string(id.n) for id in segs])
    c = circle!(s, (10, 10), 3)
    @test only(p.tags for p in profiles(s) if length(p.shapes) == 1) == [string(c.n)]
    @test area(ps[1]; signed = true) ≈ 1825u"mm^2"           # counterclockwise
    @test perimeter(ps[1]) ≈ 210u"mm"
    # centroid of the L: rectangles 60×20 at (30, 10) and 25×25 at (12.5, 32.5)
    @test all(isapprox.(centroid(ps[1]), ((1200 * 30 + 625 * 12.5) / 1825, (1200 * 10 + 625 * 32.5) / 1825) .* u"mm"))

    # a fillet on the concave corner adds r²(1 - π/4); arcs integrate exactly
    arc, _ = fillet!(s, segs[3], segs[4]; radius = 8)
    L = only(profiles(s))
    @test area(L) ≈ (1825 + 64 * (1 - π / 4))u"mm^2"
    @test perimeter(L) ≈ (210 - 16 + 4π)u"mm"

    # holes and islands
    circle!(s, (10, 10), 3)
    circle!(s, (45, 10), 6)
    circle!(s, (45, 10), 2)
    rs = regions(s)
    @test length(rs) == 2
    outer = only(filter(r -> length(r.holes) == 2, rs))
    @test area(outer) ≈ (1825 + 64 * (1 - π / 4) - 9π - 36π)u"mm^2"
    @test (5, 5) in outer && !((10, 10) in outer) && !((45, 10) in outer) && !((50, 40) in outer)
    island = only(filter(r -> isempty(r.holes), rs))
    @test (45u"mm", 10u"mm") in island
    @test all(isapprox.(centroid(island), (45, 10) .* u"mm"))
    @test winding(L, (5, 5)) == 1 && winding(L, (100, 5)) == 0

    # open chains and branches
    t = Sketch()
    a, b, c = point!(t, 0, 0), point!(t, 1, 0), point!(t, 1, 1)
    segment!(t, a, b); segment!(t, b, c)
    op = only(profiles(t))
    @test !op.closed && length(op.shapes) == 2
    @test_throws ArgumentError area(op)
    segment!(t, b, (2, 0))                                    # a branch at b
    @test length(profiles(t)) == 3
    @test isempty(regions(t))
    # construction geometry is ignored by default
    u = Sketch()
    circle!(u, (0, 0), 1; construction = true)
    @test isempty(profiles(u)) && length(profiles(u; construction = true)) == 1
end

@testset "offsets" begin
    s, p, segs = lshape()
    arc, _ = fillet!(s, segs[3], segs[4]; radius = 8)
    L = only(profiles(s))
    A, P = ustrip(area(L)), ustrip(perimeter(L))
    # round outward offsets of a closed profile obey Steiner's formula A + P d + π d²
    for d in (1, 2.5)
        o = offset(L, d)
        @test o.closed && area(o) ≈ (A + P * d + π * d^2)u"mm^2"
        @test perimeter(o) ≈ (P + 2π * d)u"mm"
    end
    # a mitered offset keeps the corners sharp
    m = offset(L, 2; join = :miter)
    @test length(m.shapes) == 7 && area(m) > area(offset(L, 2))
    # inward: the concave fillet grows from 8 to 10
    i = offset(L, -2u"mm")
    @test any(sh -> sh isa ArcShape && sh.radius ≈ 10, i.shapes)
    @test area(i) < area(L)
    # reversing the profile does not change the meaning of the sign
    rev = Profile(reverse(Sketch2D._reverse.(L.shapes)), true, L.unit)
    @test area(offset(rev, 2)) ≈ area(offset(L, 2))
    # circles and open chains
    c = Sketch2D.profiles([CircleShape((0.0, 0.0), 3.0)], u"mm")[1]
    @test area(offset(c, 1)) ≈ 16π * u"mm^2"
    @test isempty(offset(c, -5).shapes)
    open = Sketch2D.profiles([SegmentShape((0.0, 0.0), (10.0, 0.0)), SegmentShape((10.0, 0.0), (10.0, 10.0))], u"mm")[1]
    o = offset(open, 1)                                     # to the right: outside of the left turn
    @test !o.closed && length(o.shapes) == 3 && o.shapes[1] == SegmentShape((0.0, -1.0), (10.0, -1.0))

    # live offset feature
    f = offset(s, [segs; arc], 3)
    g = geometry(s, f)
    @test area(Profile(g, true, u"mm")) ≈ (A + 3P + 9π)u"mm^2"
    move!(s, p[2], 70, 0)
    move!(s, p[3], 70, 20)
    @test area(Profile(geometry(s, f), true, u"mm")) ≈ ((A + 200) + 3(P + 20) + 9π)u"mm^2"
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test geometry(t, f) == geometry(s, f)
    @test_throws ArgumentError offset(s, segs, 1; join = :bevel)
end

@testset "dxf" begin
    s, p, segs = lshape()
    fillet!(s, segs[3], segs[4]; radius = 8)
    circle!(s, (10, 10), 3)
    line!(s, (0, 0), 1.0)
    arc!(s, (0, 0), 5, 0, π / 2; ccw = false, construction = true)
    offset(s, segs[1:2], 1)
    str = sprint(write_dxf, s)
    @test startswith(str, "0\nSECTION\n2\nHEADER")
    @test occursin("\$INSUNITS\n70\n4\n", str)
    @test count("\nLINE\n", str) == 6 + 2                    # sketch + offset feature
    @test count("\nARC\n", str) == 1 + 1                     # fillet + round join
    @test count("\nCIRCLE\n", str) == 1
    @test !occursin("CONSTRUCTION", str)
    @test occursin("CONSTRUCTION", sprint((io, s) -> write_dxf(io, s; construction = true), s))
    @test count("\nLINE\n", sprint((io, s) -> write_dxf(io, s; features = false), s)) == 6
    @test endswith(str, "0\nEOF\n")
    # a clockwise arc is written counterclockwise from its end to its start
    t = Sketch()
    arc!(t, (0, 0), 1, 0, -π / 2; ccw = false)
    @test occursin("50\n270.0\n51\n0.0\n", sprint(write_dxf, t))
end
