
BitIntegers.@define_integers 96


"""
    decompose(x::UInt96)

Decompose the `UInt96` into a `UInt64` (the first 8 bytes) and a
`UInt32` (the last 4 bytes).  This is needed because of the way
the legacy 96-bit timestamps are stored.
"""
function decompose(x::UInt96)
    r = Ref(x)
    GC.@preserve x begin
        ϖ = pointer_from_objref(r)
        a = unsafe_load(convert(Ptr{UInt64}, ϖ))
        b = unsafe_load(convert(Ptr{UInt32}, ϖ)+8)
    end
    a, b
end


abstract type ParquetType end

# for non-leaf nodes
struct ParqNoType <: ParquetType end
juliatype(::ParqNoType)::Type{Nothing} = Nothing

abstract type ParquetBitsType <: ParquetType end

struct ParqBool <: ParquetBitsType end
juliatype(::ParqBool)::Type{Bool} = Bool

struct ParqUInt8 <: ParquetBitsType end
juliatype(::ParqUInt8)::Type{UInt8} = UInt8

struct ParqInt8 <: ParquetBitsType end
juliatype(::ParqInt8)::Type{Int8} = Int8

struct ParqUInt16 <: ParquetBitsType end
juliatype(::ParqUInt16)::Type{UInt16} = UInt16

struct ParqInt16 <: ParquetBitsType end
juliatype(::ParqInt16)::Type{Int16} = Int16

struct ParqUInt32 <: ParquetBitsType end
juliatype(::ParqUInt32)::Type{UInt32} = UInt32

struct ParqInt32 <: ParquetBitsType end
juliatype(::ParqInt32)::Type{Int32} = Int32

struct ParqUInt64 <: ParquetBitsType end
juliatype(::ParqUInt64)::Type{UInt64} = UInt64

struct ParqInt64 <: ParquetBitsType end
juliatype(::ParqInt64)::Type{Int64} = Int64

struct ParqInt96 <: ParquetBitsType end
juliatype(::ParqInt96) = UInt96

struct ParqFloat32 <: ParquetBitsType end
juliatype(::ParqFloat32)::Type{Float32} = Float32

struct ParqFloat64 <: ParquetBitsType end
juliatype(::ParqFloat64)::Type{Float64} = Float64

struct ParqByteArray <: ParquetBitsType end
juliatype(::ParqByteArray)::Type{Vector{UInt8}} = Vector{UInt8}

struct ParqFixedByteArray{N} <: ParquetBitsType end
juliatype(::ParqFixedByteArray{N}) where {N} = SVector{N,UInt8}

valuesize(::ParqFixedByteArray{N}) where {N} = N

abstract type ParquetLogicalType <: ParquetType end

struct ParqDecimal <: ParquetLogicalType
    scale::Int  # this is negative from theirs because their convention is dumb
    precision::Int
end
juliatype(::ParqDecimal)::Type{Dec64} = Dec64

ParqDecimal(t::Meta.DecimalType) = ParqDecimal(-t.scale, t.precision)

# we don't yet support arbitrary precision decimals
DecFP.Dec64(pd::ParqDecimal, x::Real) = Dec64(sign(x), x, pd.scale)
DecFP.Dec64(pd::ParqDecimal, x::SVector) = Dec64(pd, concat_integer(x))

struct ParqString <: ParquetLogicalType end
juliatype(::ParqString)::Type{String} = String

struct ParqMap{𝒦,𝒱} <: ParquetLogicalType end
juliatype(::ParqMap{𝒦,𝒱}) where {𝒦,𝒱} = Dict{𝒦,𝒱}

struct ParqEnum{ℐ} <: ParquetLogicalType end
juliatype(::ParqEnum{ℐ}) where {ℐ} = ℐ

struct ParqDate <: ParquetLogicalType end
juliatype(::ParqDate)::Type{Date} = Date

struct ParqJSON <: ParquetLogicalType end
juliatype(::ParqJSON) = AbstractDict{Symbol,Any}

struct ParqBSON <: ParquetLogicalType end
juliatype(::ParqBSON) = AbstractDict{String,Any}

