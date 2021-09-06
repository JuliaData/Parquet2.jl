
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
function Dataset(fname::AbstractString;
                 support_legacy::Bool=true,
                )
    f = VectorFetcher(Mmap.mmap(fname))
    isparquet(f) || error("invalid parquet Dataset $fname")
    m = readmeta(f)
    r = SchemaNode(m.schema; support_legacy)
    rgs = RowGroup.((r,), m.row_groups, (f,))
    Dataset{typeof(f)}(fname, f, Dict{String,VectorFetcher}(), m, r, 0, rgs, Dict{String,String}())
end

#TEMP: this is temporary but the default was pissing me off
Base.show(io::IO, f::Dataset) = print(io, "Parquet2.Dataset($(length(f)))")

Base.length(ds::Dataset) = length(ds.main_fetcher)

_min_parquet_size() = 2*length(MAGIC) + FOOTER_LENGTH

isparquet(f::Fetcher) = f[1:length(MAGIC)] == MAGIC && length(f) ≥ _min_parquet_size()

function readmetalength(f::Fetcher)
    j = length(f) - length(MAGIC) - FOOTER_LENGTH + 1
    only(reinterpret(Int32, f[j:(j+3)]))
end
readmetalength(ds::Dataset) = readmetalength(ds.main_fetcher)

function readmeta(f::Fetcher)
    ℓ = readmetalength(f)
    a = length(f) - length(MAGIC) - FOOTER_LENGTH - ℓ + 1
    # the below copies because Thrift.jl require it
    m = readthrift(Vector(f[a:end]), Meta.FileMetaData)
    @debug("read parquet Dataset metadata")
    m
end

#TODO: the below is a (probably temporary) first shot at an API for Dataset

DataAPI.ncol(ds::Dataset) = length(children(ds.schema))

column_schema_nodes(ds::Dataset) = children(ds.schema)

Base.names(ds::Dataset) = [n.name for n ∈ column_schema_nodes(ds)]

SchemaNode(ds::Dataset, n::Integer) = column_schema_nodes(ds)[n]
SchemaNode(ds::Dataset, name::AbstractString) = ds.schema[[name]]

parqtype(ds::Dataset, n::Union{Integer,AbstractString}) = parqtype(SchemaNode(ds, n))

juliatype(ds::Dataset, n::Union{Integer,AbstractString}) = juliatype(SchemaNode(ds, n))

coltypes(ds::Dataset) = [juliatype(n) for n ∈ column_schema_nodes(ds)]

rowgroups(ds::Dataset) = ds.row_groups

nrowgroups(ds::Dataset) = length(ds.row_groups)

RowGroup(ds::Dataset, n::Integer) = rowgroups(ds)[n]

ColumnChunk(ds::Dataset, r::Integer, c::Integer) = ColumnChunk(RowGroup(ds, r), c)

PageLoader(ds::Dataset, r::Integer, c::Integer, p::Integer=1) = PageLoader(ds.schema, ColumnChunk(ds, r, c), p)

