using Parquet2

using Parquet2: File, SchemaElement

includet("generate.jl")

savetest()

f = File("test1.parq")
