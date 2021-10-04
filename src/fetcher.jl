
"""
    Fetcher

Abstract type for retrieving byte arrays from arbitrary sources.
"""
abstract type Fetcher end

Base.getindex(f::Fetcher, ab::AbstractUnitRange) = fetch(f, ab)
Base.firstindex(f::Fetcher) = 1
Base.lastindex(f::Fetcher) = length(f)


"""
    PageBuffer

Represents a view into a byte buffer that guarantees the underlying data is a `Vector{UInt8}`.
"""
struct PageBuffer
    v::Vector{UInt8}
    a::Int
    b::Int
end

Base.view(pb::PageBuffer, δ::Integer=0) = view(pb.v, (pb.a + δ):pb.b)

Base.firstindex(pb::PageBuffer) = pb.a
Base.lastindex(pb::PageBuffer) = pb.b

Base.length(pb::PageBuffer) = pb.b - pb.a + 1


"""
    GenericFetcher

Wraps a function which fetches byte arrays to provide a `Fetcher` interface.
"""
struct GenericFetcher{ℱ} <: Fetcher
    ℓ::Int
    𝒻::ℱ
end

Base.length(f::GenericFetcher) = f.ℓ

fetch(f::GenericFetcher, ab::AbstractUnitRange) = f.𝒻(ab)

PageBuffer(f::GenericFetcher, a::Integer, b::Integer) = PageBuffer(f.𝒻(a:b), a, b)


struct VectorFetcher <: Fetcher
    v::Vector{UInt8}
end

Base.length(f::VectorFetcher) = length(f.v)

"""
    fetch(f::Fetcher, ab)

Fetch the byte range `ab`.  This always copies.  To avoid copying, use `PageBuffer` which is non-copying
when possible.
"""
fetch(f::VectorFetcher, ab::AbstractUnitRange) = f.v[ab]

PageBuffer(f::VectorFetcher, a::Integer, b::Integer) = PageBuffer(f.v, a, b)

"""
    FetchStream <: IO

An `IO` stream that returns bytes from a [`Fetcher`](@ref) object by fetching chunks
of a pre-determined size.  Will pull new data only on construction and when reading
requires unfetched data.

## Constructors
```julia
FetchStream(f::Fetcher, r::AbstractUnitRange, n::Integer=length(r))
```

## Arguments
- `f`: the fetcher to pull data with
- `r`: a range giving the initial block of bytes.  will be fetched on construction
- `n`: number of bytes to pull if new data needs to be pulled.
"""
mutable struct FetchStream{ℱ<:Fetcher} <: IO
    fetcher::ℱ
    r::UnitRange{Int}
    n::Int  # number of bytes to pull
    io::IOBuffer
end

function FetchStream(f::Fetcher, r::AbstractUnitRange=1:DEFAULT_METADATA_FETCH_SIZE, n::Integer=length(r))
    r = first(r):min(length(f), last(r))
    FetchStream{typeof(f)}(f, r, n, IOBuffer(fetch(f, r), read=true, write=true))
end

"""
    positionindex(fio::FetchStream)

Returns the index corresponding to the position of the local buffer, corresponding
to the index of the *next* byte pulled.
"""
positionindex(fio::FetchStream) = first(fio.r) + position(fio.io)

Base.position(fio::FetchStream) = positionindex(fio) - 1

"""
    fetchnext!(fio::FetchStream)

Fetch the next block of data.
"""
function fetchnext!(fio::FetchStream)
    mark(fio.io)
    seekend(fio.io)
    n = positionindex(fio)
    m = min(length(fio.fetcher), n + fio.n - 1)
    write(fio.io, fetch(fio.fetcher, n:m))
    fio.r = first(fio.r):m
    reset(fio.io)
    fio
end

function Base.read(fio::FetchStream, ::Type{UInt8})
    last(fio.r) < positionindex(fio) < length(fio.fetcher) && fetchnext!(fio)
    read(fio.io, UInt8)
end

function Base.unsafe_read(fio::FetchStream, p::Ptr{UInt8}, n::UInt)
    m = min(positionindex(fio)+n-1, length(fio.fetcher))
    last(fio.r) < positionindex(fio) && fetchnext!(fio)
    unsafe_read(fio.io, p, n)
end

Base.eof(fio::FetchStream) = positionindex(fio) > length(fio.fetcher)

Fetcher(io::IO) = IOFetcher(io)

is_mmapable_path(p::AbstractPath) = false
is_mmapable_path(p::SystemPath) = true

function Fetcher(p::AbstractPath; use_mmap::Bool=is_mmapable_path(p))
    v = use_mmap ? Mmap.mmap(p) : read(p)
    VectorFetcher(v)
end

Fetcher(p::AbstractString) = Fetcher(AbstractPath(p))

Fetcher(v::AbstractVector{UInt8}) = VectorFetcher(v)


#TODO: when doing docs, be sure to note how performance much better for very large subsets
struct CacheVector{ℱ} <: AbstractArray{UInt8,1}
    cache::LRU{UnitRange{Int},Vector{UInt8}}
    subset_length::Int
    n_subsets::Int
    fetcher::ℱ
end

Base.size(v::CacheVector) = (length(v.fetcher),)

Base.IndexStyle(::Type{<:CacheVector}) = IndexLinear()

_make_index_range(v::CacheVector, a::Integer) = ((a-1)*v.subset_length + 1):min(length(v), a*v.subset_length)

Base.get!(v::CacheVector, r::AbstractUnitRange{<:Integer}) = get!(() -> fetch(v.fetcher, r), v.cache, r)

