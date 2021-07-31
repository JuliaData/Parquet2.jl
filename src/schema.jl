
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
    children::Vector{SchemaNode}
    field_id::Union{Nothing,Int}
end

AbstractTrees.children(s::SchemaNode) = s.children

function SchemaNode(s::Meta.SchemaElement, children::AbstractVector=SchemaNode[])
    fid = thriftget(s, :field_id, nothing)
    t = parqtype(s)
    SchemaNode{typeof(t)}(s.name, t, children, fid)
end

function SchemaNode(ss::AbstractVector{<:Meta.SchemaElement}, i::Integer=1)
    s = ss[i]
    cidx = hasproperty(s, :num_children) ? [i+j for j ∈ 1:s.num_children] : []
    SchemaNode(s, [SchemaNode(ss, j) for j ∈ cidx])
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
    DataPageHeader(h.num_values, nothing, h.num_values, Symbol(lowercase(enumstr(Meta.Encoding, h.encoding))), false)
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

struct Page{ℋ<:PageHeader}
    header::ℋ
    offset::Int  # location of data start, need ColumnChunk to infer
    ℓ::Int
    compressed_ℓ::Int
    crc::Union{Nothing,Int}
end

iscompressed(p::Page) = p.ℓ ≠ p.compressed_ℓ

datalength(p::Page) = p.compressed_ℓ

function Page(h::Meta.PageHeader, offset::Integer)
    η = pageheader(h)
    Page{typeof(η)}(η, offset, h.uncompressed_page_size, h.compressed_page_size, thriftget(h, :crc, nothing))
end


#NOTE: these can contain arbitrarily many pages but only point us directly to the first
struct ColumnChunk{𝒯<:ParquetBitsType}
    type::𝒯
    file_path::String
    offset::Int
    schema_path::Vector{String}
    n::Int  # number of values
    ℓ::Int  # size in bytes
    compressed_ℓ::Int
    metadata::Dict{String,String}
    page_offset::Int
end

Base.Pair(kv::Meta.KeyValue) = kv.key=>thriftget(kv, :value, "")
Base.Dict(kv::AbstractVector{<:Meta.KeyValue}) = Dict{String,String}(Pair.(kv))

filepath(col::ColumnChunk) = col.file_path
firstpageoffset(col::ColumnChunk) = col.page_offset

iscompressed(col::ColumnChunk) = col.ℓ ≠ col.compressed_ℓ

# pretty sure this is always true, but it makes me a bit nervous
datalength(col::ColumnChunk) = col.compressed_ℓ

function ColumnChunk(c::Meta.ColumnChunk)
    m = c.meta_data
    t = parqbasetype(m._type)
    meta = hasproperty(m, :key_value_metadata) ? Dict(m.key_value_metadata) : Dict{String,String}()
    ColumnChunk{typeof(t)}(t, thriftget(c, :file_path, ""), c.file_offset, m.path_in_schema,
                           m.num_values, m.total_uncompressed_size, m.total_compressed_size,
                           meta, m.data_page_offset)
end

struct PageIterator{𝒱<:AbstractVector{UInt8},𝒯<:ParquetBitsType}
    data::𝒱
    col::ColumnChunk{𝒯}
end

filepath(piter::PageIterator) = filepath(piter.col)
firstpageoffset(piter::PageIterator) = firstpageoffset(piter.col)

# TODO: how the fuck do we get the page metadata size?  thrift is making this a huge pain in the ass

function Base.iterate(piter::PageIterator, n::Integer=firstpageoffset(piter))
    n - firstpageoffset(piter) ≥ datalength(piter.col) && return nothing
    ph = readthrift(piter.data, Meta.PageHeader, n)
    p = Page(ph, n + δ)
    p, n + δ + datalength(p)
end


struct RowGroup
    columns::Vector{ColumnChunk}
    ℓ::Int  # size in bytes
    nrows::Int
    offset::Union{Nothing,Int}
    compressed_ℓ::Union{Nothing,Int}
    ordinal::Union{Nothing,Int}
end

function RowGroup(rg::Meta.RowGroup)
    RowGroup(ColumnChunk.(rg.columns), rg.total_byte_size, rg.num_rows, thriftget(rg, :file_offset, nothing),
             thriftget(rg, :total_compressed_size, nothing), thriftget(rg, :ordinal, nothing))
end
