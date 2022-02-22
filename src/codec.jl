
function _bitpack_select_bits(x, w::Integer, ω::Integer, b::Integer)
    r = min(w - ω + 1, 8 - b + 1)
    x = x >> (ω - 1)
    u = UInt8(x & bitmask(UInt8, 1, r)) << (b - 1)
    u, ω + r, b + r
end

"""
    bitpack!(o::AbstractVector{UInt8}, a, v::AbstractVector, w::Integer)
    bitpack!(io::IO, v::AbstractVector, w::Integer)

Pack the first `w` bits of each value of `v` into bytes in the vector `o` starting from index `a`.  If the values
of `v` have any non-zero bits beyond the first `w` they will be truncated.

**WARNING** the bytes of `o` to be written to *must* be initialized to zero or the result may be corrupt.
"""
function bitpack!(o::AbstractVector{UInt8}, a::Integer, v::AbstractVector, w::Integer)
    b = 1  # a is current index in o, b is bit in index
    for (i, x) ∈ enumerate(v)
        ω = 1  # current bit of value
        while ω ≤ w
            u, ω, b = _bitpack_select_bits(x, w, ω, b)
            # for now I'm going to be paranoid and bounds check here, that way if somebody lies
            # about the bit width it doesn't destroy the entire universe
            o[a] |= u
            b > 8 && (a +=1; b = 1)
        end
    end
    o
end

# this is the same as the above but for io instead of vector
function bitpack!(io::IO, v::AbstractVector, w::Integer)
    b = 1
    n = 0
    c = 0x00
    for (i, x) ∈ enumerate(v)
        ω = 1
        while ω ≤ w
            u, ω, b = _bitpack_select_bits(x, w, ω, b)
            c |= u
            b > 8 && (n += write(io, c); b = 1; c = 0x00)
        end
        b ≠ 1 && i == lastindex(v) && (n += write(io, c))
    end
    n
end

"""
    bitpack(v::AbstractVector, w)
    bitpack(io::IO, w)

Pack the first `w` bits of each value of `v` into the bytes of a new `Vector{UInt8}` buffer.
"""
bitpack(v::AbstractVector, w::Integer) = bitpack!(zeros(UInt8, cld(w*length(v), 8)), 1, v, w)
bitpack(io::IO, v::AbstractVector, w::Integer) = bitpack!(io, v, w)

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

"""
    readfixed(io, 𝒯, N, v=zero(𝒯))
    readfixed(w::AbstractVector{UInt8}, 𝒯, N, i=1, v=zero(𝒯))

Read a `𝒯 <: Integer` from the first `N` bytes of `io`.  This is for reading integers which have had
their leading zeros truncated.
"""
function readfixed(io::IO, ::Type{𝒯}, N::Integer, v::𝒯=zero(𝒯)) where {𝒯<:Integer}
    for n ∈ 0:(N-1)
        b = 𝒯(read(io, UInt8))
        v = v | (b << 8n)
    end
    v
end
function readfixed(w::AbstractArray{UInt8}, ::Type{𝒯}, N::Integer, i::Integer=1, v::𝒯=zero(𝒯)) where {𝒯<:Integer}
    for n ∈ 0:(N-1)
        b = 𝒯(w[i])
        i += 1
        v = v | (b << 8n)
    end
    v
end

"""
    writefixed(io::IO, x::Integer)

Write the integer `x` using the minimal number of bytes needed to accurately represent `x`, i.e. by writing
`bytewidth(x)` bytes.
"""
function writefixed(io::IO, x::Integer)
    nb = bytewidth(x)
    v = reinterpret(UInt8, [x])
    foreach(j -> write(io, v[j]), 1:nb)
    nb
end

"""
    decodebitpacked(io, 𝒯, η, w, ℓ=fld(8*cld(η, 8), w))

Read `η` bits from `io` and decode bit-packed data of type `𝒯` with bit-width `w` and `ℓ` values.
"""
function decodebitpacked(io::IO, ::Type{𝒯}, η::Integer, w::Integer, ℓ::Integer=fld(8*cld(η, 8), w)) where {𝒯}
    BitUnpackVector{𝒯}(read(io, cld(η, 8)), w, ℓ)
