
#FUCK: there's some shit in the pages before the values, even when plain,
# even though the spec doesn't really say that
# specified by page headers somehow
# I think the only way to deal with this is to carefully follow what was done in Parquet.jl
# because I don't know what the fuck happened here

#TODO: this is all ignoring compression for now


function load(p::Page{:plain}, ::Type{𝒯}) where {𝒯} 
    reinterpret(𝒯, bufferview(p))
end

load(col::ColumnChunk, p::Page{:plain}, t::ParquetBitsType=col.type) = load(p, juliatype(t))
