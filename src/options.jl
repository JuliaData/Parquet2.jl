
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

function validatekeywords(::Type{𝒪}, kw) where {𝒪}
    valid = Set(fieldnames(𝒪))
    for k ∈ keys(kw)
        (k ∈ valid) && continue
        throw(ArgumentError("\"$k\" is an invalid keyword argument for $𝒪"))
    end
end

function evaloption(o::Options, ϕn::Symbol, name, type)
    ϕ = getfield(o, ϕn)
    ϕ isa Function ? ϕ(name, type) : ϕ
end

evaloptions(o::Options, name, type) = NamedTuple(ϕn=>evaloption(o, ϕn, name, type) for ϕn ∈ fieldnames(typeof(o)))


struct ReadOptions <: Options
    support_legacy::Bool
    use_mmap::Bool
    subset_length::Union{Int,Nothing}
    max_subsets::Int
    fetch_by_column::Bool
    preload::Bool
    load_initial::Union{Bool,Nothing}
    allow_string_copying::Bool
    lazy_dictionary::Bool
    parallel_page_loading::Bool  # results are mixed, not sure whether to enable by default
end

function ReadOptions(;kw...)
    validatekeywords(ReadOptions, kw)
    ReadOptions(get(kw, :support_legacy, true),
                get(kw, :use_mmap, true),
                get(kw, :subset_length, nothing),
                get(kw, :max_subsets, typemax(Int)),
                get(kw, :fetch_by_column, false),
                get(kw, :preload, false),
                get(kw, :load_initial, nothing),
                get(kw, :allow_string_copying, true),
                get(kw, :lazy_dictionary, true),
                get(kw, :parallel_page_loading, false),
               )
end

#TODO: this isn't working right, needs to be overhauled

struct WriteOptions <: Options
    metadata::Dict{String,Any}
    npages::Function  # makecolumnfunction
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
    validatekeywords(WriteOptions, kw)
    WriteOptions(get(kw, :metadata, Dict()),
                 _makecolumnfunction(kw, :npages, (name, x) -> 1),
                 _makecolumnfunction(kw, :compression_codec, :uncompressed),
                 _makecolumnfunction(kw, :column_metadata, Dict{String,Any}()),
                 _makecolumnswitch(kw, :compute_statistics, (name, x) -> false),
                 _makecolumnswitch(kw, :json_columns, default_json_switch),
                 _makecolumnswitch(kw, :bson_columns, (name, x) -> false),
                )
end

