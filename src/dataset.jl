
struct Dataset{ℱ<:Fetcher} <: ParquetTable
    filename::String
    main_fetcher::ℱ
    fetchers::Dict{String,ℱ}  # filename => fetcher
    meta_orig::Meta.FileMetaData
    schema::SchemaNode
    row_groups::Vector{RowGroup}
    metadata::Dict{String,String}
end

#TODO: this is of course very temporary
function Dataset(fname::AbstractString;
                 support_legacy::Bool=true,
                )
    # somehow mmap does not check this... not sure if I consider that a bug or a feature
    isfile(fname) || throw(ArgumentError("file $f does not exist"))
    f = VectorFetcher(Mmap.mmap(fname))
    isparquet(f) || error("invalid parquet Dataset $fname")
    m = readmeta(f)
    r = SchemaNode(m.schema; support_legacy)
    rgs = RowGroup.((r,), m.row_groups, (f,))
    Dataset{typeof(f)}(fname, f, Dict{String,VectorFetcher}(), m, r, rgs, Dict{String,String}())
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

rowgroups(ds::Dataset) = ds.row_groups

nrowgroups(ds::Dataset) = length(ds.row_groups)

DataAPI.nrow(ds::Dataset) = sum(nrow, rowgroups(ds))

RowGroup(ds::Dataset, n::Integer) = rowgroups(ds)[n]

ColumnChunk(ds::Dataset, r::Integer, c::Union{Integer,AbstractString}) = ColumnChunk(RowGroup(ds, r), c)

function PageLoader(ds::Dataset, r::Integer, c::Union{Integer,AbstractString}, p::Integer=1)
    PageLoader(ds.schema, ColumnChunk(ds, r, c), p)
end

function Tables.columns(ds::Dataset)
    sch = Tables.schema(ds)
    if nrowgroups(ds) == 0
        NamedTuple(n=>Vector{t}() for (n,t) ∈ zip(sch.names, sch.types))
    elseif rowgroups(ds) == 1
        Tables.columns(RowGroup(ds, 1))
    else
        tbls = [Tables.columns(rg) for rg ∈ rowgroups(ds)]
        NamedTuple(n=>Vcat((tbls[i][n] for i ∈ 1:length(tbls))...) for n ∈ sch.names)
    end
end
