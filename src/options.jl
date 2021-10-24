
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
    subset_length::Union{Integer,Nothing} = nothing
    max_subsets::Integer = typemax(Int)
    fetch_by_column::Integer = false
    preload::Bool = false
    load_initial::Union{Bool,Nothing} = nothing
end
