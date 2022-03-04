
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
    allow_string_copying::Bool = true
    lazy_dictionary::Bool = true
    parallel_page_loading::Bool = false  # results are mixed, not sure whether to enable by default
end

#TODO: this will require detailed docs, not necessarily here
struct WriteOptions <: Options
    metadata::Dict{String,Any}
    compression_codec::Function  # makecolumnfunction
    column_metadata::Function  # makecolumnfunction
    compute_statistics::Function  # makecolumnswitch
    json_columns::Function  # makecolumnswitch
    bson_columns::Function  # makecolumnswitch
end

makecolumnfunction(𝒻::Function, default) = 𝒻
makecolumnfunction(s::Symbol, default) = (name, t) -> s
makecolumnfunction(dct::AbstractDict{<:AbstractString}, default) = (name, t) -> get(dct, name, default)
makecolumnfunction(dct::AbstractDict{Symbol}, default) = (name, t) -> get(dct, string(name), default)
makecolumnfunction(nt::NamedTuple, default) = (name, t) -> get(nt, name, default)

makecolumnswitch(b::Bool) = (name, x) -> b
makecolumnswitch(𝒻::Function) = 𝒻
makecolumnswitch(s::AbstractSet{<:AbstractString}) = (name, x) -> name ∈ s
makecolumnswitch(s::AbstractSet{Symbol}) = makecolumnswitch(Set(string.(collect(s))))
makecolumnswitch(v::AbstractVector) = makecolumnswitch(Set(v))

function default_json_switch(name::AbstractString, t::Type)
    (t <: AbstractDict) || (t <: AbstractVector && !(t <: AbstractVector{UInt8}))
end

function _makecolumnfunction(kw, name::Symbol, default)
    o = get(kw, name, default)
    makecolumnfunction(o, default)
end

function _makecolumnswitch(kw, name::Symbol, default)
    o = get(kw, name, nothing)
    isnothing(o) && return default
    makecolumnswitch(o)
end

function WriteOptions(;kw...)
    WriteOptions(Dict(),
                 _makecolumnfunction(kw, :compression_codec, :uncompressed),
                 _makecolumnfunction(kw, :column_metadata, Dict{String,Any}()),
                 _makecolumnswitch(kw, :compute_statistics, (name, x) -> false),
                 _makecolumnswitch(kw, :json_columns, default_json_switch),
                 _makecolumnswitch(kw, :bson_columns, (name, x) -> false),
                )
end

