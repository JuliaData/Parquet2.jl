using Parquet2

using Parquet2: Dataset, SchemaNode, PageIterator, ColumnChunk, Page

includet("generate.jl")

savetest()

ds = Dataset("test1.parq")

col = ds.row_groups[1].columns[2]

Parquet2.pages!(col)
