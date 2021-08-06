
# TODO: obviously these are not nearly done

abstract type ParquetType end

# for non-leaf nodes
struct ParqNoType <: ParquetType end
juliatype(::ParqNoType)::Type{Nothing} = Nothing

abstract type ParquetBitsType <: ParquetType end

struct ParqBool <: ParquetBitsType end
juliatype(::ParqBool)::Type{Bool} = Bool

struct ParqInt32 <: ParquetBitsType end
juliatype(::ParqInt32)::Type{Int32} = Int32

struct ParqInt64 <: ParquetBitsType end
juliatype(::ParqInt64)::Type{Int64} = Int64

struct ParqInt96 <: ParquetBitsType end
juliatype(::ParqInt96) = error("some dumbass probably didn't implement this yet")

struct ParqFloat32 <: ParquetBitsType end
juliatype(::ParqFloat32)::Type{Float32} = Float32

struct ParqFloat64 <: ParquetBitsType end
juliatype(::ParqFloat64)::Type{Float64} = Float64

struct ParqByteArray <: ParquetBitsType end
juliatype(::ParqByteArray)::Type{Vector{UInt8}} = Vector{UInt8}

struct ParqFixedByteArray{N} <: ParquetBitsType end
juliatype(::ParqFixedByteArray{N}) where {N} = SVector{N,UInt8}

abstract type ParquetLogicalType <: ParquetType end

struct ParqString <: ParquetLogicalType end
juliatype(::ParqString)::Type{String} = String

struct ParqMap{𝒦,𝒱} <: ParquetLogicalType end
juliatype(::ParqMap{𝒦,𝒱}) where {𝒦,𝒱} = Dict{𝒦,𝒱}

struct ParqEnum{ℐ} <: ParquetLogicalType end
juliatype(::ParqEnum{ℐ}) where {ℐ} = ℐ

struct ParqDate <: ParquetLogicalType end
juliatype(::ParqDate)::Type{Date} = Date

struct ParqTime <: ParquetLogicalType end
juliatype(::ParqTime)::Type{Time} = Time

struct ParqDateTime <: ParquetLogicalType end
juliatype(::ParqDateTime)::Type{DateTime} = DateTime

struct ParqMissingType <: ParquetLogicalType end
juliatype(::ParqMissingType)::Type{Missing} = Missing

struct ParqUUID <: ParquetLogicalType end
juliatype(::ParqUUID)::Type{UUID} = UUID

# seriously, WTF
function _thrift_extract_from_union(u)
    for ϕ ∈ propertynames(u)
        hasproperty(u, ϕ) && return getproperty(u, ϕ)
    end
end

function parqbasetype(s::Meta.SchemaElement)
    hasproperty(s, :_type) || return ParqNoType()
    parqbasetype(s._type)
end
function parqbasetype(t::Integer)
    if t == 0
        ParqBool()
    elseif t == 1
        ParqInt32()
    elseif t == 2
        ParqInt64()
    elseif t == 3
        ParqInt96()
    elseif t == 4
        ParqFloat32()
    elseif t == 5
        ParqFloat64()
    elseif t == 6
        ParqByteArray()
    elseif t == 7
        ParqFixedByteArray{s.type_length}()
    else
        error("schema has invalid bits type $t, this may indicate a corrupt schema")
    end
end

function _legacy_parqtype(s::Meta.SchemaElement)
    hasproperty(s, :converted_type) || return parqbasetype(s)
    t = s.converted_type
    if t == 0
        ParqString()
    elseif t == 6
        ParqDate()
    else
        error("some dumbass probably did not implement type $t yet")
    end
end

function parqtype(s::Meta.SchemaElement)
    hasproperty(s, :logicalType) || return _legacy_parqtype(s)
    t = _thrift_extract_from_union(s.logicalType)
    if t isa Meta.StringType
        ParqString()
    elseif t isa Meta.DateType
        ParqDate()
    elseif t isa Meta.TimeType
        ParqTime()
    elseif t isa Meta.TimestampType
        ParqDateTime()
    elseif t isa Meta.NullType
        ParqMissingType()
    elseif t isa Meta.UUIDType
        ParqUUID()
    else
        error("some dumbass probably did not implement type $t yet")
    end
end

struct SchemaNode{𝒯<:ParquetType}
    name::String
    type::𝒯
    children::OrderedDict{String,SchemaNode}
    field_id::Union{Nothing,Int}
    hasnulls::Bool
    isrepeated::Bool
end

AbstractTrees.children(s::SchemaNode) = values(s.children)

getchild(s::SchemaNode, name::AbstractString, default) = get(s.children, name, default)
getchild(s::SchemaNode, name::AbstractString) = s.children[name]

function Base.getindex(s::SchemaNode, p::AbstractVector{<:AbstractString})
    n = s
    for ϖ ∈ p
        n = getchild(n, ϖ)
    end
    n
end

