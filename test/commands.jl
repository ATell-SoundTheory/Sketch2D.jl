content(s) = (d = todict(s); delete!(d, "next"); d)

@testset "editor" begin
    ed = Editor()
    run(op; kw...) = execute!(ed, Dict{String,Any}("op" => op, (string(k) => v for (k, v) in kw)...))
    a = run("point"; x = 0, y = 0)["result"]
    b = run("point"; x = 40, y = 3)["result"]
    ab = run("segment"; start = a, var"end" = b)["result"]
    bc = run("segment"; start = b, var"end" = [42, 25])["result"]
    @test ab isa Int && bc isa Int
    r = run("constrain"; constraint = Dict("type" => "Fix", "e" => a))
    @test r["ok"] && r["solve"]["status"] == "ok"
    run("constrain"; constraint = Dict("type" => "Horizontal", "a" => ab))
    run("constrain"; constraint = Dict("type" => "Perpendicular", "a" => ab, "b" => bc))
    k = run("constrain"; constraint = Dict("type" => "Distance", "a" => ab, "d" => 40))["result"]
    r = run("constrain"; constraint = Dict("type" => "Distance", "a" => bc, "d" => 20))
    @test r["solve"]["dof"] == 0
    # the change set reports the moved end point and the status of the entities
    upd = Dict(e["id"] => e for e in r["changes"]["entities"]["updated"])
    @test all(e -> e["status"] == "full", values(upd))
    @test ed.last["entities"][string(b)]["xy"] ≈ [40, 0]

    r = run("fillet"; a = ab, b = bc, radius = 5)
    arc, rc = r["result"]
    @test r["ok"] && ed.last["entities"][string(arc)]["type"] == "arc"
    r = run("set_value"; id = rc, value = 8)
    @test ed.last["entities"][string(arc)]["shape"]["radius"] ≈ 8

    # failing commands change nothing
    before = content(ed.sketch)
    for bad in (Dict("op" => "bogus"), Dict("op" => "segment", "start" => a),
                Dict("op" => "constrain", "constraint" => Dict("type" => "Radius", "c" => 999, "r" => 1)),
                Dict("op" => "fillet", "a" => ab, "b" => bc, "radius" => 1))
        r = execute!(ed, bad)
        @test !r["ok"] && r["error"] isa String
    end
    @test content(ed.sketch) == before

    # a conflicting constraint is kept but reported, and can be undone
    r = run("constrain"; constraint = Dict("type" => "Vertical", "a" => ab))
    @test r["ok"] && r["solve"]["status"] == "conflict" && r["result"] in r["solve"]["conflicting"]
    r = run("undo")
    @test r["changes"]["constraints"]["removed"] == [r["changes"]["constraints"]["removed"][1]]
    @test content(ed.sketch) == before

    # dragging: one undo step for the whole gesture
    free = run("point"; x = 5, y = 5)["result"]
    n = length(ed.undo)
    for x in 6:10
        r = run("drag"; id = free, x = x, y = 5)
        @test r["ok"] && r["changes"]["entities"]["updated"][1]["xy"] == [x, 5]
    end
    run("drag_end")
    @test length(ed.undo) == n + 1
    run("undo")
    @test ed.last["entities"][string(free)]["xy"] == [5, 5]
    r = run("redo")
    @test ed.last["entities"][string(free)]["xy"] == [10, 5]
    @test !run("redo")["ok"]

    # ids are never reused after undo
    p = run("point"; x = 1, y = 1)["result"]
    run("undo")
    @test run("point"; x = 1, y = 1)["result"] > p

    # features, deletion and queries
    f = run("feature"; feature = Dict("type" => "OffsetFeature", "sources" => [ab, bc, arc], "distance" => 2, "join" => "round"))["result"]
    @test ed.last["features"][string(f)]["shapes"] isa Vector
    r = run("delete"; id = bc, cascade = true)
    @test bc in r["changes"]["entities"]["removed"] && f in r["changes"]["features"]["removed"]
    @test run("hit"; at = [20, 0.2], tolerance = 1)["result"]["id"] == ab
    @test occursin("<svg", run("export"; format = "svg")["result"])
    @test occursin("ENTITIES", run("export"; format = "dxf")["result"])
    doc = JSON.parse(run("export"; format = "json")["result"])
    @test run("new"; unit = "inch")["ok"] && ed.sketch.unit == u"inch"
    @test run("load"; document = doc)["ok"] && todict(ed.sketch)["entities"] == doc["entities"]
    @test run("state")["result"] == ed.last
    @test run("undo")["dof"] == dof(ed.sketch)

    # JSON text in and out
    out = JSON.parse(execute!(ed, """{"op": "circle", "center": [0, 0], "radius": 3}"""))
    @test out["ok"] && out["result"] isa Int
end

@testset "dimension placement" begin
    s = Sketch()
    seg = segment!(s, (0, 0), (10, 0))
    d = constrain!(s, Distance(seg, 10))
    h = constrain!(s, Horizontal(seg))
    @test isempty(placement(s, d))
    placement!(s, d, Dict("offset" => -4))
    @test placement(s, d) == Dict("offset" => -4.0)
    @test_throws ArgumentError placement!(s, d, Dict("offset" => NaN))
    @test_throws KeyError placement!(s, ConstraintId(99), Dict("offset" => 1))
    t = read_json(IOBuffer(sprint(write_json, s)))
    @test placement(t, d) == placement(s, d) && todict(t) == todict(s)
    placement!(s, d, Dict{String,Any}())                    # back to the default
    @test isempty(s.placements)

    ed = Editor(s)
    r = execute!(ed, Dict{String,Any}("op" => "place", "id" => d.n, "place" => Dict("offset" => 3)))
    @test r["ok"] && only(r["changes"]["constraints"]["updated"])["place"] == Dict("offset" => 3.0)
    execute!(ed, Dict{String,Any}("op" => "undo"))
    @test isempty(placement(ed.sketch, d))
    execute!(ed, Dict{String,Any}("op" => "redo"))
    execute!(ed, Dict{String,Any}("op" => "delete", "id" => seg.n, "cascade" => true))
    @test isempty(ed.sketch.placements)
end
