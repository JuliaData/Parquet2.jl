using Parquet2, Tables

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher, FetcherIO
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

includet("generate.jl")

testload(name::AbstractString) = Dataset(testparq(name))


#TODO: start setting up tests with ReTest

pd = pythontestload("mr_times.parq")

ds = testload("mr_times.parq")

