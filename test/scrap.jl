using Parquet2, Tables, FilePathsBase
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher, FetcherIO
using Parquet2: BitUnpackVector
using Parquet2: nrowgroups

includet("genparquet.jl")

#ds = Dataset(joinpath(@__DIR__,"data","std_fastparquet.parq"))
#ds = Dataset(joinpath(@__DIR__,"data","hive_fastparquet.parq","_metadata"))

#TODO: add hive partition cols to table schema
