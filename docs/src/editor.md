# Editing sessions

```@setup ed
using Sketch2D, JSON
```

An [`Editor`](@ref) wraps a sketch for interactive front ends such as a web app. Commands
are dictionaries (or JSON text) with an `"op"` and arguments in the sketch unit;
[`execute!`](@ref) runs them transactionally, solves, and answers with the
[`changes`](@ref) since the previous answer, so a client only redraws what changed.

```@example ed
ed = Editor()
r = execute!(ed, Dict("op" => "segment", "start" => [0, 0], "end" => [40, 3]))
r["result"], r["solve"]["dof"], length(r["changes"]["entities"]["updated"])
```

```@example ed
r = execute!(ed, """{"op": "constrain", "constraint": {"type": "Horizontal", "a": 3}}""")
print(r)
```

Commands that fail leave the sketch unchanged:

```@example ed
execute!(ed, Dict("op" => "fillet", "a" => 3, "b" => 99, "radius" => 1))
```

A drag gesture (`"drag"` commands followed by `"drag_end"`) is one undo step;
`"undo"` and `"redo"` step through the history, and ids are never reused. Every entity
in the answers carries its constraint `"status"` (`"full"`, `"under"` or `"over"`), and
the `"solve"` entry reports degrees of freedom and conflicts. See [`execute!`](@ref) for
the list of commands.