end

"""
    decoderle1(io::IO, 𝒯, w, η)

Decode a single run of `η` run-length-encoded values from `io` with bit width `w`.
`𝒯` is the type of the decoded values.
"""
decoderle1(io::IO, ::Type{𝒯}, w::Integer, η::Integer) where {𝒯} = Fill(readfixed(io, 𝒯, cld(w, 8)), η)

encoderle1(io::IO, x::Integer) = writefixed(io, x)

"""
    decoderle1!(v, io, w, η)

Decode a single run of `η` run-length-encoded values from `io` with bit width `w` and store them in `v`.
Note this fills *all* elemsnts of `v` so it should be appropriately sized.
"""
function decoderle1!(v::AbstractVector{𝒯}, io::IO, w::Integer, η::Integer) where {𝒯}
    v .= readfixed(io, 𝒯, cld(w, 8))
end

"""
    decoderle1_missings!(v, io, w, η)

Decode a single run of `η` run-lengt-encoded values from `io` with bit width `w`.  If the result is 0,
store `missing` in the output array `v`.
"""
function decoderle1_missings!(v::AbstractVector, io::IO, w::Integer, η::Integer)
    if iszero(readfixed(io, UInt32, cld(w, 8)))
        v .= missing
        length(v)
    else
        0
    end
end

function decoderle1!(𝒻, ::Type{𝒯}, v::AbstractVector, io::IO, w::Integer, η::Integer) where {𝒯}
    x = readfixed(io, 𝒯, cld(w, 8))
    ξ = 𝒻(x)
    isnothing(ξ) && return
    v .= ξ
end

#====================================================================================================
       NOTE:

`decodehybrid` is pretty tricky because it is very difficult to determine how many bytes to read
for each run.  In principle the spec allows for arbitrarily many separate bit-packed runs but
it seems unlikely that these will ever occur.  In the bit-packed case, the number of values
is stored in multiples of 8.

There are several tricks here to make this (hopefully) reliable.  They may not all be necessary
but it seems worth the tiny cost in performance
- Check if hit eof
- Check if the number of values read excedes the number of values indicated by metadata
- Check if we have surpassed the number of bytes read by metadata
- Make sure `h` (which gives number of values to read in a run) gives `0`.  If it does,
    it's likely an indiation that we hit padding. This shouldn't happen.
====================================================================================================#

"""
    decodehybrid(v::AbstractVector{𝒯}, io::IO, w, ℓ; nbytes=Int(read(io, UInt32)))

Decode an array of element type `𝒯` from `io` according to parquet's run-length-encoded/bit-packed
hybrid encoding scheme as described
[here](https://github.com/apache/parquet-format/blob/master/Encodings.md#run-length-encoding--bit-packing-hybrid-rle--3).

## Arguments
- `v`: the output vector to write to
- `𝒯`: the element type of the decoded array.
- `io`: the IO stream to read from.
- `w`: the width (in bits) of elements read from either the run-length or bit-pack encoding.
- `ℓ`: the number of values in the resulting array.
- `nbytes`: the total number of bytes of the hybrid encoded data, excluding this number.  By default,
    this contained in the first 4 bytes of the encoding.
"""
function decodehybrid!(v::AbstractVector{𝒯}, io::IO, w::Integer, ℓ::Integer, idx::Integer=1;
                       nbytes::Integer=Int(read(io, UInt32)),
                      ) where {𝒯}
    p₀ = position(io)
    λ = 0  # number of values read so far
    while !eof(io) && λ < ℓ && position(io) - p₀ < nbytes
        h = Int(leb128decode(UInt32, io))
        h == 0 && break
        if iseven(h)
            η = min(h >> 1, ℓ - λ)
            decoderle1!(view(v, (λ+idx):(λ+η+idx-1)), io, w, η)
            λ += η
        else
            h = h >> 1
            η = 8h*w
            # this looks like an extra allocation but actually `w` is lazy so it shouldn't be too bad
            u = decodebitpacked(io, 𝒯, η, w, min(ℓ - λ, 8h))
            view(v, (λ+idx):(λ+length(u)+idx-1)) .= u
            λ += length(u)
        end
    end
    v
end

