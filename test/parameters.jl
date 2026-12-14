@testset "parameters" begin
    s = Sketch()
    a, b, c = point!(s, 0, 0), point!(s, 40, 3), point!(s, 40, 20)
    ab, bc = segment!(s, a, b), segment!(s, b, c)
    constrain!(s, Fix(a), Horizontal(ab), Perpendicular(ab, bc))
    parameter!(s, "width", "80")
    parameter!(s, "wall", "width / 10")
    d1 = constrain!(s, Distance(ab, "width - 2*wall"))
    d2 = constrain!(s, Distance(bc, "$(dimname(s, d1)) / 2 + 1 inch"))
    @test solve!(s).status == :ok
    @test value(s, d1) ≈ 64u"mm" && value(s, d2) ≈ 57.4u"mm"
    @test distance(s, b, coordinates(s, c)) ≈ 57.4u"mm"
    # dimensions follow their parameters
    parameter!(s, "width", 100u"mm")
    @test value(s, d1) ≈ 80u"mm" && value(s, d2) ≈ 65.4u"mm"
    @test parameter(s, "wall") ≈ 10u"mm"

    # units are checked; plain numbers adopt the unit they are combined with
    @test evaluate(s, "sin(30) * width") ≈ 50u"mm"
    @test evaluate(s, "45"; kind = :angle) ≈ π / 4 * u"rad"
    @test evaluate(s, "atan(wall, wall) + 5") ≈ 50u"°"
    @test evaluate(s, "(1 + 1) inch") ≈ 50.8u"mm"
    @test evaluate(s, "wall * (90 deg)") ≈ 5π * u"mm"           # arc length
    @test_throws ArgumentError evaluate(s, "90 deg"; kind = :length)
    for bad in ("width + 3 deg", "sqrt(width)", "wall^0.5", "2 * (", "nope", "1 +* 2", "width # 2")
        @test_throws ArgumentError evaluate(s, bad)
    end
    @test_throws ArgumentError evaluate(s, "width"; kind = :angle)
    a1 = constrain!(s, Angle(ab, bc, "90"))
    @test value(s, a1) ≈ π / 2 * u"rad"

    # invalid changes are rejected and leave the sketch as it was
    before = todict(s)
    @test_throws ArgumentError parameter!(s, "width", "wall")       # circular
    @test_throws ArgumentError parameter!(s, "width", "-30")        # negative distance
    @test_throws ArgumentError parameter!(s, "sin", "1")            # reserved
    @test_throws ArgumentError parameter!(s, "d3", "1")             # dimension names
    @test_throws ArgumentError delete!(s, "wall")                   # in use
    @test todict(s) == before

    # reference dimensions measure and cannot drive
    r = constrain!(s, Distance(a, c, 0); reference = true)
    @test isreference(s, r) && solve!(s).dof == 0
    @test value(s, r) ≈ hypot(80, 65.4) * u"mm"
    parameter!(s, "diag", "2 * $(dimname(s, r))")
    @test parameter(s, "diag") ≈ 2 * value(s, r)
    @test_throws ArgumentError value!(s, d2, dimname(s, r))
    @test_throws ArgumentError value!(s, r, 10)
    reference!(s, r, false)
    @test !isreference(s, r) && value(s, r) ≈ hypot(80, 65.4) * u"mm"
    reference!(s, r)

    # renaming updates expressions; removing a dimension keeps its value in them
    rename!(s, dimname(s, d1), "inner")
    @test dimname(s, d1) == "inner" && expression(s, d2) == "inner / 2 + 1 inch"
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test parameters(t) == ["width", "wall", "diag"] && expression(t, d2) == "inner / 2 + 1 inch" && isreference(t, r)
    @test todict(t) == todict(s)
    delete!(s, d1)
    @test expression(s, d2) == "(80 mm) / 2 + 1 inch"
    rename!(s, "wall", "w")
    @test expression(s, "width") == "100 mm" && parameter(s, "w") ≈ 10u"mm"
    delete!(s, "diag")
    @test parameters(s) == ["width", "w"]

    # editor commands
    ed = Editor()
    run(op; kw...) = execute!(ed, Dict{String,Any}("op" => op, (string(k) => v for (k, v) in kw)...))
    @test run("parameter"; name = "h", expr = "30", kind = "angle")["changes"]["parameters"][1]["value"] ≈ π / 6
    @test run("evaluate"; expr = "2 * h")["result"] ≈ π / 3
    @test !run("parameter"; name = "h", expr = "3 mm")["ok"]
    p, q = run("point"; x = 0, y = 0)["result"], run("point"; x = 10, y = 0)["result"]
    k = run("constrain"; constraint = Dict("type" => "Distance", "a" => p, "b" => q, "d" => "12", "name" => "gap",
                                              "place" => Dict("offset" => 4)))["result"]
    @test ed.last["constraints"][string(k)]["place"] == Dict("offset" => 4.0)
    @test ed.last["constraints"][string(k)]["name"] == "gap" && ed.last["entities"][string(q)]["xy"][1] - ed.last["entities"][string(p)]["xy"][1] ≈ 12
    m = run("constrain"; constraint = Dict("type" => "HorizontalDistance", "a" => p, "b" => q, "reference" => true))["result"]
    @test ed.last["constraints"][string(m)]["reference"] && ed.last["constraints"][string(m)]["d"] ≈ 12
    run("set_value"; id = k, value = "gap2 + 1") |> r -> @test !r["ok"]
    run("parameter"; name = "g", expr = "5")
    run("set_value"; id = k, value = "g * 3")
    @test ed.last["constraints"][string(k)]["expr"] == "g * 3" && ed.last["constraints"][string(m)]["d"] ≈ 15
    run("rename"; old = "g", new = "step")
    @test ed.last["constraints"][string(k)]["expr"] == "step * 3"
    run("undo")
    @test ed.last["constraints"][string(k)]["expr"] == "g * 3"
