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
    ds = testload(:std_pyarrow, subset_length=16*1024, fetch_by_column=true)
    ds, get(ds), ds[1][1]
end


#TODO: want to be able to read schema from first file and row groups from all in directory as in
# spark-date-empty-rg example
# should work even when directories are nested!!!
