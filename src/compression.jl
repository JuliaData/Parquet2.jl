
"""
    getcompressor(n::Union{Integer,Meta.CompressionCodec})

Get the function `𝒻(::AbstractVector{UInt8})::AbstractVector{UInt8}` for compressing data to codec `n`.
"""
function getcompressor(c::Meta.CompressionCodec)
    if c == Meta.UNCOMPRESSED
        identity
    elseif c == Meta.SNAPPY
        Snappy.compress ∘ Vector
    elseif c == Meta.GZIP
        v -> transcode(GzipCompressor, Vector(v))
    elseif c == Meta.ZSTD
        v -> transcode(ZstdCompressor, Vector(v))
    else
        throw(ArgumentError("compression codec $c is unsupported"))
    end
end
getcompressor(c::Integer) = getcompressor(Meta.CompressionCodec(c))

"""
    getdecompressor(n::Union{Integer,Meta.CompressionCodec})

Get the function `𝒻(::AbstractVector{UInt8})::AbstractVector{UInt8}` for decompressing data from codec `n`.
"""
function getdecompressor(c::Meta.CompressionCodec)
    if c == Meta.UNCOMPRESSED
        identity
    elseif c == Meta.SNAPPY
        Snappy.uncompress ∘ Vector
    elseif c == Meta.GZIP
        v -> transcode(GzipDecompressor, Vector(v))
    elseif c == Meta.ZSTD
        v -> transcode(ZstdDecompressor, Vector(v))
    else
        throw(ArgumentError("compression codec $c is unsupported"))
    end
end

# need this to support symbol options
function _compression_codec(s::Symbol)
    if s == :uncompressed
        Meta.UNCOMPRESSED
    elseif s == :snappy
        Meta.SNAPPY
    elseif s == :gzip
        Meta.GZIP
    elseif s == :zstd
        Meta.ZSTD
    else
        throw(ArgumentError("invalid or unsupported compression codec $s"))
    end
end
_compression_codec(c::Meta.CompressionCodec) = c
