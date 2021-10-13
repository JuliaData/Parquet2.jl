
abstract type Options end

Base.getindex(o::Options, ϕ) = getfield(o, ϕ)

Base.pairs(o::Options) = (ϕ=>getfield(o, ϕ) for ϕ in fieldnames(ϕ))

function filterkw(::Type{𝒪}, kw) where {𝒪<:Options}
    kw = NamedTuple(kw)
    kw = NamedTuple(ϕ=>getproperty(kw, ϕ) for ϕ ∈ (keys(kw) ∩ fieldnames(𝒪)))
    𝒪(;kw...)
end


Base.@kwdef struct ReadOptions <: Options
    support_legacy::Bool = true
    use_mmap::Bool = true
    subset_length::Union{Integer,Nothing} = nothing
    max_subsets::Integer = typemax(Int)
    preload::Bool = false
end
