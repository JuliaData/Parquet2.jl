
struct Dataset{𝒱<:AbstractVector{UInt8}}
    filename::String
    data_main::𝒱
    data::Dict{String,𝒱}  # filename => buffer
    meta_orig::Meta.FileMetaData
    schema::SchemaNode
    nrows::Int
    row_groups::Vector{RowGroup}
    metadata::Dict{String,String}
end

#TODO: this is of course very temporary
function Dataset(fname::AbstractString)
    v = Mmap.mmap(fname)
    if !isparquet(v)
        error("invalid parquet Dataset $fname")
    end
    m = readmeta(v)
    sch = SchemaNode(m.schema)
    rgs = RowGroup.(m.row_groups, (v,))
    Dataset{typeof(v)}(fname, v, Dict{String,Vector{UInt8}}(), readmeta(v), sch, 0, rgs, Dict{String,String}())
end

# TODO: this is temporary but the default was pissing me off
Base.show(io::IO, f::Dataset) = print(io, "Parquet2.Dataset($(datalength(f)))")

datalength(f::Dataset) = length(f.data_main)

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
readmetalength(f::Dataset, v::AbstractVector{UInt8}=f.data_main) = readmetalength(IOBuffer(v), datalength(f))

readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TMemoryTransport(v)), 𝒯)
readthrift(io::IO, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TFileTransport(io)), 𝒯)

function readthrift(io::IO, ::Type{𝒯}, i::Integer) where {𝒯}
    fixedpos(io) do o
        seek(o, i-1)
        readthrift(o, 𝒯)
    end
end
readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}, i::Integer) where {𝒯} = readthrift(IOBuffer(v), 𝒯, i-1)

function readthriftδ(io::IO, ::Type{𝒯}, i::Integer=1) where {𝒯}
    seek(io, i-1)
    n = position(io)
    o = read(TCompactProtocol(TFileTransport(io)), 𝒯)
    δ = position(io) - n
    o, δ
end
readthriftδ(v::AbstractVector{UInt8}, ::Type{𝒯}, i::Integer=1) where {𝒯} = readthriftδ(IOBuffer(v), 𝒯, i)

function readmeta(io::IO, n::Integer)
    ℓ = readmetalength(io, n)
    m = fixedpos(io) do o
        seek(o, n - length(MAGIC) - FOOTER_LENGTH - ℓ)
        readthrift(o, Meta.FileMetaData)
    end
    @debug("read parquet Dataset metadata", m)
    m
end
readmeta(v::AbstractVector{UInt8}) = readmeta(IOBuffer(v), length(v))
readmeta(f::Dataset, v::AbstractVector{UInt8}=f.data_main) = readmeta(IOBuffer(v), datalength(f))

