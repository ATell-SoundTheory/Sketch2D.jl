# A representative session, compiled into the package image so that the first solve,
# drag and edit respond quickly.
@setup_workload begin
    @compile_workload begin
        s = Sketch()
        p = [point!(s, x, y) for (x, y) in ((0, 0), (40, 2), (41, 22), (1, 21))]
        e = [segment!(s, p[i], p[mod1(i + 1, 4)]) for i in 1:4]
        c = circle!(s, (10, 8), 4)
        constrain!(s, Fix(p[1]), Horizontal(e[1]), Vertical(e[2]), Horizontal(e[3]), Vertical(e[4]),
                   Distance(e[1], 40), Distance(e[2], 20), Tangent(e[1], c), Tangent(e[4], c), Radius(c, 4))
        solve!(s)
        arc, r = fillet!(s, e[2], e[3]; radius = 5)
        value!(s, r, 6)
        parameter!(s, "w", "40")
        value!(s, r, "w / 8 + 1 mm")
        solve!(s)
        drag!(s, p[3], (45, 25))
        constrained_status(s)
        intersections(s, e[1], c)
        a = arc!(s, (60, 0), 5, 0, π / 2)
        line!(s, (60, 0), π / 4)
        mirror(s, [e[1], arc], e[4])
        offset(s, [e; arc], 2)
        pr = profiles(s)
        regions(s)
        isempty(pr) || (area(pr[1]); offset(pr[1], 1))
        sprint(write_svg, s)
        sprint(write_dxf, s)
        t = read_json(IOBuffer(sprint(write_json, s)))
        ed = Editor(t)
        execute!(ed, """{"op": "point", "x": 1, "y": 2}""")
        execute!(ed, Dict{String,Any}("op" => "segment", "start" => [0, 0], "end" => [5, 5]))
        execute!(ed, Dict{String,Any}("op" => "constrain", "constraint" => Dict{String,Any}("type" => "Horizontal", "a" => e[1].n)))
        execute!(ed, Dict{String,Any}("op" => "drag", "id" => p[3].n, "x" => 44, "y" => 24))
        execute!(ed, Dict{String,Any}("op" => "drag_end"))
        execute!(ed, Dict{String,Any}("op" => "evaluate", "expr" => "2 * w + sin(30) * 1 inch"))
        execute!(ed, Dict{String,Any}("op" => "undo"))
        execute!(ed, Dict{String,Any}("op" => "redo"))
    end
end
