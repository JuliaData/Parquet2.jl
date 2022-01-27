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
    tbl = (A=1.0:5.0, B=1:5, C=[1,missing,3,4,5])
    #io = IOBuffer()
    #fmd = Parquet2.writefile(io, tbl)
    #fmd, take!(io)
end
