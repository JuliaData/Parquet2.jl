
struct Dataset{ℱ<:FileManager} <: ParquetTable
    file_manager::ℱ
    meta_orig::Meta.FileMetaData
    schema::SchemaNode
    row_groups::Vector{RowGroup}
    name_index::NameIndex
    partition_tree::PartitionNode
    partition_column_names::OrderedSet{String}
    metadata::Dict{String,Any}
end

function Base.push!(ds::Dataset, rg::RowGroup)
    merge!(ds.fetchers, rg.fetchers)
    push!(ds.row_groups, rg)
end

function Dataset(fm::FileManager; support_legacy::Bool=true)
    v = get(fm)
    isparquet(v) || error("invalid parquet Dataset $p")
    m = readmeta(v)
    r = SchemaNode(m.schema; support_legacy)
    ptree = PartitionNode(fm)
    pnames = OrderedSet(columnnames(ptree))
    rgs = m.row_groups |> Map(rg -> RowGroup(fm, r, rg, ptree)) |> collect
    nidx = (pnames, children(r) |> Map(name)) |> Cat() |> collect |> NameIndex
    Dataset{typeof(fm)}(fm, m, r, rgs, nidx, ptree, pnames, unpack_thrift_metadata(m))
end

function Dataset(p::AbstractPath; use_mmap::Bool=is_mmapable_path(p), kw...)
    if isdir(p)
        p = joinpath(p, "_metadata")
        isfile(p) || throw(ArgumentError("directory $(dirname(p)) does not contain a parquet metadata file"))
    elseif !isfile(p)
        throw(ArgumentError("$p does not exist"))
    end
    Dataset(FileManager(p; use_mmap); kw...)
end
Dataset(p::AbstractString; kw...) = Dataset(AbstractPath(p); kw...)
Dataset(io::IO; kw...) = Dataset(FileManager(read(io)); kw...)
Dataset(v::AbstractVector{UInt8}; kw...) = Dataset(FileManager(v); kw...)

FileManager(ds::Dataset) = ds.file_manager

Base.dirname(ds::Dataset) = dirname(ds.file_manager)

partition_column_names(ds::Dataset) = ds.partition_column_names

"""
    pathof(ds::Parquet2.Dataset)

Get the path of the file containing the main metadata for dataset `ds`.
"""
Base.pathof(ds::Dataset) = isnothing(ds.path) ? nothing : ds.path

nbytes(ds::Dataset) = ds |> FileManager |> get |> length

_min_parquet_size() = 2*length(MAGIC) + FOOTER_LENGTH

isparquet(v::CacheVector) = v[1:length(MAGIC)] == MAGIC && length(v) ≥ _min_parquet_size()

function readmetalength(v::CacheVector)
    j = length(v) - length(MAGIC) - FOOTER_LENGTH + 1
    only(reinterpret(Int32, v[j:(j+3)]))
end
readmetalength(ds::Dataset) = readmetalength(ds.metadata_fetcher)

function readmeta(v::CacheVector)
    ℓ = readmetalength(v)
    a = length(v) - length(MAGIC) - FOOTER_LENGTH - ℓ + 1
    # this is not an ideal way of doing it but thrift is a pain in the ass and the
    # metadata is nearly at the end anyway
    m = readthrift(v[a:end], Meta.FileMetaData)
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