Dates.Date(pd::ParqDate, x) = Date(1970,1,1) + Day(x)

function _parq_timetype_exponent(t)
    u = t.unit
    u′ = if !isnothing(thriftget(u, :MILLIS, nothing))
        -3
    elseif !isnothing(thriftget(u, :MICROS, nothing))
        -6
    elseif !isnothing(thriftget(u, :NANOS, nothing))
        -9
    else
        nothing
    end
end

struct ParqTime <: ParquetLogicalType
    exponent::Union{Int,Nothing}  # cannot error in cases where this is unknown
end
juliatype(::ParqTime)::Type{Time} = Time

ParqTime(t::Meta.TimeType) = ParqTime(_parq_timetype_exponent(t))

function Dates.Time(pt::ParqTime, x)
    𝒯 = if pt.exponent == -3
        Millisecond
    elseif pt.exponent == -6
        Microsecond
    elseif pt.exponent == -9
        Nanosecond
    else
        throw(ArgumentError("unsupported Time type with exponent $(pt.exponent)"))
    end
    Time(0) + 𝒯(x)
end

struct ParqDateTime <: ParquetLogicalType
    exponent::Union{Int,Nothing}  # cannot error in cases where this is unknown
end
juliatype(::ParqDateTime)::Type{DateTime} = DateTime

ParqDateTime(t::Meta.TimestampType) = ParqDateTime(_parq_timetype_exponent(t))

Dates.DateTime(pdt::ParqDateTime, x) = unix2datetime(fld(x, 10^(-pdt.exponent)))

function Dates.DateTime(pdt::ParqDateTime, x::UInt96)
    a, b = decompose(x)
    d = Date(1970,1,1) - Day(2440588) + Day(b)  # who the fuck knows
    t = Time(0) + Nanosecond(a)
    DateTime(d, t)
end

# note that these have a normal base type but it doesn't matter which
struct ParqMissing <: ParquetLogicalType end
juliatype(::ParqMissing)::Type{Missing} = Missing

struct ParqUUID <: ParquetLogicalType end
juliatype(::ParqUUID)::Type{UUID} = UUID

"""
    ParqUnknown{𝒯}

Represents a parquet type that could not be identified.  This stores information obtained from the metadata
so that objects of the type can be handled elsewhere.  The type parameter is the parquet type of the base type.
"""
struct ParqUnknown{𝒯<:ParquetBitsType} <: ParquetLogicalType
    basetype::𝒯
    legacy_type_code::Union{Int,Nothing}
end
juliatype(u::ParqUnknown) = juliatype(u.basetype)

ParqUnknown(t::ParquetType, c::Union{Integer,Nothing}=nothing) = ParqUnknown{typeof(t)}(t, c)


# seriously, WTF
function _thrift_extract_from_union(u)
    for ϕ ∈ propertynames(u)
        hasproperty(u, ϕ) && return getproperty(u, ϕ)
    end
end

function parqbasetype(s::Meta.SchemaElement)
    hasproperty(s, :_type) || return ParqNoType()
    parqbasetype(s._type, thriftget(s, :type_length, 0))
end
parqbasetype(t::Integer, pt::ParquetType) = parqbasetype(t, valuesize(pt))
function parqbasetype(t::Integer, ℓ::Integer=0)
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
        ParqFixedByteArray{ℓ}()
    else
        error("schema has invalid bits type $t, this may indicate a corrupt schema")
    end
end

