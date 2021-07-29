module Parquet2

using Thrift, Tables, ShowCases, Dates, UUIDs, StaticArrays
using Mmap

# TODO: remove!
using Debugger, Infiltrator


const MAGIC = b"PAR1"
const FOOTER_LENGTH = 4


include("Metadata/Metadata.jl")
import .Metadata; const Meta = Metadata
include("meta.jl")
include("Dataset.jl")
include("utils.jl")

end
