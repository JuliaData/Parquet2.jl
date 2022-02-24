
# element type of byte arrays in parquet columns
const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

"""
    convertvalue(pt::ParquetType, x)

Provided the parquet encoded value `x` convert it to the Julia object appropriate for the parquet type `pt`.
"""
convertvalue(::ParquetType, ::Missing) = missing
convertvalue(pt::ParquetType, x) where {𝒯} = convert(juliatype(pt), x)
convertvalue(::ParqString, x::AbstractVector{UInt8}) = String(x)
convertvalue(::ParqString, x::Vector{UInt8}) = String(copy(x))
convertvalue(pt::ParqDateTime, x) = DateTime(pt, x)
convertvalue(pt::ParqDate, x) = Date(pt, x)
convertvalue(pt::ParqTime, x) = Time(pt, x)
# fixed-length strings will have trailing 0x00 bytes that should be omitted
convertvalue(pt::ParqString, x::SVector{N,UInt8}) where {N} = rstrip(String(x), Char(0x00))
convertvalue(pt::ParqDecimal, x::Integer) = Dec64(pt, x)
convertvalue(pt::ParqDecimal, x::StaticArray) = Dec64(pt, x)
convertvalue(pt::ParqUUID, x::StaticArray) = UUID(staticarray2int(UInt128, x))

# ensure this doesn't try to do something crazy
convertvalue(::ParqFixedByteArray, v::StaticArray) = v

convertvalue(::ParqJSON, x::AbstractVector{UInt8}) = JSON3.read(x, Union{Dict{String,Any},Vector{Any}})
convertvalue(pt::ParqJSON, x::AbstractString) = convertvalue(pt, codeunits(x))

# unfortunately LightBSON requires us to make this into a regular Vector
convertvalue(::ParqBSON, x::AbstractVector{UInt8}) = bson_read(Vector(x))

# the following are to resolve method ambiguities
for PT ∈ (:ParqDateTime, :ParqDate, :ParqTime)
    @eval convertvalue(::$PT, ::Missing) = missing
end

struct VectorWithStatistics{𝒯,𝒱<:AbstractVector{𝒯}} <: AbstractVector{𝒯}
    statistics::ColumnStatistics  # for now this is not fully typed in case of nulls
    data::𝒱

    VectorWithStatistics(stats::ColumnStatistics, v::AbstractVector) = new{eltype(v),typeof(v)}(stats, v)
end

Base.size(v::VectorWithStatistics) = size(v.data)

Base.getindex(v::VectorWithStatistics, i::Int) = v.data[i]::eltype(v)

Base.IndexStyle(::Type{<:VectorWithStatistics}) = IndexLinear()

Base.minimum(v::VectorWithStatistics) = v.statistics.min ≡ nothing ? minimum(v) : v.statistics.min
Base.maximum(v::VectorWithStatistics) = v.statistics.max ≡ nothing ? maximum(v) : v.statistics.max

function Base.count(::typeof(ismissing), v::VectorWithStatistics)
    v.statistics.n_null ≡ nothing ? count(ismissing, v) : v.statistics.n_null
end
Base.count(::typeof(!ismissing), v::VectorWithStatistics) = length(v) - count(ismissing, v)

function _loadplain_bits!(o::AbstractVector, v::AbstractVector, pl::PageLoader,
                          k::Integer=1,
                          pt::ParquetType=parqtype(pl),
                         )
    n = nvalues(pl)
    i = 1
    for j ∈ k:(k+n-1)
        isassigned(o, j) && ismissing(o[j]) && continue
        o[j] = convertvalue(pt, v[i])
        i += 1
    end
    nothing
end

function _loadplain_bytearrays!(o::AbstractVector, pl::PageLoader,
                                k::Integer=1,
                                pt::ParquetType=parqtype(pl),
                                u::AbstractVector=view(pl),
                               )
    n = nvalues(pl)
    m = 1
    for j ∈ k:(k+n-1)
        isassigned(o, j) && ismissing(o[j]) && continue
        ℓ = reinterpret(UInt32, view(u, m:(m+3)))[1]
        m += 4
        o[j] = convertvalue(pt, view(u, m:(m + ℓ - 1)))
        m += ℓ
    end
    nothing
end

function _loadbitsplain_bytearrays(pl::PageLoader)
    o = Vector{ByteArrayView}(undef, nvalues(pl))
    _loadbitsplain_bytearrays!(o, pl)
end

