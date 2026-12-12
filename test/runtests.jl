using Sketch2D
using Unitful
using CliffordGeometry
using Test

const LSG = CliffordGeometry.LSG2D

qapprox(a::Tuple, b::Tuple; atol = 1e-9u"mm") = all(isapprox.(a, b; atol))
qapprox(a::AbstractVector, b::AbstractVector; atol = 1e-9u"mm") = length(a) == length(b) && all(qapprox.(a, b; atol))

@testset "Sketch2D" begin
    include("document.jl")
    include("geometry.jl")
    include("io.jl")
end
