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
    k = run("constrain"; constraint = Dict("type" => "Distance", "a" => p, "b" => q, "d" => "12", "name" => "gap"))["result"]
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
