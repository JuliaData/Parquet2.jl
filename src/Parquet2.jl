module Parquet2

using Thrift, Tables, ShowCases, Dates, UUIDs, StaticArrays, AbstractTrees, Arrow, BitIntegers
using DiskArrays, FillArrays, LazyArrays, OrderedCollections
using Mmap

# TODO: remove!
using Debugger, Infiltrator


const MAGIC = b"PAR1"
const FOOTER_LENGTH = 4


include("Metadata/Metadata.jl")
import .Metadata; const Meta = Metadata
include("fetcher.jl")
include("schema.jl")
include("dataset.jl")
include("codec.jl")
include("read.jl")
include("utils.jl")

end
