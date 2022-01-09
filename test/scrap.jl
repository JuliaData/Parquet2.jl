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
    Parquet2.bitpack(io, 1:5, 4)
    o = take!(io)
    println.(bitstring.(o))
    Parquet2.BitUnpackVector{Int}(o, 4, 5)
end


#TODO: want to be able to read schema from first file and row groups from all in directory as in
# spark-date-empty-rg example
# should work even when directories are nested!!!
