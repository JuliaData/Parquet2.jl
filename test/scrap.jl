using Parquet2, Tables, FilePathsBase, FastParquet
using TableOperations; const TO = TableOperations
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups

using Parquet2: bitpack, BitUnpackVector

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

_sparkparq() = joinpath(_fastparquet_test_dir(), "spark-date-empty-rg.parq")

function wtf()
    io = IOBuffer()
    Parquet2.encodehybrid_rle(io, [1,1,1,2,2,2,2,3,3])
    seekstart(io)
    Parquet2.decodehybrid(Vector{Int}, io, 3, 9)
end
