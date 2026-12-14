"""
    Sketch2D

Parametric 2D sketching (constraints, fillets, offsets, patterns) built on
geometric algebra via CliffordAlgebras.jl, CliffordGeometry.jl and Constructions.jl.
"""
module Sketch2D

using LinearAlgebra
using SparseArrays
using PrecompileTools: @setup_workload, @compile_workload
using Unitful
using Unitful: @u_str, dimension
using CliffordGeometry
import CliffordGeometry: coordinates, center, radius, direction, distance, midpoint, meet, area, centroid, perimeter
import CliffordGeometry.LSG2D: offset
import CliffordGeometry: draw, draw!
import JSON
import ForwardDiff
using Constructions: Construction, place!, construct!, modify!
import Constructions
import CliffordAlgebras

export Sketch, Id, PointId, LineId, SegmentId, CircleId, ArcId, kind
export point!, line!, segment!, circle!, arc!, move!, radius!, angle!, construction!
export entities, dependents, isconstruction, endpoints, point, sweep
export coordinates, center, radius, direction, distance, midpoint
export pga, cga, cycle, intersections, closest_point, hit, boundingbox
export Constraint, ConstraintId, constrain!, constraints, value, value!, residual, placement!, placement
export Coincident, PointOn, Midpoint, Horizontal, Vertical, Parallel, Perpendicular, Collinear, Angle, Tangent
export Concentric, Equal, Symmetry, Distance, HorizontalDistance, VerticalDistance, Radius, Diameter, Fix
export Parameter, parameter!, parameter, parameters, globals!, globals, expression, evaluate, dimname, rename!, reference!, isreference
export configuration!, configuration, configurations, apply!, delete_configuration!
export SolveResult, solve!, drag!, dof, constrained_status
export split!, trim!, extend!, fillet!, chamfer!, mirror!, linear_pattern!, circular_pattern!
export tangent_lines, tangent_line!, tangent_circles, tangent_circle!
export Shape, SegmentShape, ArcShape, CircleShape, shape
export Feature, FeatureId, features, geometry, mirror, linear_pattern, circular_pattern, fillet, chamfer
export MirrorFeature, LinearPatternFeature, CircularPatternFeature, FilletFeature, ChamferFeature
export Profile, Region, profiles, regions, area, centroid, perimeter, winding, offset, OffsetFeature
export Editor, execute!, undo!, redo!, state, changes
export draw, draw!
export todict, fromdict, write_json, read_json, svg, write_svg, write_dxf

include("document.jl")
include("geometry.jl")
include("constraints.jl")
include("parameters.jl")
include("solver.jl")
include("operations.jl")
include("features.jl")
include("topology.jl")
include("offset.jl")
include("featurevalues.jl")
include("io/json.jl")
include("io/svg.jl")
include("io/dxf.jl")
include("commands.jl")
include("precompile.jl")

end
