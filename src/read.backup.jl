
# element type of byte arrays in parquet columns
const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

function _loadbitsnullable(::Type{𝒯}, w::AbstractVector{𝒯}, r::AbstractVector{<:Integer}) where {𝒯}
    v = Vector{Union{𝒯,Missing}}(undef, length(r))
    i = 1
    @inbounds for j ∈ 1:length(r)
        if r[j] > 0
            v[j] = w[i]
            i += 1
        else
            v[j] = missing
        end
    end
    v
end

function _load_byte_arrays(u::AbstractVector{UInt8}, n::Integer)
    v = Vector{ByteArrayView}(undef, n)
    k = 1
    @inbounds for i ∈ 1:n
        ℓ = reinterpret(UInt32, view(u, k:(k+3)))[1]
        k += 4
        v[i] = view(u, k:(k + ℓ - 1))
        k += ℓ
    end
    v
end

function _loadbitsnullable(::Type{<:Array}, u::AbstractVector{UInt8}, r::AbstractVector{<:Integer})
    v = Vector{Union{Missing,ByteArrayView}}(undef, length(r))
    k = 1
    @inbounds for (i, ρ) ∈ enumerate(r)
        if ρ == 0
            v[i] = missing
            continue
        end
        # should try to confirm this isn't too slow...
        ℓ = reinterpret(UInt32, view(u, k:(k+3)))[1]
        k += 4
        v[i] = view(u, k:(k + ℓ - 1))
        k += ℓ
    end
    v
end

function loaddeflevels!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    m = maxlevel(pl)
    haslevels(pl) || return nothing
    io = IOBuffer(view(pl))
    n_null = decodehybrid_missings!(v, io, bitwidth(m), nvalues(pl), idx)
    pl.δ += position(io)
    pl.n_non_null = nvalues(pl) - n_null
    v
end

loaddeflevels!(pl::PageLoader) = _loadlevels!(maxdeflevel, hasdeflevels, pl)

function loadreplevels!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    m = maxreplevel(pl)
    if hasreplevels(pl)
        error("tried to load repetition levels; this indicates an unsupported nested data format is improperly\
              trying to load")
    end
    nothing
end

#TODO: this is going to look totally different depending on whether any nulls are present
# if yes, we have to construct an entire vector from scratch, otherwise it's just a view

function loadbitsplain(::Type{𝒯}, pl::PageLoader, ::Nothing=nothing) where {𝒯}
    n = nvalues(pl)
    if parqbasetype(pl) isa ParqBool  # they special cased this for some reason
        BitUnpackVector{Bool}(view(pl), 1, n)
    elseif isbitstype(𝒯)
        reinterpret(𝒯, view(view(pl), 1:(n*sizeof(𝒯))))
    else
        _load_byte_arrays(view(pl), n)
    end
end
loadbitsplain(pl::PageLoader, ::Nothing=nothing) = loadbitsplain(juliabasetype(pl), pl, nothing)

function loadbitsplain!(v::Vector{Union{Missing,𝒯}}, pl::PageLoader, idx::Integer=1) where {𝒯}
    v = view(pl)
    u = if parqbasetype(pl) isa ParqBool  # they special cased this for some reason
        BitUnpackVector{Bool}(view(pl), 1, nvalues(pl))
    elseif isbitstype(𝒯)
        # note that the page may contain padding, so it's not sufficient to determine length of view
        reinterpret(𝒯, view(v, 1:(pl.n_non_null*sizeof(𝒯))))
    else
        v
    end
    _loadbitsnullable(𝒯, u, r)
end
loadbitsplain(pl::PageLoader, r::AbstractVector) = loadbitsplain(juliabasetype(pl), pl, r)

# since this can only be used for "dremel levels" or boos, bit width is always 1
function loadbitshybrid(::Type{𝒯}, pl::PageLoader, ::Nothing=nothing;
                        width::Integer=1) where {𝒯}
    decodehybrid(Vector{𝒯}, IOBuffer(view(pl)), width, nvalues(pl); nbytes=length(view(pl)))
end
loadbitshybrid(pl::PageLoader, ::Nothing=nothing; width::Integer=1) = loadbitshybrid(juliabasetype(pl), pl, nothing; width)

function loadbitshybrid(::Type{𝒯}, pl::PageLoader, r::AbstractVector;
                        width::Integer=1) where {𝒯}
    v = decodehybrid(Vector{𝒯}, IOBuffer(view(pl)), width, pl.n_non_null; nbytes=length(view(pl)))
    _loadbitsnullable(𝒯, v, r)
end
loadbitshybrid(pl::PageLoader, r::AbstractVector; width::Integer=1) = loadbitshybrid(juliabasetype(pl), pl, r; width)

function loadbitshybrid_dictrefs(pl::PageLoader, r::Union{AbstractVector,Nothing}=nothing)
    io = IOBuffer(view(pl))
    width = Int(leb128decode(UInt32, io))
    pl.δ += position(io)
    loadbitshybrid(UInt32, pl, r; width)
end

