
struct Dataset{ℱ<:Fetcher}
    filename::String
    main_fetcher::ℱ
    fetchers::Dict{String,ℱ}  # filename => fetcher
    meta_orig::Meta.FileMetaData
    schema::SchemaNode
    nrows::Int
    row_groups::Vector{RowGroup}
    metadata::Dict{String,String}
end

#TODO: this is of course very temporary
function Dataset(fname::AbstractString)
    f = VectorFetcher(Mmap.mmap(fname))
    isparquet(f) || error("invalid parquet Dataset $fname")
    m = readmeta(f)
    sch = SchemaNode(m.schema)
    rgs = RowGroup.(m.row_groups, (f,))
    Dataset{typeof(f)}(fname, f, Dict{String,VectorFetcher}(), m, sch, 0, rgs, Dict{String,String}())
end

#TEMP: this is temporary but the default was pissing me off
Base.show(io::IO, f::Dataset) = print(io, "Parquet2.Dataset($(length(f)))")

Base.length(f::Dataset) = length(f.data_main)

_min_parquet_size() = 2*length(MAGIC) + FOOTER_LENGTH

isparquet(f::Fetcher) = f[1:length(MAGIC)] == MAGIC && length(f) ≥ _min_parquet_size()

function readmetalength(f::Fetcher)
    j = length(f) - length(MAGIC) - FOOTER_LENGTH + 1
    only(reinterpret(Int32, f[j:(j+3)]))
end
readmetalength(ds::Dataset) = readmetalength(ds.main_fetcher)

readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TMemoryTransport(v)), 𝒯)
readthrift(io::IO, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TFileTransport(io)), 𝒯)

function readthrift(io::IO, ::Type{𝒯}, i::Integer) where {𝒯}
    fixedpos(io) do o
        seek(o, i-1)
        readthrift(o, 𝒯)
    end
end
readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}, i::Integer) where {𝒯} = readthrift(IOBuffer(v), 𝒯, i-1)

#TODO: ok, now how the hell are we going to handle reading thrift??

function readthriftδ(io::IO, ::Type{𝒯}, i::Integer=1) where {𝒯}
    seek(io, i-1)
    n = position(io)
    o = read(TCompactProtocol(TFileTransport(io)), 𝒯)
    δ = position(io) - n
    o, δ
end
readthriftδ(v::AbstractVector{UInt8}, ::Type{𝒯}, i::Integer=1) where {𝒯} = readthriftδ(IOBuffer(v), 𝒯, i)

function readmeta(f::Fetcher)
    ℓ = readmetalength(f)
    a = length(f) - length(MAGIC) - FOOTER_LENGTH - ℓ + 1
    # the below copies because Thrift.jl require it
    m = readthrift(Vector(f[a:end]), Meta.FileMetaData)
    @debug("read parquet Dataset metadata")
    m
end

