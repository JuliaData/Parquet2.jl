
abstract type OptionSet end

Base.getindex(o::OptionSet, ϕ) = getfield(o, ϕ)

Base.pairs(o::OptionSet) = (ϕ=>getfield(o, ϕ) for ϕ in fieldnames(ϕ))

function filterkw(::Type{𝒪}, kw) where {𝒪<:OptionSet}
    kw = NamedTuple(kw)
    kw = NamedTuple(ϕ=>getproperty(kw, ϕ) for ϕ ∈ (keys(kw) ∩ fieldnames(𝒪)))
    𝒪(;kw...)
end

function Base.iterate(opts::OptionSet, s=1)
    s > nfields(opts) && return nothing
    (fieldname(typeof(opts), s) => getfield(opts, s)), s+1
end

Base.length(opts::OptionSet) = nfields(opts)

function validatekeywords(::Type{𝒪}, kw) where {𝒪}
    valid = Set(fieldnames(𝒪))
    for k ∈ keys(kw)
        (k ∈ valid) && continue
        throw(ArgumentError("\"$k\" is an invalid keyword argument for $𝒪"))
    end
end

function evaloption(opts::OptionSet, name::Symbol, a...)
    opt = getfield(opts, name)
    opt isa AbstractOption ? evaloption(opt, a...) : opt
end


abstract type AbstractOption{𝒯} end

struct ColumnOption{𝒯} <: AbstractOption{𝒯}
    names::Dict{Set{String},𝒯}
    types::Dict{Set{Type},𝒯}
    default::𝒯
end

function ColumnOption(val, default::𝒯) where {𝒯}
    val = convert(𝒯, val)
    ColumnOption{𝒯}(Dict{Set{String},𝒯}(), Dict{Set{Type},𝒯}(), val)
end
function ColumnOption(nt::NamedTuple, default::𝒯) where {𝒯}  # in this case keys are column names
    names = Dict{Set{String},𝒯}(Set([string(k)])=>convert(𝒯, v) for (k,v) ∈ nt)
    ColumnOption{𝒯}(names, Dict{Set{Type},𝒯}(), default)
end
function ColumnOption(dct::AbstractDict, default::𝒯) where {𝒯}
    names = Dict{Set{String},𝒯}()
    types = Dict{Set{Type},𝒯}()
    for (k, v) ∈ dct
        v = convert(𝒯, v)
        if k isa AbstractString
            names[Set([k])] = v
        elseif k isa Symbol
            names[Set([string(k)])] = v
        elseif k isa Type
            types[Set([k])] = v
        elseif eltype(k) <: AbstractString
            names[Set(k)] = v
        elseif eltype(k) <: Symbol
            names[Set(string(κ) for κ ∈ k)] = v
        elseif eltype(k) <: Type
            types[Set(k)] = v
        else
            throw(ArgumentError("invalid column option key $k"))
        end
    end
    ColumnOption{𝒯}(names, types, default)
end
function ColumnOption(cols::AbstractVector{<:AbstractString}, default::Bool)
    ColumnOption(Dict(cols=>!default), default)
end
ColumnOption(cols::AbstractVector{Symbol}, default::Bool) = ColumnOption(string.(cols), default)

function fromkw(::Type{𝒪}, kw, optname, default) where {𝒪<:AbstractOption}
    o = get(kw, optname, missing)
    if ismissing(o)
        𝒪(default, default)
    else
        𝒪(o, default)
    end
end


function evaloption(opt::ColumnOption, name::AbstractString, type=nothing)
    for (t, v) ∈ opt.types
        for τ ∈ t
            type <: t && return v
        end
    end
    if !isnothing(type)
        for (n, v) ∈ opt.names
            name ∈ n && return v
        end
    end
    opt.default
end
evaloption(opt::ColumnOption, name::Symbol, type=nothing) = evaloption(opt, string(name), type)
function evaloption(opt::ColumnOption, type::Type)
    for (t, v) ∈ opt.types
        type ∈ t && return v
    end
    opt.default
end


struct ReadOptions <: OptionSet
    # file options
    support_legacy::Bool
    use_mmap::Bool
    subset_length::Union{Int,Nothing}
    max_subsets::Int
    fetch_by_column::Bool
    preload::Bool
    load_initial::Union{Nothing,Bool}
    parallel_column_loading::Union{Nothing,Bool}

    # column options
    allow_string_copying::ColumnOption{Bool}
    lazy_dictionary::ColumnOption{Bool}
    parallel_page_loading::ColumnOption{Bool}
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
                get(kw, :parallel_column_loading, nothing),
                fromkw(ColumnOption, kw, :allow_string_copying, true),
                fromkw(ColumnOption, kw, :lazy_dictionary, true),
                fromkw(ColumnOption, kw, :parallel_page_loading, false),
               )
end


struct WriteOptions <: OptionSet
    # file options
    metadata::Dict{String,Any}

    # column options
    npages::ColumnOption{Int}
    compression_codec::ColumnOption{Symbol}
    column_metadata::ColumnOption{Dict{String,Any}}
    compute_statistics::ColumnOption{Bool}
    json_columns::ColumnOption{Bool}
    bson_columns::ColumnOption{Bool}
end

function WriteOptions(;kw...)
    validatekeywords(WriteOptions, kw)
    WriteOptions(get(kw, :metadata, Dict()),
                 fromkw(ColumnOption, kw, :npages, 1),
                 fromkw(ColumnOption, kw, :compression_codec, :uncompressed),
                 fromkw(ColumnOption, kw, :column_metadata, Dict{String,Any}()),
                 fromkw(ColumnOption, kw, :compute_statistics, false),
                 fromkw(ColumnOption, kw, :json_columns, false),
                 fromkw(ColumnOption, kw, :bson_columns, false),
                )
end
