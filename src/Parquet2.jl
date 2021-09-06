module Parquet2

#TODO: will have to go through and remove all unnecessary dependencies
using Thrift, Tables, ShowCases, Dates, UUIDs, StaticArrays, AbstractTrees, DataAPI, BitIntegers, Snappy
using DiskArrays, FillArrays, LazyArrays, OrderedCollections
#compression codecs
using Snappy
using Mmap

using Debugger, Infiltrator


const MAGIC = b"PAR1"
const FOOTER_LENGTH = 4


include("Metadata/Metadata.jl")
import .Metadata; const Meta = Metadata
include("fetcher.jl")
include("compression.jl")
include("schema.jl")
include("dataset.jl")
include("codec.jl")
include("read.jl")
include("utils.jl")

end