#FIX: this is getting really messy... going to need the following
#- for plain encoded types other than arrays, return a view (like it currently does)
#- if *any* missings, might as well abandon and load into a new vector
#- for byte arrays, load into new vector but arrays themselves are views

function loadbits!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    reset!(pl)
    r = loadreplevels!(pl)  # these are currently unused
    d = loaddeflevels!(pl)
    enc = encoding(pl)
    if enc == :plain
        loadbitsplain(pl, d)
    elseif enc == :plain_dictionary  # deprecated
        isdictpool(pl) ? loadbitsplain(pl) : loadbitshybrid_dictrefs(pl, d)
    elseif enc == :rle_dictionary
        isdictpool(pl) ? loadbitsplain(pl) : loadbitshybrid_dictrefs(pl, d)
    else
        error("unkown encoding: $enc")
    end
end
function loadbits(pl::PageLoader)
    jt = juliamissingbasetype(pl)
    v = Vector{jt}(jt >: Missing ? missing : undef, nvalues(pl))
    loadbits!(v, pl)
end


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

#FIX: not done!!!
function _load_direct!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    if juliatype(pl) <: StaticArray
        for i ∈ idx:(idx+nvalues(pl))
            v[i] = convertvalue(parqtype(pl), x)
        end
    else

    end
end

# it's important to give eltype here because sometimes BroadcastArray gives up
function _load_direct(pl::PageLoader)
    # StaticArrays does scary shit with conversions
    if juliatype(pl) <: StaticArray
        BroadcastArray(x -> convertvalue(parqtype(pl), x), loadbits(pl))
    else
        # need this type assertion; sometimes type inference from BroadcastArray gives up
        BroadcastArray{juliamissingtype(pl)}(x -> convertvalue(parqtype(pl), x), loadbits(pl))
    end
end

function load!(v::AbstractVector, pl::PageLoader, idx::Integer=1)
    if parqtype(pl) isa ParqMissing
        nvalues(pl)
    elseif isdictencoded(pl)
        pl.page.header isa DictionaryPageHeader ? _load_direct!(v, pl, idx) : loadbits!(v, pl, idx)
    else
        _load_direct!(pl, idx)
    end
end

function load(pl::PageLoader)
    if parqtype(pl) isa ParqMissing
        Fill(missing, nvalues(pl))
    elseif isdictencoded(pl)
        pl.page.header isa DictionaryPageHeader ? _load_direct(pl) : loadbits(pl)
    else
        _load_direct(pl)
    end
end

function _split_dictionary_pages(pl)
    𝒻 = p -> p.page.header isa DictionaryPageHeader
    filter(𝒻, pl), Iterators.Filter(!𝒻, pl)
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

function pageloaders(c::Column)
    r = c.parallel_decompression ? tcollect : collect
    1:npages(c) |> Map(i -> PageLoader(c, i)) |> r
end

function loadinsert(c::Column)
    pls = pageloaders(c)
    #TODO: might not have to be special for dictionary but not sure yet
    o = if isdictencoded(c)
        vs, rs = _split_dictionary_pages(pl)
        # this is inefficient but there is no way to determine how many values we have
        vs = vcat_check_single(load.(vs))
        w = Vector{UInt32}(undef, nvalues(c))
        idx = 1  # starting index to insert on
        for r ∈ rs
            idx += load!(w, r, idx)
        end
        PooledVector(vs, w)
    else
    end
end

"""
    load(c::Column)
    load(rg::RowGroup, n::Union{Integer,AbstractString})
    load(v::AbstractVector)

Load the column into an `AbstractVector`.  This is done as lazily as possible by default, so indexing the
resulting `AbstractVector` may not be very efficient.  One can call `v[:]` or `copy(v)` to materialize
this into a normally formatted vector (may be expensive to allocate).  Columns can be loaded from
`RowGroup`s by name or number.

`load(v::AbstractVector)` is the identity since columns which are inferred from directory schema partitions
are already stored as `AbstractVector`s in the schema, so this function is used to provide a common interface
for `Column` and `AbstractVector` objects.
"""
function load(c::Column)
    # ignore unsupported nested column types
    if c.type isa Union{ParqTree,ParqMap,ParqList}
        @warn("column \"$(name(c))\" is nested and not supported by Parquet2.jl")
        return Fill(juliatype(c)(), nvalues(c))
    end
    #FIX: need to completely rework this; having so many separate allocations is *NOT* ok
    # it takes *waay* longer than a single allocation of the same size
    # pyarrow for example sometimes outputs a shitload of pages
    # NOTE: can probably get away with only guaranteeing single alloc if one of the following:
    # - dictionary encoding
    # - strings (becuase we wind up having to allocate instead of taking views)
    try
        # this allows for parallel decompression by page
        pl = 1:npages(c) |> Map(i -> PageLoader(c, i)) |> tcollect
        o = if isdictencoded(c)
            vs, rs = _split_dictionary_pages(pl)
            vs = vcat_check_single(load.(vs))
            # this allows for mixed dictionary columns which *does* happen
            rs |> Map(r -> isdictencoded(r) ? PooledVector(vs, load(r)) : load(r)) |> collect |> vcat_check_single
        else
            vcat_check_single(load.(pl))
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

