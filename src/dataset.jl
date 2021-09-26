
const DatasetPath = Union{AbstractPath,Nothing}


struct Dataset{ℱ<:Fetcher} <: ParquetTable
    directory::DatasetPath
    metadata_filename::String
    metadata_fetcher::ℱ
    fetchers::Dict{String,ℱ}  # filename => fetcher
    meta_orig::Meta.FileMetaData
    schema::SchemaNode
    row_groups::Vector{RowGroup}
    metadata::Dict{String,Any}
end

#FIX: need to provide directory and filename arguments

function Dataset(p::AbstractPath, f::Fetcher; support_legacy::Bool=true)
    isparquet(f) || error("invalid parquet Dataset $fname")
    m = readmeta(f)
    r = SchemaNode(m.schema; support_legacy)
    rgs = RowGroup.((r,), m.row_groups, (f,))
    Dataset{typeof(f)}(fname, f, Dict{String,VectorFetcher}(), m, r, rgs, unpack_thrift_metadata(m))
end

function Dataset(p::AbstractPath; kw...)
    p = if isfile(p)
        string(p)
    elseif isdir(p)
        pmeta = joinpath(p, "_metadata")
        isfile(pmeta) || throw(ArgumentError("directory $p does not contain a parquet metadata file"))
        string(pmeta)
    else
        throw(ArgumentError("$p does not exist"))
    end
    Dataset(p, Fetcher(p); kw...)
end
Dataset(p::AbstractString; kw...) = Dataset(AbstractPath(p); kw...)
Dataset(io::IO; kw...) = Dataset(nothing, Fetcher(io); kw...)
Dataset(v::AbstractVector{UInt8}; kw...) = Dataset(nothing, Fetcher(v); kw...)

nbytes(ds::Dataset) = length(ds.metadata_fetcher)

_min_parquet_size() = 2*length(MAGIC) + FOOTER_LENGTH

isparquet(f::Fetcher) = f[1:length(MAGIC)] == MAGIC && length(f) ≥ _min_parquet_size()

function readmetalength(f::Fetcher)
    j = length(f) - length(MAGIC) - FOOTER_LENGTH + 1
    only(reinterpret(Int32, f[j:(j+3)]))
end
readmetalength(ds::Dataset) = readmetalength(ds.metadata_fetcher)

function readmeta(f::Fetcher)
    ℓ = readmetalength(f)
    a = length(f) - length(MAGIC) - FOOTER_LENGTH - ℓ + 1
    # the below copies because Thrift.jl require it
    m = readthrift(Vector(f[a:end]), Meta.FileMetaData)
    @debug("read parquet Dataset metadata")
    m
end

metadata(ds::Dataset) = ds.metadata
metadata(ds::Dataset, k::AbstractString) = metadata(ds)[k]

rowgroups(ds::Dataset) = ds.row_groups

nrowgroups(ds::Dataset) = length(ds.row_groups)

DataAPI.nrow(ds::Dataset) = sum(nrow, rowgroups(ds))

RowGroup(ds::Dataset, n::Integer) = rowgroups(ds)[n]

Base.length(ds::Dataset) = nrowgroups(ds)

Base.getindex(ds::Dataset, n::Integer) = RowGroup(ds, n)

function Base.iterate(ds::Dataset, n::Integer=1)
    n > nrowgroups(ds) && return nothing
    RowGroup(ds, n), n+1
end

Column(ds::Dataset, r::Integer, c::Union{Integer,AbstractString}) = Column(RowGroup(ds, r), c)

function PageLoader(ds::Dataset, r::Integer, c::Union{Integer,AbstractString}, p::Integer=1)
    PageLoader(ds.schema, Column(ds, r, c), p)
end

function load(ds::Dataset, n::Union{Integer,AbstractString})
    if nrowgroups(ds) == 0
        Vector{juliatype(t, n)}()
    elseif nrowgroups(ds) == 1
        load(RowGroup(ds, 1), n)
    else
        Vcat((load(rg, n) for rg ∈ rowgroups(ds))...)
    end
end

Tables.partitions(ds::Dataset) = rowgroups(ds)
