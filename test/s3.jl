using Parquet2, Tables, Minio, AWSS3, FilePathsBase

include(joinpath(@__DIR__,"ParquetS3.jl"))

using .ParquetS3


s = Minio.Server(joinpath(@__DIR__,"data"))
run(s, wait=false)

cfg = MinioConfig("http://localhost:9000", username="minioadmin", password="minioadmin")