end

@testset "feature values" begin
    s = Sketch()
    parameter!(s, "pitch", "15")
    parameter!(s, "holes", "4"; kind = :number)
    parameter!(s, "r", "2")
    c = circle!(s, (0, 0), 2)
    constrain!(s, Radius(c, "r"))
    pat = linear_pattern(s, [c], ("pitch", 0), "holes")
    @test value(s, pat, :n) == 4 && value(s, pat, :dx) ≈ 15u"mm" && expression(s, pat, :n) == "holes"
    @test length(geometry(s, pat)) == 3
    parameter!(s, "holes", "6")
    parameter!(s, "pitch", "2 * r + 5")
    @test value(s, pat, :n) == 6 && value(s, pat, :dx) ≈ 9u"mm" && length(geometry(s, pat)) == 5
    cp = circular_pattern(s, [c], point!(s, 50, 0), 3; angle = "90")
    @test value(s, cp, :angle) ≈ π / 2 * u"rad"
    value!(s, cp, :n, "holes / 2")
    @test value(s, cp, :n) == 3
    @test_throws ArgumentError value!(s, cp, :n, "holes / 4")      # not a whole number
    @test_throws ArgumentError parameter!(s, "holes", "0")         # no copies
    @test_throws ArgumentError value!(s, pat, :dx, "30 deg")
    @test value(s, pat, :n) == 6

    a, b, q = point!(s, 0, 20), point!(s, 30, 20), point!(s, 30, 40)
    ab, bq = segment!(s, a, b), segment!(s, b, q)
    off = offset(s, [ab, bq], "-r")
    @test value(s, off, :distance) ≈ -2u"mm"
    @test_throws ArgumentError delete!(s, "r")
    rename!(s, "r", "radius")
    @test expression(s, off, :distance) == "-radius"
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test todict(t) == todict(s) && expression(t, pat, :n) == "holes"
    delete!(s, off)
    @test !haskey(s.fexprs, off.n)

    # editing operations take expressions too: they become dimensions
    arc, rc = fillet!(s, ab, bq; radius = "radius * 2")
    @test expression(s, rc) == "radius * 2" && value(s, rc) ≈ 4u"mm"

    ed = Editor(s)
    run(op; kw...) = execute!(ed, Dict{String,Any}("op" => op, (string(k) => v for (k, v) in kw)...))
    f = run("feature"; feature = Dict("type" => "OffsetFeature", "sources" => [arc.n], "distance" => "pitch / 3", "join" => "round"))["result"]
    @test ed.last["features"][string(f)]["expr"]["distance"] == "pitch / 3" && ed.last["features"][string(f)]["distance"] ≈ 3
    run("set_value"; id = f, field = "distance", value = "1 + 1")
    @test ed.last["features"][string(f)]["distance"] ≈ 2
    run("set_value"; id = rc.n, value = "5", name = "corner")
    @test ed.last["constraints"][string(rc.n)]["name"] == "corner" && ed.last["constraints"][string(rc.n)]["r"] ≈ 5
    @test !run("set_value"; id = f, field = "nope", value = 1)["ok"]
