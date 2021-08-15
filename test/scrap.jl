using Parquet2, Arrow

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page, PageLoader
using Parquet2: leb128encode, leb128decode
using Parquet2: load, loadnullable
using Parquet2: Fetcher, VectorFetcher, FetcherIO
using Parquet2: BitUnpackVector

includet("generate.jl")

savetest()

ds = Dataset("test1.parq")

function parquet_testload(fname="test1.parq")
    t = Parquet.read_parquet(fname)
    DataFrame(t)
end

function getcol(ds, n) 
    c = ds.row_groups[1].columns[n]
    Parquet2.pages!(c)
    c
end

getloader(ds, n) = PageLoader(ds.schema, getcol(ds, n))

function testpackvec()
    v = [0b10001000, 0b11000110, 0b11111010]
    BitUnpackVector{Int}(v, 3)
end