function decodehybrid_missings!(v::AbstractVector, io::IO, w::Integer, ℓ::Integer, idx::Integer=1;
                                nbytes::Integer=Int(read(io, UInt32)),
                               )
    p₀ = position(io)
    λ = 0  # number of values read so far
    n_null = 0
    while !eof(io) && λ < ℓ && position(io) - p₀ < nbytes
        h = Int(leb128decode(UInt32, io))
        h == 0 && break
        if iseven(h)
            η = min(h >> 1, ℓ - λ)
            n_null += decoderle1_missings!(view(v, (λ+idx):(λ+η+idx-1)), io, w, η)
            λ += η
        else
            h = h >> 1
            η = 8h*w
            # this looks like an extra allocation but actually `w` is lazy so it shouldn't be too bad
            u = decodebitpacked(io, UInt32, η, w, min(ℓ - λ, 8h))
            for (k, j) ∈ enumerate((λ+idx):(λ+length(u)+idx-1))
                if u[k] == 0
                    n_null += 1
                    v[j] = missing
                end
            end
            λ += length(u)
        end
    end
    n_null
end

#FIX: this still doesn't work because it needs to see the elements of the output vector

function decodehybrid!(𝒻, ::Type{𝒯}, v::AbstractVector, io::IO, w::Integer, ℓ::Integer, idx::Integer=1;
                       nbytes::Integer=Int(read(io, UInt32)),
                      ) where {𝒯}
    p₀ = position(io)
    λ = 0  # number of values read so far
    while !eof(io) && λ < ℓ && position(io) - p₀ < nbytes
        h = Int(leb128decode(UInt32, io))
        h == 0 && break
        if iseven(h)
            η = min(h >> 1, ℓ - λ)
            decoderle1!(𝒻, 𝒯, view(v, (λ+idx):(λ+η+idx-1)), io, w, η)
            λ += η
        else
            h = h >> 1
            η = 8h*w
            # this looks like an extra allocation but actually `w` is lazy so it shouldn't be too bad
            u = decodebitpacked(io, 𝒯, η, w, min(ℓ - λ, 8h))
            for (k, j) ∈ enumerate((λ+idx):(λ+length(u)+idx-1))
                @inbounds ξ = 𝒻(u[k])
                isnothing(ξ) || (v[j] = ξ)
            end
            λ += length(u)
        end
    end
    v
end

function decodehybrid(::Type{Vector{𝒯}}, io::IO, w::Integer, ℓ::Integer;
                      nbytes::Integer=Int(read(io, UInt32))) where {𝒯}
    v = Vector{𝒯}(undef, ℓ)
    decodehybrid!(v, io, w, ℓ; nbytes)
end


#FIX: why the fuck is this slow for rle??? allocations??? wtf???
# only real alternative right now looks like closures for everything

struct HybridDecoder{𝒯,ℐ<:IO}
    io::ℐ
    width::Int
    ℓ::Int
    nbytes::Int
    p₀::Int

    # you can think of this being in the state, but it's expensive to store there
    bitpacked::Ref{BitUnpackVector{𝒯,Vector{UInt8}}}
end

function HybridDecoder{𝒯}(io::IO, width::Integer, ℓ::Integer; nbytes::Integer=Int(read(io, UInt32))) where {𝒯}
    HybridDecoder{𝒯,typeof(io)}(io, width, ℓ, nbytes, position(io),
                                Ref{BitUnpackVector{𝒯,Vector{UInt8}}}(),
                               )
end

struct HybridDecoderState{𝒯}
    λ::Int
    rle_val::𝒯
    rle_remaining::Int
    bp_idx::Int

    function HybridDecoderState{𝒯}(λ::Integer, rle_val, rle_remaining::Integer=0, bp_idx::Integer=0) where {𝒯}
        new{𝒯}(λ, rle_val, rle_remaining, bp_idx)
    end
end

HybridDecoderState(hd::HybridDecoder{𝒯}) where {𝒯} = HybridDecoderState{𝒯}(0, 0, 0)

