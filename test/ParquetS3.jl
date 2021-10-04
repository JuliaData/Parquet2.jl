module ParquetS3

using Parquet2, AWSS3
using AWSS3.FilePathsBase

using Parquet2: Fetcher


struct S3Fetcher <: Fetcher
    path::S3Path
    nbytes::Int
end

function S3Fetcher(path::S3Path)
    S3Fetcher(path, diskusage(path))
end
S3Fetcher(str::AbstractString) = S3Fetcher(S3Path(str))

Base.length(f::S3Fetcher) = f.nbytes



end
