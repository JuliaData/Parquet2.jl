
abstract type Fetcher end

Base.getindex(f::Fetcher, ab::AbstractUnitRange) = fetch(f, ab)
Base.firstindex(f::Fetcher) = 1
Base.lastindex(f::Fetcher) = length(f)


# for guaranteeing a Vector{UInt8} for working in pages
struct PageBuffer
    v::Vector{UInt8}
    a::Int
    b::Int
end

Base.view(pb::PageBuffer) = view(pb.v, pb.a:pb.b)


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

fetch(f::VectorFetcher, ab::AbstractUnitRange) = f.v[ab]

PageBuffer(f::VectorFetcher, a::Integer, b::Integer) = PageBuffer(f.v, a, b)

#TODO: will need something for reading a small but unknown amount of data for thrift metadata