function Base.iterate(hd::HybridDecoder{𝒯}, s::HybridDecoderState{𝒯}=HybridDecoderState(hd)) where {𝒯}
    # read all values, hit end
    s.λ ≥ hd.ℓ && return nothing

    # we are in middle of a bitpack vector
    if s.bp_idx > 0
        idx = s.bp_idx + 1
        if idx > length(hd.bitpacked[])
            return (hd.bitpacked[][s.bp_idx], HybridDecoderState{𝒯}(s.λ+1, s.rle_val, s.rle_remaining))
        else
            return (hd.bitpacked[][s.bp_idx], HybridDecoderState{𝒯}(s.λ+1, s.rle_val, s.rle_remaining, idx))
        end
    end

    # we are in middle of run
    if s.rle_remaining > 0
        return (s.rle_val, HybridDecoderState{𝒯}(s.λ+1, s.rle_val, s.rle_remaining-1))
    end

    # hit end buffer end condition
    if eof(hd.io) || (position(hd.io) - hd.p₀ ≥ hd.nbytes)
        return nothing
    end

    h = Int(leb128decode(UInt32, hd.io))
    h == 0 && return nothing
    if iseven(h)
        η = min(h >> 1, hd.ℓ - s.λ)
        x = readfixed(hd.io, 𝒯, cld(hd.width, 8))
        # what's returning now is first value so we have η-1 left
        (x, HybridDecoderState{𝒯}(s.λ+1, x, η-1))
    else
        h = h >> 1
        η = 8h*hd.width
        hd.bitpacked[] = decodebitpacked(hd.io, UInt32, η, hd.width, min(hd.ℓ - s.λ, 8h))
        (hd.bitpacked[][1], HybridDecoderState{𝒯}(s.λ+1, s.rle_val, 0, 2))
    end
end

"""
    encodehybrid_bitpacked(io::IO, v::AbstractVector, w=bitwidth(maximum(v)); write_preface=true, additional_bytes=0)

Bit-pack `v` and encode it to `io` such that it can be read with `decodehybrid`.  This encodes all data in
`v` as a single bitpacked run.

If `write_preface` the `Int32` indicating the number of payload bytes will be written, with `additional_bytes`
additional payload bytes.

**WARNING** Parquet's horribly confusing encoding format does not appear to support arbitrary combinations
of bitpacked encoding with run-length encoding, because the number of bitpacked-values cannot in general
be uniquely determined... yeah...
"""
function encodehybrid_bitpacked(io::IO, v::AbstractVector, w::Integer=bitwidth(maximum(v));
                                write_preface::Bool=true, additional_bytes::Integer=0)
    # first write total number of bytes
    nbytes = cld(w*length(v), 8)
    h = leb128encode(UInt(cld(length(v), 8) << 1) | 1)
    nbytes += additional_bytes
    k = 0
    write_preface && (k = write(io, UInt32(nbytes + length(h))))
    k′ = write(io, h)
    k′ += bitpack(io, v, w)
    k + k′
end

"""
    encodehybrid_rle(io::IO, x::Integer, n::Integer; write_preface=false, additional_bytes=0)

Run-length encode a sequence of `n` copies of `x` to `io`.

If `write_preface` the `Int32` indicating the number of payload bytes will  be written, with `additional_bytes`
additional payload bytes.

**WARNING** This cannot be combined arbitrarily with `encodehybrid_bitpacked`, see that function's documentation.
"""
function encodehybrid_rle(io::IO, x::Integer, n::Integer; write_preface::Bool=true, additional_bytes::Integer=0)
    nbytes = bytewidth(x) + additional_bytes
    h = leb128encode(UInt(n) << 1)
    k = 0
    write_preface && (k += write(io, UInt32(nbytes + length(h))))
    k += write(io, h)
    k += encoderle1(io, x)
end

"""
    encodehybrid_rle(io::IO, v::AbstractVector{<:Integer})

Write the vector `v` to `io` using the parquet run-length encoding.
"""
function encodehybrid_rle(io::IO, v::AbstractVector{<:Integer})
    isempty(v) && return 0
    buf = IOBuffer()
    for w ∈ RunsIterator(v)
        encodehybrid_rle(buf, first(w), length(w); write_preface=false)
    end
    nbytes = position(buf)
    nw = write(io, UInt32(nbytes))
    nw += write(io, take!(buf))
end
