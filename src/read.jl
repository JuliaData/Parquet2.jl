
# element type of byte arrays in parquet columns
const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

#FIX: this is getting really messy... going to need the following
#- for plain encoded types other than arrays, return a view (like it currently does)
#- if *any* missings, might as well abandon and load into a new vector
#- for byte arrays, load into new vector but arrays themselves are views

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
convertvalue(pt::ParqFixedByteArray, v::StaticArray) = v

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

function _loadbitsplain_bits!(o::AbstractVector, v::AbstractVector, pl::PageLoader,
                              k::Integer=1,
                              pt::ParquetType=parqtype(pl),
                             )
    n = nvalues(pl)
    i = 1
    for j ∈ k:(k+n-1)
        ismissing(o[j]) && continue
        o[j] = convertvalue(pt, v[i])
        i += 1
    end
    nothing
end

function _loadbitsplain_bytearrays!(o::AbstractVector, pl::PageLoader,
                                    k::Integer=1,
                                    pt::ParquetType=parqtype(pl),
                                   )
    n = nvalues(pl)
    m = 1
    u = view(pl)
    for j ∈ k:(k+n-1)
        isassigned(o, j) && ismissing(o[j]) && continue
        ℓ = reinterpret(UInt32, view(u, m:(m+3)))[1]
        m += 4
        o[j] = convertvalue(pt, view(u, m:(m + ℓ - 1)))
        m += ℓ
    end
    nothing
end

function loadbitsplain!(o::AbstractVector, pl::PageLoader, k::Integer=1,
                        pt::ParquetType=parqtype(pl),
                        ::Type{ℬ}=juliabasetype(pl),
                       ) where {ℬ}
    n = nvalues(pl)
    if parqbasetype(pl) isa ParqBool  # they special cased this for some reason
        v = BitUnpackVector{Bool}(view(pl), 1, n)
        _loadbitsplain_bits!(o, v, pl, k, pt)
    elseif isbitstype(nonmissingtype(eltype(o)))
        v = reinterpret(ℬ, view(view(pl), 1:(pl.n_non_null*sizeof(ℬ))))
        _loadbitsplain_bits!(o, v, pl, k, pt)
    else
        _loadbitsplain_bytearrays!(o, pl, k, pt)
    end
    nothing
end

function loadbitsdict!(o::AbstractVector, lvls::AbstractVector, pl::PageLoader, k::Integer=1)
    n = nvalues(pl)
    io = IOBuffer(view(pl))
    w = Int(leb128decode(UInt32, io))
    pl.δ += position(io)
    hd = HybridDecoder{UInt32}(io, w, pl.n_non_null; nbytes=length(view(pl)))
    j = k
    for x ∈ hd
        isassigned(o[j]) && ismissing(o[j]) && continue
        o[j] = lvls[x+1]
    end
    nothing
end

function loadreplevels!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    m = maxreplevel(pl)
    if hasreplevels(pl)
        error("tried to load repetition levels; this indicates an unsupported nested data format is improperly\
              trying to load")
    end
    nothing
end

function loaddeflevels!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    m = maxdeflevel(pl)
    if !hasdeflevels(pl)
        pl.n_non_null = nvalues(pl)
        return nothing
    end
    io = IOBuffer(view(pl))
    hd = HybridDecoder{UInt32}(io, bitwidth(m), nvalues(pl))
    n_null = 0
    for (j, x) ∈ enumerate(hd)
        iszero(x) || continue
        n_null += 1
        v[j] = missing
    end
    pl.δ += position(io)
    pl.n_non_null = nvalues(pl) - n_null
    v
end

function load!(o::AbstractVector, pl::PageLoader, k::Integer=1,
               pt::ParquetType=parqtype(pl),
               ::Type{ℬ}=juliabasetype(pl),
               lvls=nothing
              ) where {ℬ}
    reset!(pl)
    loadreplevels!(o, pl, k)
    loaddeflevels!(o, pl, k)
    enc = encoding(pl)
    if enc == :plain
        loadbitsplain!(o, pl, k, pt, ℬ)
    elseif enc == :plain_dictionary  # deprecated
        loadbitsdict!(o, lvls, pl, k)
    elseif enc == :rle_dictionary
        loadbitsdict!(o, lvls, pl, k)
    else
        error("unknown encoding: $enc")
    end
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
    jt(zero(juliabasetype(c)))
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
        else
            # in this case we can use isassigned to determine if null
            Vector{jt}(undef, n)
        end
    else
        Vector{jt}(undef, n)  # no need for annoying shit
    end
end

function loaddictlevels(c::Column, pls=pageloaders_dictlevels(c))
    isempty(pls) && return nothing
    o = outputvector(c, pls |> Map(nvalues) |> sum)
    k = 1
    for pl ∈ pls
        load!(o, pl, k)
        k += nvalues(pl)
    end
    o
end

# should only be used if not dict-encoded
function loadallocate(c::Column, pls=pageloaders(c))
    o = outputvector(c)
    lvls = loaddictlevels(c)
    pls = pageloaders_data(c)
    # the below pt and jbt are evaluated here and propagated through for type stability
    # amazingly this doesn't seem necessary, but better safe than sorry I guess
    pt = parqtype(c)
    jbt = juliabasetype(c)
    k = 1
    for pl ∈ pls
        load!(o, pl, k, pt, jbt, lvls)
        k += nvalues(pl)
    end
    o
end

"""
    load(c::Column)
    load(rg::RowGroup, n::Union{Integer,AbstractString})
    load(v::AbstractVector)

**TODO:** rewrite this docs!
"""
function load(c::Column)
    # ignore unsupported nested column types
    if c.type isa Union{ParqTree,ParqMap,ParqList}
        @warn("column \"$(name(c))\" is nested and not supported by Parquet2.jl")
        return Fill(juliatype(c)(), nvalues(c))
    end
    try
        (juliamissingtype(c) ≡ Missing) && return Fill(missing, nvalues(c))
        pls = pageloaders(c)
        o = if shouldallocate(c)  # this is used for dicts if there are some non-dict-encoded
            loadallocate(c, pls)
        elseif isdictencoded(c)  # this is only used if *all* pages are dict encoded
            loaddict(c, pls)
        else
            loadnoallocate(c, pls)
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

