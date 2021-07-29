
struct Dataset
    data::Vector{UInt8}  #!TEMP: this is a paceholder until we figure out what it needs to look like
    version::Int
    schema::SchemaNode
    nrows::Int
    row_groups::Vector{RowGroup}
    metadata::Dict{String,String}
end

#TODO: this is of course very temporary
function Dataset(fname::AbstractString)
    v = Mmap.mmap(fname)
    if !isparquet(v)
        error("invalid parquet file $fname")
    end
    m = readmeta(v)
    sch = SchemaElement.(m.schema)
    File(v, readmeta(v), sch)
end

# TODO: this is temporary but the default was pissing me off
Base.show(io::IO, f::File) = print(io, "Parquet2.File($(datalength(f)))")

datalength(f::File) = length(f.data)

_min_parquet_size() = 2*length(MAGIC) + FOOTER_LENGTH

isparquet(io::IO, n::Integer=_min_parquet_size()) = fixedpos(o -> read(o, 4) == MAGIC, io) && (n ≥ _min_parquet_size())
isparquet(v::AbstractVector{UInt8}) = isparquet(IOBuffer(v), length(v))

function readmetalength(io::IO, n::Integer)
    fixedpos(io) do o
        seek(o, n - length(MAGIC) - FOOTER_LENGTH)
        read(o, Int32)
    end
end
readmetalength(v::AbstractVector{UInt8}) = readmetalength(IOBuffer(v), length(v))
readmetalength(f::File, v::AbstractVector{UInt8}=f.data) = readmetalength(IOBuffer(v), datalength(f))

readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TMemoryTransport(v)), 𝒯)
readthrift(io::IO, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TFileTransport(io)), 𝒯)

function readmeta(io::IO, n::Integer)
    ℓ = readmetalength(io, n)
    m = fixedpos(io) do o
        seek(o, n - length(MAGIC) - FOOTER_LENGTH - ℓ)
        readthrift(o, Meta.FileMetaData)
    end
    @debug("read parquet file metadata", m)
    m
end
readmeta(v::AbstractVector{UInt8}) = readmeta(IOBuffer(v), length(v))
readmeta(f::File, v::AbstractVector{UInt8}=f.data) = readmeta(IOBuffer(v), datalength(f))