function _legacy_parqtype(s::Meta.SchemaElement)
    # if it doesn't have the field, the type is considered known but we default to the base type
    hasproperty(s, :converted_type) || return parqbasetype(s)
    t = s.converted_type
    if t == 0
        ParqString()
    elseif t == 1
        error("nested types not yet implemented")
    elseif t == 2
        error("nested types not yet implemented")
    elseif t == 3
        error("nested types not yet implemented")
    elseif t == 4
        # enum type is read as a string
        ParqString()
    elseif t == 5
        ParqDecimal()
    elseif t == 6
        ParqDate()
    elseif t == 7
        ParqTime(-3)
    elseif t == 8
        ParqTime(-6)
    elseif t == 9
        ParqDateTime(-3)
    elseif t == 10
        ParqDateTime(-6)
    elseif t == 11
        ParqUInt8()
    elseif t == 12
        ParqUInt16()
    elseif t == 13
        ParqUInt32()
    elseif t == 14
        ParqUInt64()
    elseif t == 15
        ParqInt8()
    elseif t == 16
        ParqInt16()
    elseif t == 17
        ParqInt32()
    elseif t == 18
        ParqInt64()
    elseif t == 19
        ParqJSON()
    elseif t == 20
        ParqBSON()
    else
        # can't identify so we handle best we can
        ParqUnknown(parqbasetype(s), t)
    end
end

function parqtype(s::Meta.SchemaElement;
                  support_legacy::Bool=true)
    if support_legacy && thriftget(s, :_type, -1) == 3
        return ParqDateTime(nothing)
    end
    hasproperty(s, :logicalType) || return _legacy_parqtype(s)
    t = _thrift_extract_from_union(s.logicalType)
    if t isa Meta.DecimalType
        ParqDecimal(t)
    elseif t isa Meta.StringType
        ParqString()
    elseif t isa Meta.DateType
        ParqDate()
    elseif t isa Meta.TimeType
        ParqTime(t)
    elseif t isa Meta.TimestampType
        ParqDateTime(t)
    elseif t isa Meta.NullType
        ParqMissing()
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
    name_lookup::Dict{String,Int}  # for child names
    field_id::Union{Nothing,Int}
    elsize::Int  # really shouldn't be here, but the format absolutely *insists*.  dumb.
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

SchemaNode(t::ParquetTable, n::Integer) = column_schema_nodes(t)[n]
SchemaNode(t::ParquetTable, name::AbstractString) = root_schema_node(t)[[name]]

function SchemaNode(s::Meta.SchemaElement, children::OrderedDict=OrderedDict{<:AbstractString,<:SchemaNode}();
                    support_legacy::Bool=true)
    fid = thriftget(s, :field_id, nothing)
    rtype = thriftgetenum(Meta.FieldRepetitionType, s, :repetition_type, :required)
    elsize = thriftget(s, :type_length, 0)
    hasnulls = rtype ≠ :required
    isrepeated = rtype == :repeated
    t = parqtype(s; support_legacy)
    lkp = Dict{String,Int}(n=>i for (i, n) ∈ enumerate(keys(children)))
    SchemaNode{typeof(t)}(s.name, t, children, lkp, fid, elsize, hasnulls, isrepeated)
end

parqtype(s::SchemaNode) = s.type

juliatype(s::SchemaNode) = juliatype(parqtype(s))

juliamissingtype(s::SchemaNode) = s.hasnulls ? Union{Missing,juliatype(s)} : juliatype(s)

function SchemaNode(ss::AbstractVector{<:Meta.SchemaElement}, i::Integer=1;
                    support_legacy::Bool=true)
    s = ss[i]
    cidx = hasproperty(s, :num_children) ? [i+j for j ∈ 1:s.num_children] : []
    SchemaNode(s, OrderedDict(ss[j].name=>SchemaNode(ss, j; support_legacy) for j ∈ cidx);
               support_legacy)
end

namelookup(s::SchemaNode, n::AbstractString) = s.name_lookup[n]
namelookup(s::SchemaNode, n::Integer) = n  # easier to write generic functions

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


"""
    ColumnStatistics

A data structure for storing the statistics for a parquet column.
"""
struct ColumnStatistics{𝒯}
    min::Union{𝒯,Nothing}
    max::Union{𝒯,Nothing}
    n_null::Union{Int,Nothing}
    n_distinct::Union{Int,Nothing}
end

Base.minimum(s::ColumnStatistics) = s.min
Base.maximum(s::ColumnStatistics) = s.max

has_any_statistics(cs::ColumnStatistics) = !all(isnothing, (cs.min, cs.max, cs.n_null, cs.n_distinct))