function SchemaNode(s::Meta.SchemaElement, children::AbstractDict=AbstractDict{<:AbstractString,<:SchemaNode})
    fid = thriftget(s, :field_id, nothing)
    rtype = thriftgetenum(Meta.FieldRepetitionType, s, :repetition_type, :required)
    hasnulls = rtype ≠ :required
    isrepeated = rtype == :repeated
    t = parqtype(s)
    SchemaNode{typeof(t)}(s.name, t, children, fid, hasnulls, isrepeated)
end

function SchemaNode(ss::AbstractVector{<:Meta.SchemaElement}, i::Integer=1)
    s = ss[i]
    cidx = hasproperty(s, :num_children) ? [i+j for j ∈ 1:s.num_children] : []
    SchemaNode(s, OrderedDict(ss[j].name=>SchemaNode(ss, j) for j ∈ cidx))
end

"""
    maxreplevel(r::SchemaNode, p)

Compute the maximum repetition level for the node at path `p` from the root node `r`.
"""
function maxreplevel(r::SchemaNode, p::AbstractVector{<:AbstractString})
    n = r[p]
    l = n.isrepeated ? 1 : 0
    length(p) ≤ 1 ? l : (l + maxreplevel(r, p[1:(end-1)]))
end

"""
    maxdeflevel(r::SchemaNode, p)

Compute the maximum definition level for the node at path `p` from the root node `r`.
"""
function maxdeflevel(r::SchemaNode, p::AbstractVector{<:AbstractString})
    n = r[p]
    l = n.hasnulls ? 1 : 0
    length(p) ≤ 1 ? l : (l + maxdeflevel(r, p[1:(end-1)]))
end


abstract type PageHeader end

struct DataPageHeader <: PageHeader
    n::Int
    nmissing::Union{Nothing,Int}
    nrows::Int
    encoding::Symbol
    iscompressed::Bool
end

function DataPageHeader(h::Meta.DataPageHeader)
    DataPageHeader(h.num_values, nothing, h.num_values,
                   Symbol(lowercase(enumstr(Meta.Encoding, h.encoding))), false)
end

function DataPageHeader(h::Meta.DataPageHeaderV2)
    DataPageHeader(h.num_values, h.num_nulls, h.num_rows, Symbol(lowercase(enumstr(Meta.Encoding, h.encoding))),
                   thriftget(h, :is_compressed, true))
end

struct DictionaryPageHeader <: PageHeader
    n::Int
    encoding::Symbol
    issorted::Bool
end

function DictionaryPageHeader(h::Meta.DictionaryPageHeader)
    DictionaryPageHeader(h.num_values, Symbol(lowercase(enumstr(Meta.Encoding, h.encoding))),
                         thriftget(h, :is_sorted, false))
end

function pageheader(h::Meta.PageHeader)
    t = h._type
    if t == 0
        DataPageHeader(h.data_page_header)
    elseif t == 1
        DictionaryPageHeader(h.dictionary_page_header)
    elseif t == 2
        DataPageHeader(h.data_page_header_v2)
    else
        error("some dumbass didn't finish implementing the page headers")
    end
end

struct Page{ℰ,ℋ<:PageHeader,ℬ<:AbstractVector{UInt8}}
    header::ℋ
    startindex::Int
    ℓ::Int
    compressed_ℓ::Int
    crc::Union{Nothing,Int}
    buffer::ℬ
end

iscompressed(p::Page) = p.ℓ ≠ p.compressed_ℓ

Base.length(p::Page) = p.compressed_ℓ

Base.firstindex(p::Page) = p.startindex
Base.lastindex(p::Page) = firstindex(p) + length(p) - 1

nvalues(p::Page) = p.header.n

function Page(h::Meta.PageHeader, idx::Integer, buf::AbstractVector{UInt8})
    η = pageheader(h)
    Page{η.encoding,typeof(η),typeof(buf)}(η, idx, h.uncompressed_page_size, h.compressed_page_size,
                                           thriftget(h, :crc, nothing), buf)
end

Base.view(p::Page) = view(p.buffer, firstindex(p):lastindex(p))


#NOTE: these can contain arbitrarily many pages but only point us directly to the first
struct ColumnChunk{𝒯<:ParquetBitsType,ℬ<:AbstractVector{UInt8}}
    type::𝒯
    file_path::String  # if empty, belongs to the main file
    startindex::Int
    schema_path::Vector{String}
    n::Int  # number of values
    ℓ::Int  # size in bytes
    compressed_ℓ::Int
    metadata::Dict{String,String}
    page_offset::Int
    pages::Vector{Page}
    buffer::ℬ
end

Base.Pair(kv::Meta.KeyValue) = kv.key=>thriftget(kv, :value, "")
Base.Dict(kv::AbstractVector{<:Meta.KeyValue}) = Dict{String,String}(Pair.(kv))

filepath(col::ColumnChunk) = col.file_path

# pretty sure this is always true, but it makes me a bit nervous
Base.length(col::ColumnChunk) = col.compressed_ℓ

