using Sketch2D
using Unitful
using CliffordGeometry
using Test
import JSON

const LSG = CliffordGeometry.LSG2D
_wedge(a, b) = a[1] * b[2] - a[2] * b[1]

qapprox(a::Tuple, b::Tuple; atol = 1e-9u"mm") = all(isapprox.(a, b; atol))
qapprox(a::AbstractVector, b::AbstractVector; atol = 1e-9u"mm") = length(a) == length(b) && all(qapprox.(a, b; atol))

@testset "Sketch2D" begin
    include("document.jl")
    include("geometry.jl")
    include("solver.jl")
    include("operations.jl")
    include("features.jl")
    include("topology.jl")
    include("io.jl")
    include("commands.jl")
    include("parameters.jl")
end
