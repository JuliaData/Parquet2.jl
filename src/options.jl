
abstract type Options end

Base.getindex(o::Options, ϕ) = getfield(o, ϕ)

Base.pairs(o::Options) = (ϕ=>getfield(o, ϕ) for ϕ in fieldnames(ϕ))

function filterkw(::Type{𝒪}, kw) where {𝒪<:Options}
    kw = NamedTuple(kw)
    kw = NamedTuple(ϕ=>getproperty(kw, ϕ) for ϕ ∈ (keys(kw) ∩ fieldnames(𝒪)))
    𝒪(;kw...)
end

function Base.iterate(opts::Options, s=1)
    s > nfields(opts) && return nothing
    (fieldname(typeof(opts), s) => getfield(opts, s)), s+1
end

Base.length(opts::Options) = nfields(opts)


Base.@kwdef struct ReadOptions <: Options
    support_legacy::Bool = true
    use_mmap::Bool = true
    subset_length::Union{Int,Nothing} = nothing
    max_subsets::Int = typemax(Int)
    fetch_by_column::Bool = false
    preload::Bool = false
    load_initial::Union{Bool,Nothing} = nothing
end

Base.@kwdef struct WriteOptions <: Options
    compression_codec = :uncompressed
    metadata::Dict{String,Any} = Dict()
    column_metadata::Dict{Symbol,Dict{String,Any}} = Dict()
end

function getcolumnoption(opts::WriteOptions, name::Symbol, default)
    v = opts[name]
    if v isa Union{Symbol,AbstractString}
        v
    elseif v isa Union{AbstractDict{Symbol},NamedTuple}
        get(v, name, default)
    elseif v isa AbstractDict{<:AbstractString}
        get(v, string(name), default)
    end
end