function ColumnStatistics(t::ParquetType, c::Meta.Column)
    𝒯 = juliatype(t)
    st = thriftget(c, :statistics, nothing)
    isnothing(st) && return ColumnStatistics{𝒯}(nothing, nothing, nothing, nothing)
    mn = thriftget(c, :min_value, nothing)
    isnothing(mn) && (mn = thriftget(c, :min, nothing))
    isnothing(mn) || (mn = reinterpret(𝒯, mn)[1])
    mx = thriftget(c, :max_value, nothing)
    isnothing(mx) && (mx = thriftget(c, :max, nothing))
    isnothing(mx) || (mx = reinterpret(𝒯, mx)[1])
    ColumnStatistics{𝒯}(mn, mx, thriftget(c, :null_count, nothing), thriftget(c, :distinct_count, nothing))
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
        IndexPageHeader(h.index_page_header)
    elseif t == 2
        DictionaryPageHeader(h.dictionary_page_header)
    elseif t == 3
        DataPageHeader(h.data_page_header_v2)
    else
        error("unknown page type $t")
    end
end

encoding(h::PageHeader) = h.encoding


struct Page{ℰ,ℋ<:PageHeader}
    header::ℋ
    ℓ::Int
    compressed_ℓ::Int
    crc::Union{Nothing,Int}
    buffer::PageBuffer
end

iscompressed(p::Page) = p.ℓ ≠ p.compressed_ℓ

function pagelength(ph::Meta.PageHeader)
    # this check is needed because it's not in general true that compressed size is smaller
    if ph.compressed_page_size == ph.uncompressed_page_size
        ph.uncompressed_page_size
    else
        ph.compressed_page_size
    end
end

# this always gives the length of the (decompressed) page view
nbytes(p::Page) = p.ℓ

nvalues(p::Page) = p.header.n

encoding(p::Page) = encoding(p.header)

function Page(h::Meta.PageHeader, buf::PageBuffer)
    η = pageheader(h)
    Page{η.encoding,typeof(η)}(η, h.uncompressed_page_size, h.compressed_page_size,
                               thriftget(h, :crc, nothing), buf)
end

Base.view(p::Page, δ::Integer=0) = view(p.buffer, δ)

#TODO: rewrite this to store all metadata, don't see the point in not doing that

# this can have arbitrarily many pages, in newer versions there is a page index
struct Column{𝒯<:ParquetType,𝒮<:ParquetBitsType,ℱ<:Fetcher}
    type::𝒯
    basetype::𝒮
    file_path::AbstractPath
    fetcher::ℱ
    schema_path::Vector{String}
    schema::SchemaNode
    node::SchemaNode{𝒯}
    startindex::Int
    n::Int  # number of values
    ℓ::Int  # size in bytes
    compressed_ℓ::Int
    metadata::Dict{String,Any}
    data_page_offset::Int
    index_page_offset::Union{Int,Nothing}
    dict_page_offset::Union{Int,Nothing}
    statistics::ColumnStatistics
    pages::Vector{Page}
    compression_codec::Symbol
    compressor::Function
    decompressor::Function
end

Base.Pair(kv::Meta.KeyValue) = kv.key=>thriftget(kv, :value, "")
Base.Dict(kv::AbstractVector{<:Meta.KeyValue}) = Dict{String,String}(Pair.(kv))

filepath(col::Column) = col.file_path

# pretty sure this is always true, but it makes me a bit nervous
nbytes(col::Column) = col.compressed_ℓ

startindex(col::Column) = col.startindex
endindex(col::Column) = startindex(col) + nbytes(col) - 1

fetch(col::Column) = fetch(col.fetcher, startindex(col):endindex(col))

parqtype(col::Column) = col.type
parqbasetype(col::Column) = col.basetype

juliatype(col::Column) = juliatype(parqtype(col))
juliabasetype(col::Column) = juliatype(parqbasetype(col))

function juliamissingtype(col::Column)
    col.node.hasnulls ? Union{Missing,juliatype(col)} : juliatype(col)
end

nvalues(col::Column) = col.n

