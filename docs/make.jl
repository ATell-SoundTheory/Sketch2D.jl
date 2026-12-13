using Pkg
Pkg.activate(@__DIR__)
Pkg.instantiate()

using Documenter, Sketch2D, Unitful

DocMeta.setdocmeta!(Sketch2D, :DocTestSetup, :(using Sketch2D, Unitful); recursive = true)

makedocs(
    sitename = "Sketch2D.jl",
    repo = Remotes.GitHub("ATell-SoundTheory", "Sketch2D.jl"),
    modules = [Sketch2D],
    checkdocs = :exports,
    warnonly = [:missing_docs],
    pages = [
        "Home" => "index.md",
        "Guide" => [
            "Sketches and entities" => "sketches.md",
            "Constraints and solving" => "constraints.md",
            "Editing operations" => "operations.md",
            "Derived features" => "features.md",
            "Profiles, regions and offsets" => "topology.md",
            "Import and export" => "io.md",
            "Editing sessions" => "editor.md",
        ],
        "Gallery" => "gallery.md",
        "API" => "api.md",
    ],
    format = Documenter.HTML(prettyurls = get(ENV, "CI", nothing) == "true", edit_link = "main", size_threshold = 600_000),
)

deploydocs(repo = "github.com/ATell-SoundTheory/Sketch2D.jl.git", devbranch = "main", push_preview = false)
