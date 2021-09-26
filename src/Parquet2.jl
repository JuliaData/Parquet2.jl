module Parquet2

using Transducers, Tables, Dates, UUIDs, Mmap, StaticArrays, AbstractTrees, DataAPI, FilePathsBase
using BitIntegers, Thrift, DiskArrays, FillArrays, LazyArrays, OrderedCollections, DecFP, JSON3, LightBSON
#compression codecs
using Snappy

using DataAPI: nrow, ncol


using Debugger, Infiltrator


const MAGIC = b"PAR1"
const FOOTER_LENGTH = 4


include("Metadata/Metadata.jl")
import .Metadata; const Meta = Metadata
include("fetcher.jl")
include("compression.jl")
include("table.jl")
include("schema.jl")
include("dataset.jl")
include("codec.jl")
include("read.jl")
include("utils.jl")
include("show.jl")

end