Base.@propagate_inbounds function subsetindex(v::CacheVector, i::Integer)
    @boundscheck checkbounds(v, i)
    a, b = fldmod1(i, v.subset_length)
    _make_index_range(v, a), b
end

function Base.getindex(v::CacheVector, i::Int)
    sidx, r = subsetindex(v, i)
    w = get!(v, sidx)
    @inbounds w[r]
end

function Base.getindex(v::CacheVector, ab::AbstractUnitRange{<:Integer})
    @boundscheck checkbounds(v, ab)
    a1, b1 = fldmod1(first(ab), v.subset_length)
    a2, b2 = fldmod1(last(ab), v.subset_length)
    if a1 == a2
        sidx = _make_index_range(v, a1)
        w = get!(v, sidx)
        @inbounds w[b1:b2]
    else
        # now we have to cleverly concatenate sections of arrays without too much extra allocation
        idxs = a1:a2 |> Map(α -> _make_index_range(v, α))
        idxs |> Map(idx -> get!(v, idx)) |> Enumerate() |> Map() do (i, w)
            if i == 1
                w[b1:end]
            elseif i == (a2 - a1 + 1)
                w[1:b2]
            else
                w
            end
        end |> Cat() |> collect
    end
end

Base.getindex(v::CacheVector, ::Colon) = getindex(v, firstindex(v):lastindex(v))

default_subset_length(f::VectorFetcher) = length(f)

ncached(v::CacheVector) = length(v.cache)

function _CacheVector_nopreload(f::Fetcher; subset_length::Integer=default_subset_length(f),
                                max_subsets::Integer=typemax(Int))
    nsbs = ÷(length(f), subset_length, RoundUp) 
    CacheVector(LRU{UnitRange{Int},Vector{UInt8}}(;maxsize=max_subsets), subset_length, nsbs, f)
end

function CacheVector(f::Fetcher;
                     subset_length::Integer=default_subset_length(f),
                     max_subsets::Integer=typemax(Int),
                    )
    _CacheVector_nopreload(f; subset_length, max_subsets)
end
function CacheVector(f::VectorFetcher;
                     subset_length::Integer=default_subset_length(f),
                     max_subsets::Integer=typemax(Int),
                     preload::Bool=true,
                    )
    if preload
        c = LRU{UnitRange{Int},Vector{UInt8}}(;maxsize=max_subsets)
        c[1:length(f.v)] = f.v
        CacheVector(c, length(f.v), 1, f)
    else
        _CacheVector_nopreload(f; subset_length, max_subsets)
    end
end
CacheVector(v::AbstractVector{UInt8}; kw...) = CacheVector(VectorFetcher(v); kw...)

# TODO: verify this method is getting called
function PageBuffer(v::CacheVector, a::Integer, b::Integer)
    sidx1 = subsetindex(v, a)
    sidx2 = subsetindex(v, b)
    if sidx1 == sidx2
        PageBuffer(get!(v, sidx1), a - first(sidx1) + 1, b - first(sidx1) + 1)
    else
        w = v[a:b]
        PageBuffer(w, 1, length(w))
    end
end


mutable struct CacheIO{ℱ<:Fetcher} <: IO
    v::CacheVector{ℱ}
    pos::Integer
end

CacheIO(v::CacheVector) = CacheIO(v, 0)

Base.eof(io::CacheIO) = io.pos ≥ length(io.v)

Base.read(io::CacheIO, ::Type{UInt8})  = io.v[io.pos += 1]

#TODO: finish this!!!
function Base.unsafe_read(io::CacheIO, p::Ptr{UInt8}, n::UInt)

end

"""
    FileManager

Data structure containing references to `Fetcher` objects providing an interface to access any file in
a parquet file directory tree.  Is directory schema agnostic.
"""
struct FileManager{𝒫<:AbstractPath,ℱ<:Fetcher}
    main_path::𝒫  # this is guaranteed to be the path to main_fetcher
    main_fetcher::ℱ
    use_mmap::Bool
    fetchers::Dict{𝒫,ℱ}
end

Base.dirname(fm::FileManager) = dirname(fm.main_path)

Base.joinpath(fm::FileManager, a...) = joinpath(dirname(fm), a...)

mainpath(fm::FileManager) = fm.main_path

Base.get(fm::FileManager, p::AbstractPath) = get(fm.fetchers, abspath(p), fm.main_fetcher)
Base.get(fm::FileManager) = fm.main_fetcher

function addpath!(fm::FileManager, p::AbstractPath)
    fm.fetchers[abspath(p)] = Fetcher(p; fm.use_mmap)
end

"""
    FileManager(p::AbstractPath; use_mmap=true)

Create a Parquet2 file manager for root path `p`, using memory mapping for opening all files if
`use_mmap`.
"""
function FileManager(p::AbstractPath; use_mmap::Bool=is_mmapable_path(p))
    p = abspath(p)
    f = Fetcher(p; use_mmap)
    FileManager{typeof(p),typeof(f)}(p, f, use_mmap, Dict{typeof(p),typeof(f)}())
end

"""
    FileManager(v::AbstractVector, other_buffers::AbstractDict)

Create a Parquet2 file manager object directly only in-memory data.  Secondary buffers can be provided in a
dictionary with keys that are strings or `AbstractPath` objects giving the paths of the other buffers as
they would be specified in the parquet schema.
"""
function FileManager(v::AbstractVector{UInt8}, dct::AbstractDict=Dict())
    FileManager(Path(), Fetcher(v), false, Dict{AbstractPath,Fetcher}(Path(k)=>v for (k,v) ∈ dct))
end


