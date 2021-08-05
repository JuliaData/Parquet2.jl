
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

#TODO finish!
function _decode_bitpacked(io::IO, n::Integer)

end

function decode_hybrid(::Type{𝒯}, io::IO, N::Integer=-1) where {𝒯}
    p₀ = position(io)
    n = read(io, Int32)
    vs = Fill{𝒯,1,Tuple{Base.OneTo{Int}}}[]
    while position(io) - p₀ ≤ n
        h = Int(leb128decode(UInt32, io))
        if iseven(h)
            push!(vs, Fill(read(io, 𝒯), h >> 1))
        else
            push!(vs, _decode_bitpacked(io, h >> 1))
        end
    end
    Vcat(vs...)
end
