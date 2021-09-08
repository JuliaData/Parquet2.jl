using Parquet2, Tables

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher, FetcherIO
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

includet("generate.jl")

testload(name::AbstractString) = Dataset(testparq(name))

function getcol(ds, n)
    c = ds.row_groups[1].columns[n]
    Parquet2.pages!(c)
    c
end

getloader(ds, n) = PageLoader(ds.schema, getcol(ds, n))


# testing

function wtff()
    legacytestload("mr_times.parq") |> DataFrame
end

pd = pythontestload("mr_times.parq")

ds = testload("mr_times.parq")

