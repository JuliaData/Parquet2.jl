using Parquet2, Tables, FilePathsBase, FastParquet
using TableOperations; const TO = TableOperations
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

using Parquet2: name, children, pages!, thriftget

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

wtf() = Dataset(joinpath(_fastparquet_test_dir(), "nested.parq"))

pywtf() = FastParquet.read(joinpath(_fastparquet_test_dir(), "nested.parq"))

function findlist(ds)
    sch = ds.meta_orig.schema
    [thriftget(n, :name, nothing)=>thriftget(n, :converted_type, nothing) for n ∈ sch]
end