Base.firstindex(col::ColumnChunk) = col.startindex
Base.lastindex(col::ColumnChunk) = firstindex(col) + length(col) - 1

Base.view(col::ColumnChunk) = view(col.buffer, firstindex(col):lastindex(col))

juliabasetype(col::ColumnChunk) = juliatype(col.type)

nvalues(col::ColumnChunk) = col.n

iscompressed(col::ColumnChunk) = col.ℓ ≠ col.compressed_ℓ

# this only works from the root node for now
SchemaNode(r::SchemaNode, col::ColumnChunk) = r[col.schema_path]

maxreplevel(r::SchemaNode, col::ColumnChunk) = maxreplevel(r, col.schema_path)
maxdeflevel(r::SchemaNode, col::ColumnChunk) = maxdeflevel(r, col.schema_path)

#TODO: this will need a few things from the schema, including max defn, repn levels and whether it
#has them

function initial_page_offset(c::Meta.ColumnChunk)
    m = c.meta_data
    o = m.data_page_offset
    hasproperty(m, :index_page_offset) && (o = min(o, m.index_page_offset))
    hasproperty(m, :dictionary_page_offset) && (o = min(o, m.dictionary_page_offset))
    o
end

function ColumnChunk(c::Meta.ColumnChunk, buf::AbstractVector{UInt8})
    m = c.meta_data
    t = parqbasetype(m._type)
    meta = hasproperty(m, :key_value_metadata) ? Dict(m.key_value_metadata) : Dict{String,String}()
    ColumnChunk{typeof(t),typeof(buf)}(t, thriftget(c, :file_path, ""), initial_page_offset(c)+1, m.path_in_schema,
                                       m.num_values, m.total_uncompressed_size, m.total_compressed_size,
                                       meta, m.data_page_offset, Page[], buf)
end

struct PageIterator{𝒯<:ParquetBitsType,ℬ<:AbstractVector{UInt8}}
    col::ColumnChunk{𝒯,ℬ}
end

filepath(piter::PageIterator) = filepath(piter.col)

Base.firstindex(piter::PageIterator) = firstindex(piter.col)
Base.lastindex(piter::PageIterator) = lastindex(piter.col)

Base.IteratorSize(::PageIterator) = Base.SizeUnknown()

function Base.iterate(piter::PageIterator, idx::Integer=firstindex(piter))
    idx ≥ lastindex(piter) && return nothing
    ph, δ = readthriftδ(piter.col.buffer, Meta.PageHeader, idx)
    p = Page(ph, idx + δ, piter.col.buffer)
    p, idx + δ + length(p)
end

function pages!(col::ColumnChunk)
    empty!(col.pages)
    for p ∈ PageIterator(col)
        push!(col.pages, p)
    end
    col.pages
end
pages(col::ColumnChunk) = isempty(col.pages) ? pages!(col) : col.pages


struct PageLoader{𝒯<:ParquetType,𝒮<:ParquetBitsType,
                  ℰ,ℋ<:PageHeader,
                  ℬ<:AbstractVector{UInt8}}
    node::SchemaNode{𝒯}
    column::ColumnChunk{𝒮,ℬ}
    page::Page{ℰ,ℋ,ℬ}
end

function PageLoader(r::SchemaNode{𝒯}, col::ColumnChunk{𝒮,ℬ}, p::Page{ℰ,ℋ,ℬ}) where {𝒯,𝒮,ℰ,ℋ,ℬ}
    PageLoader{𝒯,𝒮,ℰ,ℋ,ℬ}(r[col.schema_path], col, p)
end
PageLoader(r::SchemaNode, col::ColumnChunk, i::Integer=1) = PageLoader(r, col, pages(col)[1])

Base.startindex(pl::PageLoader) = startindex(pl.page)
Base.lastindex(pl::PageLoader) = lastindex(pl.page)

Base.length(pl::PageLoader) = length(pl.page)

Base.view(pl::PageLoader) = view(pl.page)

maxreplevel(pl::PageLoader) = maxreplevel(pl.column)
maxdeflevel(pl::PageLoader) = maxdeflevel(pl.column)

juliabasetype(pl::PageLoader) = juliabasetype(pl.column)


struct RowGroup{ℬ<:AbstractVector{UInt8}}
    columns::Vector{ColumnChunk}
    ℓ::Int  # size in bytes
    nrows::Int
    startindex::Union{Nothing,Int}
    compressed_ℓ::Union{Nothing,Int}
    ordinal::Union{Nothing,Int}
    buffer::ℬ  # underlying data to read from
end

function RowGroup(rg::Meta.RowGroup, buf::AbstractVector{UInt8})
    idx = hasproperty(rg, :file_offset) ? rg.file_offset+1 : nothing
    RowGroup{typeof(buf)}(ColumnChunk.(rg.columns, (buf,)), rg.total_byte_size, rg.num_rows,
                          idx, thriftget(rg, :total_compressed_size, nothing),
                          thriftget(rg, :ordinal, nothing), buf)
end
