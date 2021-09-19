using Parquet2, Tables
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher, FetcherIO
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

includet("generate.jl")

testload(name::AbstractString) = Dataset(testparq(name))

function testload()
    fs = readdir(testparqsdir())
end

testloadboth(str) = (pythontestload(str), testload(str))


# comparing dictionaries... latter one works

fname = "repeated_no_annotation.parquet"

pd = pythontestload(fname)
ds = testload(fname)

fname1 = "test-null-dictionary.parquet"

pd1 = pythontestload(fname1)
ds1 = testload(fname1)
