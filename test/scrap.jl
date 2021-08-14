using Parquet2, Arrow

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page, PageLoader
using Parquet2: leb128encode, leb128decode
using Parquet2: load, loadnullable
using Parquet2: Fetcher, VectorFetcher, FetcherIO

includet("generate.jl")

savetest()

ds = Dataset("test1.parq")

col = ds.row_groups[1].columns[3]

function parquet_testload(fname="test1.parq")
    t = Parquet.read_parquet(fname)
    DataFrame(t)
end

Parquet2.pages!(col)

pl = PageLoader(ds.schema, col)

