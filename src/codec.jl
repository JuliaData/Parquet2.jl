
#TODO: this is all ignoring compression for now

"""
    bitmask(𝒯, α, β)
    bitmask(𝒯, β)

Create a bit mask of type `𝒯 <: Integer` where bits `α` to `β` (inclusive) are `1` and the rest are `0`, where
bit `1` is the least significant bit.  If only one argument is given it is taken as the *end* position `β`.
"""
function bitmask(::Type{𝒯}, α::Integer, β::Integer) where {𝒯<:Integer}
    o = zero(𝒯)
    for k ∈ α:β
        o += 𝒯(2)^(k-1)
    end
    o
end
bitmask(::Type{𝒯}, β::Integer) where {𝒯} = bitmask(𝒯, 1, β)

"""
    bitwidth(n::Integer)

Compute the width in bits needed to encode integer `n`, truncating leading zeros.  For example, `1` has a width of `1`,
`3` has a width of `2`, `8` has a width of `4`, et cetera.
"""
bitwidth(n::Integer) = ceil(Int, log(2, n+1))

"""
    bytewidth(n::Integer)

Compute the width in bytes needed to encode integer `n` truncating leading zeros beyond the nearest byte boundary.
For example, anything expressible as a `UInt8` has a byte width of `1`, anything expressible as a `UInt16` has a
byte width of `2`, et cetera.
"""
bytewidth(n::Integer) = cld(bitwidth(n), 8)

"""
    BitUnpackVector{𝒯}

A vector type that unpacks underlying data into values of type `𝒯` when indexed.
"""
struct BitUnpackVector{𝒯,𝒱<:AbstractArray{UInt8}} <: AbstractVector{𝒯}
    data::𝒱
    width::Int
    length::Int
end

function BitUnpackVector{𝒯}(v::AbstractVector{UInt8}, width::Integer, ℓ::Integer=fld(8*length(v), width)) where {𝒯}
    BitUnpackVector{𝒯,typeof(v)}(v, width, ℓ)
end

Base.size(v::BitUnpackVector) = (v.length,)

Base.IndexStyle(::Type{<:BitUnpackVector}) = IndexLinear()

function Base.getindex(v::BitUnpackVector{𝒯}, i::Int) where {𝒯}
    a₀ = fld((i-1)*v.width, 8) + 1
    a₁ = fld1(i*v.width, 8)
    b₀ = mod((i-1)*v.width, 8) + 1
    b₁ = mod1(i*v.width, 8)
    x = zero(𝒯)
    if a₀ == a₁
        m = bitmask(UInt8, b₀, b₁)
        return x | ((m & v.data[a₀]) >> (b₀ - 1))
    end
    for (j, α) ∈ enumerate(a₀:a₁)
        m, δ = if α == a₀
            bitmask(UInt8, b₀, 8), b₀-1 
        elseif α == a₁
            bitmask(UInt8, 1, b₁), b₁
        else
            0xff, 0
        end
        x = x | (𝒯(m & v.data[α]) << ((j-1)*v.width - δ))
    end
    x
end

"""
    leb128encode(n::Unsigned)
    leb128encode(io::IO, n::Unsigned)

Encode the integer `n` as a byte array according to the
[LEB128](https://en.wikipedia.org/wiki/LEB128) encoding scheme.
"""
function leb128encode(n::Unsigned)
    ℓ = 8*sizeof(n)
    o = UInt8[]
    while !iszero(n)
        b = UInt8(0x7f & n)
        n = n >> 7
        iszero(n) || (b = b | 0x80)
        push!(o, b)
    end
    o
end
function leb128encode(io::IO, n::Unsigned)
    ℓ = 8*sizeof(n)
    o = 0
    while !iszero(n)
        b = UInt8(0x7f & n)
        n = n >> 7
        iszero(n) || (b = b | 0x80)
        o += write(io, b)
    end
    o
end

"""
    leb128decode(𝒯, v)
    leb128decode(𝒯, io)

Decode `v` to an integer of type `𝒯 <: Unsigned` according to the
[LEB128](https://en.wikipedia.org/wiki/LEB128) encoding scheme.
"""
function leb128decode(::Type{𝒯}, v::AbstractVector{UInt8}) where {𝒯<:Unsigned}
    o = zero(𝒯)
    δ = 0
    for b ∈ v
        o = o | ((𝒯(0x7f) & b) << δ)
        (0x80 & b) == 0 && break
        δ += 7
    end
    o
end
function leb128decode(::Type{𝒯}, io::IO) where {𝒯<:Unsigned}
    o = zero(𝒯)
    δ = 0
    while !eof(io)
        b = read(io, UInt8)
        o = o | ((𝒯(0x7f) & b) << δ)
        (0x80 & b) == 0 && break
        δ += 7
    end
    o
end

#TODO: I don't think this is general enough to read all RLE encoded stuff
"""
    readfixed(io, 𝒯, N, v=zero(𝒯))
    readfixed(w::AbstractVector{UInt8}, 𝒯, N, i=1, v=zero(𝒯))

Read a `𝒯 <: Integer` from the first `N` bytes of `io`.  This is for reading integers which have had
their leading zeros truncated.
"""
function readfixed(io::IO, ::Type{𝒯}, N::Integer, v::𝒯=zero(𝒯)) where {𝒯<:Integer}
    for n ∈ 0:(N-1)
        b = convert(𝒯, read(io, UInt8))
        v = v | (b << 8n)
    end
    v
end
function readfixed(w::AbstractArray{UInt8}, ::Type{𝒯}, N::Integer, i::Integer=1, v::𝒯=zero(𝒯)) where {𝒯<:Integer}
    for n ∈ 0:(N-1)
        b = convert(𝒯, w[i])
        i += 1
        v = v | (b << 8n)
    end
    v
end

decodebitpacked(io::IO, h::Integer, n::Integer, N::Integer) = BitUnpackVector{UInt32}(read(io, h), N, n)

#FIX: the below is basically working but gets wrong vector length and still need to figure out what
#to do about array return types

"""
    decodehybrid(𝒯, io::IO, N=1)

Decode an array of values of type `𝒯` from the `io` with fixed byte width `N` according to the Parquet
[hybrid encoding](https://github.com/apache/parquet-format/blob/master/Encodings.md#run-length-encoding--bit-packing-hybrid-rle--3)
scheme.  In particular, this is used for page "definition and repetition levels".
"""
function decodehybrid(::Type{𝒯}, io::IO, N::Integer=8) where {𝒯}
    n = Int(read(io, UInt32))
    p₀ = position(io)
    #vs = Fill{𝒯,1,Tuple{Base.OneTo{Int}}}[]
    vs = []
    while position(io) - p₀ < n
        h = Int(leb128decode(UInt32, io))
        if iseven(h)
            push!(vs, Fill(readfixed(io, 𝒯, cld(N,8)), h >> 1))
        else
            push!(vs, decodebitpacked(io, h >> 1, n, N))
        end
    end
    Vcat(vs...)
end

