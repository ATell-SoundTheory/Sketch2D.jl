@testset "io" begin
    s = Sketch(; unit = u"cm")
    a = point!(s, 0, 0)
    seg = segment!(s, a, (4, 0))
    circle!(s, (2, 1), 0.5; construction = true)
    arc!(s, (2, 0), 2, 0, π; ccw = false)
    l = line!(s, a, π / 3)
    delete!(s, l)                      # leaves a gap in the ids
    p = point!(s, 1, 1)

    t = read_json(IOBuffer(sprint(write_json, s)))
    @test t.unit == u"cm"
    @test todict(t) == todict(s)
    @test entities(t) == entities(s)
    @test coordinates(t, p) == coordinates(s, p)
    @test point!(t, 0, 0).n == point!(s, 0, 0).n   # id counter restored
    @test_throws ArgumentError fromdict(Dict("format" => "other"))
    bad = todict(s)
    bad["version"] = 99
    @test_throws ArgumentError fromdict(bad)
    bad = todict(s)
    push!(bad["entities"], Dict{String,Any}("id" => 100, "type" => "segment", "start" => 1, "end" => 77))
    @test_throws ArgumentError fromdict(bad)

    path = tempname() * ".json"
    write_json(path, s)
    @test todict(read_json(path)) == todict(s)
    rm(path)

    str = svg(s)
    @test startswith(str, "<svg") && endswith(strip(str), "</svg>")
    @test count("<path", str) == 1                  # the arc
    @test occursin("stroke-dasharray", str)          # the construction circle
    @test !occursin("stroke-dasharray", svg(s; construction = false))
    @test occursin("data-id=\"$(seg.n)\"", str)
    @test !occursin("<g stroke=\"none\">", svg(s; points = false))
    # a clockwise lower half arc drawn with SVG's positive sweep flag after the y flip
    @test occursin(r"A [\d.]+ [\d.]+ 0 0 1", str)
    @test occursin("<svg", svg(Sketch()))
    # entities referring to points created after them (e.g. after a fillet)
    u = Sketch()
    a, b, c = point!(u, 0, 0), point!(u, 10, 0), point!(u, 10, 10)
    e1, e2 = segment!(u, a, b), segment!(u, b, c)
    fillet!(u, e1, e2; radius = 2)
    @test todict(read_json(IOBuffer(sprint(write_json, u)))) == todict(u)
end