function _loadplain!(o::AbstractVector, pl::PageLoader, k::Integer=1,
                    pt::ParquetType=parqtype(pl),
                    ::Type{ℬ}=juliabasetype(pl),
                   ) where {ℬ}
    n = nvalues(pl)
    if parqbasetype(pl) isa ParqBool  # they special cased this for some reason
        v = BitUnpackVector{Bool}(view(pl), 1, n)
        _loadplain_bits!(o, v, pl, k, pt)
    elseif isbitstype(nonmissingtype(eltype(o))) || parqbasetype(pl) isa ParqFixedByteArray
        v = reinterpret(ℬ, view(view(pl), 1:(pl.n_non_null*sizeof(ℬ))))
        _loadplain_bits!(o, v, pl, k, pt)
    else
        _loadplain_bytearrays!(o, pl, k, pt)
    end
    nothing
end

function loadbits(pl::PageLoader)
    reset!(pl)
    hasdeflevels(pl) && error("tried to load a nullable page from a view")
    encoding(pl) == :plain || error("tried to load a non plain-encoded page from a view")
    n = nvalues(pl)
    jbt = juliabasetype(pl)
    if parqbasetype(pl) isa ParqBool
        BitUnpackVector{Bool}(view(pl), 1, n)
    elseif isbitstype(jbt)
        reinterpret(jbt, view(view(pl), 1:(n*sizeof(jbt))))
    else
        _loadbitsplain_bytearrays(pl)
    end
end

# function boundary for type stability, though there are still some issues
function _loaddict!(o::AbstractVector, lvls::AbstractVector, n::Int,
                    w::Int, hd::HybridDecoder, oidx, k::Int=1)
    for (j, x) ∈ zip(oidx, hd)
        o[j] = lvls[x+1]
    end
    nothing
end
function _loaddict!(o::AbstractVector, lvls::AbstractVector, pl::PageLoader, k::Integer=1, io=IOBuffer(view(pl)))
    n = nvalues(pl)
    w = Int(leb128decode(UInt32, io))
    pl.δ += position(io)
    hd = HybridDecoder{UInt32}(io, w, pl.n_non_null; nbytes=length(view(pl)))
    oidx = Iterators.Filter(j -> !(isassigned(o, j) && ismissing(o[j])), 1:length(o))
    _loaddict!(o, lvls, n, w, hd, oidx, k)
end

function loadreplevels!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    m = maxreplevel(pl)
    if hasreplevels(pl)
        error("tried to load repetition levels; this indicates an unsupported nested data format is improperly\
              trying to load")
    end
    nothing
end

function loaddeflevels!(v::AbstractVector, pl::PageLoader, k::Integer=1, io::IO=IOBuffer(view(pl)))
    # separate io argument is for type stability
    n = nvalues(pl)
    m = maxdeflevel(pl)
    if !hasdeflevels(pl)
        pl.n_non_null = nvalues(pl)
        return nothing
    end
    hd = HybridDecoder{UInt32}(io, bitwidth(m), n)
    n_null = 0
    for (j, x) ∈ zip(k:(k+n-1), hd)
        iszero(x) || continue
        n_null += 1
        v[j] = missing
    end
    pl.δ += position(io)
    pl.n_non_null = n - n_null
    v
end

function _load!(o::AbstractVector, pl::PageLoader, k::Integer=1,
                pt::ParquetType=parqtype(pl),
                ::Type{ℬ}=juliabasetype(pl),
                lvls=nothing
               ) where {ℬ}
    reset!(pl)
    loadreplevels!(o, pl, k)
    loaddeflevels!(o, pl, k)
    enc = encoding(pl)
    if enc == :plain
        _loadplain!(o, pl, k, pt, ℬ)
    elseif enc == :plain_dictionary  # deprecated
        if isdictpool(pl)
            _loadplain!(o, pl, k, pt, ℬ)
        else
            _loaddict!(o, lvls, pl, k)
        end
    elseif enc == :rle_dictionary
        _loaddict!(o, lvls, pl, k)
    else
        error("unknown encoding: $enc")
    end
end

function loadallocate(pl::PageLoader, lvls=nothing)
    o = outputvector(pl)
    _load!(o, pl, 1, parqtype(pl), juliabasetype(pl), lvls)
end

function pageloaders(c::Column)
    r = c.parallel_decompression ? tcollect : collect
    pages(c) |> Map(p -> PageLoader(c, p)) |> r
end

pagereducer(c::Column) = c.parallel_decompression ? tcollect : collect

function pageloaders_dictlevels(c::Column)
    pages(c) |> Filter(isdictpool) |> Map(p -> PageLoader(c, p)) |> collect
end

function pageloaders_data(c::Column)
    pages(c) |> Filter(!isdictpool) |> Map(p -> PageLoader(c, p)) |> pagereducer(c)
end