iscompressed(col::Column) = col.ℓ ≠ col.compressed_ℓ

isdictencoded(col::Column) = any(p -> p.header isa DictionaryPageHeader, pages(col))

# this only works from the root node for now
SchemaNode(r::SchemaNode, col::Column) = r[col.schema_path]

maxreplevel(col::Column) = maxreplevel(col.schema, col.schema_path)
maxdeflevel(col::Column) = maxdeflevel(col.schema, col.schema_path)

function initial_page_offset(c::Meta.Column)
    m = c.meta_data
    o = m.data_page_offset
    hasproperty(m, :index_page_offset) && (o = min(o, m.index_page_offset))
    hasproperty(m, :dictionary_page_offset) && (o = min(o, m.dictionary_page_offset))
    o
end

metadata(col::Column) = col.metadata
metadata(col::Column, k::AbstractString) = metadata(col)[k]

function Column(r::SchemaNode, c::Meta.Column, p::AbstractPath, f::Fetcher=Fetcher(p))
    m = c.meta_data
    schp = m.path_in_schema
    n = r[schp]
    t = parqbasetype(m._type, n.elsize)
    meta = unpack_thrift_metadata(m)
    cmp = getcompressor(m.codec)
    dcmp = getdecompressor(m.codec)
    Column{typeof(n.type),typeof(t),typeof(f)}(n.type, t, p, f, schp, r, n,
                                               initial_page_offset(c)+1, m.num_values,
                                               m.total_uncompressed_size,
                                               m.total_compressed_size,
                                               meta, m.data_page_offset,
                                               thriftget(m, :index_page_offset, nothing),
                                               thriftget(m, :dict_page_offset, nothing),
                                               ColumnStatistics(n.type, c),
                                               Page[], Symbol(m.codec), cmp, dcmp)
end

struct PageIterator
    col::Column
    metadata_fetch_size::Int

    PageIterator(col::Column, n::Integer=2048) = new(col, n)
end

filepath(piter::PageIterator) = filepath(piter.col)

startindex(piter::PageIterator) = startindex(piter.col)
endindex(piter::PageIterator) = endindex(piter.col)

Base.IteratorSize(::PageIterator) = Base.SizeUnknown()

function Base.iterate(piter::PageIterator, idx::Integer=startindex(piter))
    idx ≥ endindex(piter) && return nothing
    fio = FetcherIO(piter.col.fetcher, idx:(idx+piter.metadata_fetch_size))
    ph, δ = readthriftδ(fio, Meta.PageHeader)
    a = idx + δ
    b = a + pagelength(ph) - 1
    p = Page(ph, PageBuffer(piter.col.fetcher, a, b))
    p, b+1
end

function pages!(col::Column; metadata_fetch_size::Integer=2048)
    empty!(col.pages)
    for p ∈ PageIterator(col, metadata_fetch_size)
        push!(col.pages, p)
    end
    col.pages
end
pages(col::Column) = isempty(col.pages) ? pages!(col) : col.pages

npages(col::Column) = length(pages(col))


mutable struct PageLoader{𝒯<:ParquetType,𝒮<:ParquetBitsType,ℱ,
                          ℰ,ℋ<:PageHeader,𝒱<:AbstractVector{UInt8}}
    column::Column{𝒯,𝒮,ℱ}
    page::Page{ℰ,ℋ}
    view::𝒱
    δ::Int
    n_non_null::Int

    function PageLoader(col::Column{𝒯,𝒮,ℱ}, p::Page{ℰ,ℋ}) where {𝒯,𝒮,ℱ,ℰ,ℋ}
        v = col.decompressor(view(p))
        new{𝒯,𝒮,ℱ,ℰ,ℋ,typeof(v)}(col, p, v, 0, nvalues(p))
    end
end

function reset!(pl::PageLoader)
    pl.δ = 0
    pl.n_non_null = nvalues(pl.page)
    pl
end

PageLoader(col::Column, i::Integer=1) = PageLoader(col, pages(col)[i])

Base.getindex(col::Column, i::Integer) = PageLoader(col, i)

