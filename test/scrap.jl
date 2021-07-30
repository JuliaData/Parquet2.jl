using Parquet2

using Parquet2: Dataset, SchemaNode

includet("generate.jl")

savetest()

ds = Dataset("test1.parq")
