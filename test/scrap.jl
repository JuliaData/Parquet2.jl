using Parquet2, Tables, FilePathsBase, FastParquet
using TableOperations; const TO = TableOperations
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

includet("genparquet.jl")

function wtf()
    ds = Dataset("data/std_fastparquet.parq", subset_length=4096, fetch_by_column=true)
end