startindex(pl::PageLoader) = startindex(pl.page)
endindex(pl::PageLoader) = endindex(pl.page)

nbytes(pl::PageLoader) = nbytes(pl.page)

Base.view(pl::PageLoader) = view(pl.view, (1+pl.δ):length(pl.view))

decompressedview(pl::PageLoader) = pl.column.decompressor(view(pl))

maxreplevel(pl::PageLoader) = maxreplevel(pl.column)
maxdeflevel(pl::PageLoader) = maxdeflevel(pl.column)

parqtype(pl::PageLoader) = parqtype(pl.column)
parqbasetype(pl::PageLoader) = parqbasetype(pl.column)

juliabasetype(pl::PageLoader) = juliabasetype(pl.column)

juliatype(pl::PageLoader) = juliatype(pl.column)

juliamissingtype(pl::PageLoader) = juliamissingtype(pl.column)

nvalues(pl::PageLoader) = nvalues(pl.page)

encoding(pl::PageLoader) = encoding(pl.page)

isdictencoded(pl::PageLoader) = encoding(pl) ∈ (:plain_dictionary, :rle_dictionary)

isdictpool(pl::PageLoader) = pl.page.header isa DictionaryPageHeader

hasnullmask(pl::PageLoader, md::Integer=maxdeflevel(pl)) = md ≥ 1 && !isdictpool(pl)


struct PartitionNode{𝒫<:AbstractPath}
    is_root::Bool
    path::𝒫
    name::String
    value::String
    children::Vector{PartitionNode{𝒫}}
end

AbstractTrees.children(n::PartitionNode) = n.children

function PartitionNode(wlk, dir::AbstractPath; is_root::Bool=false)
    name, value = if is_root
        "", ""
    else
        o = split(string(filename(dir)), "=")
        # we assume that if this only has one element it is the name
        length(o) == 1 ? (o[1], "") : (o[1], o[2])
    end
    # wlk is result of walkpath; must only be called once because of remote file systems
    ch = wlk |> Filter(p -> parent(p) == dir) |> Filter(p -> occursin("=", string(filename(p)))) |> collect
    # the below is because lazy recursion is horribly confusing
    ch = [PartitionNode(wlk, p; is_root=false) for p ∈ ch]
    PartitionNode{typeof(dir)}(is_root, dir, name, value, ch)
end
function PartitionNode(wlk, dir::AbstractPath,
                       paths::AbstractVector{<:AbstractPath};  # paths of actual parquet files
                       is_root::Bool=true)
    pp = paths |> Map(parents) |> Cat() |> Set
    wlk = wlk |> Filter(isdir) |> Filter(p -> p ∈ pp) |> collect
    # on remote filesystems walkpath may not be cheap, only call once
    PartitionNode(wlk, dir; is_root)
end
function PartitionNode(dir::AbstractPath, paths::AbstractVector{<:AbstractPath}; is_root::Bool=true)
    PartitionNode(collect(walkpath(dir)), dir, paths; is_root)
end
function PartitionNode(dir::AbstractPath; is_root::Bool=true)
    # very important that `walkdir` is only called once, that's why we have this separate method
    wlk = walkpath(dir) |> collect
    # this is for ensuring we only utilize directories that actually contain parquets
    paths = wlk |> Filter(p -> startswith(extension(p), "par")) |> collect
    isempty(paths) && throw(ArgumentError("no parquet files found in $dir"))
    PartitionNode(wlk, dir, paths; is_root)
end

# use this function to create a dict that lives in RowGroups
function columns(n::PartitionNode{𝒫}, dir::𝒫, ℓ::Integer) where {𝒫<:AbstractPath}
    ns = PreOrderDFS(n) |> Filter(ν -> !ν.is_root) |> Filter(ν -> ν.path ∈ parents(dir)) |> Map() do ν
        ν.name => Fill{String}(ν.value, ℓ)
    end |> Dict
end