"""
    _defaultvalue(c::Column)

Get the default value that will fill an output column constructed for `c`.  This is important because of the way
`missing`s are handled, it must be possible to determine which elements of an uninitialized array are null.
"""
function _defaultvalue(c::Column)
    jt = juliatype(c)
    if jt <: DecFP.DecimalFloatingPoint
        jt(0.0)
    else
        jt(zero(juliabasetype(c)))
    end
end

"""
    outputvector(c::Column)

Create an uninitialized output vector to which the values of column `c` can be written.  There is some subtlety in
the element type in cases where `missing` is present because of the different semantics for uninitialized arrays
for bits-types and non-bits-types.
"""
function outputvector(c::Column, n::Integer=nvalues(c))
    jt = juliamissingtype(c)
    if jt >: Missing
        t = nonmissingtype(jt)
        if isbitstype(t)
            o = Vector{jt}(undef, n)
            o .= _defaultvalue(c)
            o
        elseif t <: StaticVector
            # don't specify further than StaticVector to avoid conversion catastrophes
            Vector{Union{Missing,StaticVector}}(undef, n)
        else
            # in this case we can use isassigned to determine if null
            Vector{jt}(undef, n)
        end
    else
        Vector{jt}(undef, n)  # no need for annoying shit
    end
end

outputvector(pl::PageLoader) = outputvector(pl.column, nvalues(pl))

"""
    loaddictlevels(c::Column)

Load the dictionary levels from the column.  Returns `nothing` if the column has no dictionary encoding.
"""
function loaddictlevels(c::Column, pls=pageloaders_dictlevels(c))
    isempty(pls) && return nothing
    o = outputvector(c, pls |> Map(nvalues) |> sum)
    k = 1
    for pl ∈ pls
        _load!(o, pl, k)
        k += nvalues(pl)
    end
    o
end

"""
    _loadallocate(c::Column)

Load the column by allocating a new array for the output.  This is needed in most cases where the parquet memory
format is very different from Julia's.
"""
function _loadallocate(c::Column)
    o = outputvector(c)
    lvls = loaddictlevels(c)
    pls = pageloaders_data(c)
    # the below pt and jbt are evaluated here and propagated through for type stability
    # amazingly this doesn't seem necessary, but better safe than sorry I guess
    pt = parqtype(c)
    jbt = juliabasetype(c)
    k = 1
    for pl ∈ pls
        _load!(o, pl, k, pt, jbt, lvls)
        k += nvalues(pl)
    end
    o
end

"""
    _loaddirect(c::Column)

Load the column `c` as a `BroadcastArray` over a view, that is, avoiding allocations as much as possible.
"""
function _loaddirect(c::Column)
    pls = pageloaders_data(c)
    pt = parqtype(c)
    u = vcat_check_single(loadbits.(pls))
    if juliabasetype(c) <: StaticArray
        BroadcastArray(x -> convertvalue(pt, x), u)
    else
        BroadcastArray{juliamissingtype(c)}(x -> convertvalue(pt, x), u)
    end
end

"""
    load(c::Column)
    load(rg::RowGroup, n::Union{Integer,AbstractString})

Deserialize the column `c` (or the `n`th column of `rg`).  The column will be decompressed and converted into
a format which is readable by Julia.  How this is done depends on the column.  If the column has nulls,
is a dictionary column or the `always_allocate` option is set, a new array will be allocated for all data.
This is often unavoidable because the parquet memory format is so different from Julia's (and other languages)
in-memory format.  In simpler cases, the column will be a view of decompressed data or, if there is no compression,
a view directly into the underlying data buffer which is lazily converted.
"""
function load(c::Column)
    # ignore unsupported nested column types
    if c.type isa Union{ParqTree,ParqMap,ParqList}
        @warn("column \"$(name(c))\" is nested and not supported by Parquet2.jl")
        return Fill(juliatype(c)(), nvalues(c))
    end
    try
        (juliamissingtype(c) ≡ Missing) && return Fill(missing, nvalues(c))
        o = if shouldallocate(c)  # this is used for dicts if there are some non-dict-encoded
            _loadallocate(c)
        elseif isdictencoded(c)  # this is only used if *all* pages are dict encoded
            # in the future this can get a dedicated method, but it's probably not going to
            # be a drastic improvement
            _loadallocate(c)
        else
            _loaddirect(c)
        end
        has_any_statistics(c.statistics) && (o = VectorWithStatistics(c.statistics, o))
        o
    catch e
        @error("column \"$(name(c))\" hit an error when loading", exception=e, column=c)
        rethrow(e)
    end
end
load(rg::RowGroup, n::Union{Integer,AbstractString}) = load(rg[n])

# this is makes columns that are just vectors compatible with the interface
load(v::AbstractVector) = v

