using Parquet2, Tables, FilePathsBase, FastParquet
using TableOperations; const TO = TableOperations
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

using Parquet2: name, children, pages!, thriftget, CatVector

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

_sparkparq() = joinpath(_fastparquet_test_dir(), "spark-date-empty-rg.parq")

function wtf()
    v = CatVector(([1,2],[3,4]))
    halve(enumerate(v.ranges))
end


#TODO: want to be able to read schema from first file and row groups from all in directory as in
# spark-date-empty-rg example
# should work even when directories are nested!!!