struct RowGroup{ℱ<:FileManager} <: ParquetTable
    file_manager::ℱ
    schema::SchemaNode
    columns::Vector{Column}
    ℓ::Int  # size in bytes
    nrows::Int
    startindex::Union{Nothing,Int}
    compressed_ℓ::Union{Nothing,Int}
    ordinal::Union{Nothing,Int}
    partition_names::Vector{String}
    partition_name_lookup::Dict{String,Int}
    partition_columns::Vector{Fill{String,1}}
end

function _construct_column(r::SchemaNode, c::Meta.Column, fm::FileManager)
    m = c.meta_data
    p = thriftget(c, :file_path, "")
    if isempty(p)
        p = mainpath(fm)
        f = get(fm)
    else
        p = joinpath(fm, p)
        f = addpath!(fm, p)
    end
    Column(r, c, p, f)
end

# determine if the row group is part of a hive partition schema
function _hive_partition_cols(fm::FileManager, cols, nrows)
    names, o = Vector{String}(), Vector{Fill{String,1}}()
    foldl(==, cols |> Map(c -> c.file_path)) || return names, o
    path = first(cols).file_path
    path = dirname(relative(fm, path)).segments
    isempty(path) && return names, o
    path |> Map(s -> occursin("=", s)) |> all || return names, o
    for p ∈ path
        # note yet sure if this is sufficient or they allow some crazy elaborate edge cases
        k, v = split(p, "=")
        push!(names, String(k))
        push!(o, Fill(String(v), nrows))
    end
    names, o
end

function RowGroup(fm::FileManager, r::SchemaNode, rg::Meta.RowGroup)
    idx = hasproperty(rg, :file_offset) ? rg.file_offset+1 : nothing
    cols = rg.columns |> Map(c -> _construct_column(r, c, fm)) |> collect
    partnames, partcols = _hive_partition_cols(fm, cols, rg.num_rows)
    RowGroup{typeof(fm)}(fm, r, cols, rg.total_byte_size, rg.num_rows,
                         idx,
                         convertnothing(Int, thriftget(rg, :total_compressed_size, nothing)),
                         convertnothing(Int, thriftget(rg, :ordinal, nothing)),
                         partnames, Dict(partnames .=> 1:length(partnames)), partcols,
                        )
end

function namelookup(rg::RowGroup, n::AbstractString)
    o = get(rg.partition_name_lookup, n, nothing)
    isnothing(o) ? namelookup(rg.schema, n) : o
end

is_hive_partitioned(rg::RowGroup) = !isempty(rg.partition_names)

DataAPI.nrow(rg::RowGroup) = rg.nrows

nbytes(rg::RowGroup) = rg.ℓ

# these only return real columns, not partition cols. This is deliberate
Column(rg::RowGroup, n::Integer) = rg.columns[n]
Column(rg::RowGroup, n::AbstractString) = Column(rg, namelookup(rg.schema, n))

PageLoader(rg::RowGroup, c::Column, p::Integer=1) = PageLoader(c, p)
PageLoader(rg::RowGroup, n::Union{Integer,AbstractString}, p::Integer=1) = PageLoader(Column(rg, n), p)

isnrowsknown(rg::RowGroup) = true

Base.length(rg::RowGroup) = length(rg.partition_columns) + length(rg.columns)

Base.names(rg::RowGroup) = (rg.partition_names, column_schema_nodes(t) |> Map(n -> n.name)) |> Cat() |> collect

function Base.getindex(rg::RowGroup, n::Integer)
    if n < 1
        throw(BoundsError(rg, n))
    elseif n ≤ length(rg.partition_columns)
        rg.partition_columns[n]
    elseif n ≤ length(rg)
        Column(rg, n - length(rg.partition_columns))
    else
        throw(BoundsError(rg, n))
    end
end
Base.getindex(rg::RowGroup, n::AbstractString) = rg[namelookup(rg, n)]

function Base.iterate(rg::RowGroup, n::Integer=1)
    n > length(rg) && return nothing
    rg[n]; n+1
end

Tables.columns(rg::RowGroup) = NamedTuple(Symbol(n)=>load(rg, n) for n ∈ names(rg))

#TODO: so wtf do we do about dataset then???