end

@testset "configurations" begin
    s = Sketch()
    a, b = point!(s, 0, 0), point!(s, 10, 0)
    ab = segment!(s, a, b)
    constrain!(s, Fix(a), Horizontal(ab))
    parameter!(s, "len", "20")
    parameter!(s, "half", "len / 2")
    k = constrain!(s, Distance(ab, "len"))
    configuration!(s, "small")
    parameter!(s, "len", "50")
    configuration!(s, "large")
    @test configurations(s) == ["small", "large"]
    apply!(s, "small")
    solve!(s)
    @test value(s, k) ≈ 20u"mm" && distance(s, b, coordinates(s, a)) ≈ 20u"mm"
    rename!(s, "len", "length")
    @test configuration(s, "large") == Dict("length" => "50", "half" => "length / 2")
    apply!(s, "large")
    @test parameter(s, "half") ≈ 25u"mm"
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test configurations(t) == ["small", "large"] && configuration(t, "small")["length"] == "20"
    delete_configuration!(s, "small")
    @test configurations(s) == ["large"]
    ed = Editor(s)
    r = execute!(ed, Dict{String,Any}("op" => "save_configuration", "name" => "medium"))
    @test r["ok"] && [c["active"] for c in ed.last["configurations"]] == [true, true]
    execute!(ed, Dict{String,Any}("op" => "parameter", "name" => "length", "expr" => "35"))
    @test !any(c["active"] for c in ed.last["configurations"])
    execute!(ed, Dict{String,Any}("op" => "apply_configuration", "name" => "large"))
    @test ed.last["parameters"][1]["value"] ≈ 50

    @testset "globals" begin
        s = Sketch()
        a, b = point!(s, 0, 0), point!(s, 10, 0)
        l = segment!(s, a, b)
        @test_throws ArgumentError constrain!(s, Distance(a, b, "w / 2"))
        globals!(s, Dict("w" => 40.0, "turn" => 30))
        d = constrain!(s, Fix(a), Distance(a, b, "w / 2"))[2]
        h = line!(s, a, 0.0)
        constrain!(s, Horizontal(h), Angle(h, l, "turn"))   # plain numbers: degrees for an angle
        solve!(s)
        @test value(s, d) ≈ 20u"mm" && isapprox(abs(ustrip(coordinates(s, b)[2])), 20 * sind(30); atol = 1e-9)
        globals!(s, Dict("w" => 60.0, "turn" => 30))
        solve!(s)
        @test value(s, d) ≈ 30u"mm" && globals(s)["w"] == 60
        # a value that is used can't go away; the old values stay
        @test_throws ArgumentError globals!(s, Dict("turn" => 30))
        @test globals(s)["w"] == 60 && value(s, d) ≈ 30u"mm"
        # saved with the sketch, so that it loads on its own
        t = read_json(IOBuffer(sprint(write_json, s)))
        @test globals(t) == globals(s) && expression(t, d) == "w / 2"
        # editors show them, and undo keeps the current values
        ed = Editor(s)
        @test ed.last["globals"] == [Dict("name" => "turn", "value" => 30.0), Dict("name" => "w", "value" => 60.0)]
        execute!(ed, Dict{String,Any}("op" => "point", "x" => 5, "y" => 5))
        r = globals!(ed, Dict("w" => 80.0, "turn" => 30))
        @test r["ok"] && !isempty(r["changes"]["entities"]["updated"]) && r["undo"] == 1      # no undo step
        @test r["changes"]["globals"][2] == Dict("name" => "w", "value" => 80.0)
        @test globals!(ed, Dict("w" => 80.0, "turn" => 30))["result"] === nothing
        @test !globals!(ed, Dict("turn" => 30))["ok"] && globals(ed.sketch)["w"] == 80
        undo!(ed)
        @test globals(ed.sketch)["w"] == 80 && value(ed.sketch, d) ≈ 40u"mm"
        @test hypot(ustrip.(coordinates(ed.sketch, b))...) ≈ 40       # solved again
        rename!(ed.sketch, "w", "width")
        @test expression(ed.sketch, d) == "width / 2" && globals(ed.sketch)["width"] == 80 && !haskey(globals(ed.sketch), "w")
        # the sketch's own names come first
        p = Sketch()
        globals!(p, Dict("w" => 40.0))
        parameter!(p, "w", "10")
        @test evaluate(p, "w") ≈ 10u"mm"
    end
end