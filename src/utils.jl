
"""
    fixedpos(𝒻, io)

Call `𝒻(io)` and reset to the original position.  Requires `mark` and `reset`.
"""
function fixedpos(𝒻, io::IO)
    mark(io)
    o = 𝒻(io)
    reset(io)
    o
end

"""
    thriftget(x, s, d)

Unbelievably, this is not already a function made available by Thrift.jl.
"""
thriftget(x, s::Symbol, d) = hasproperty(x, s) ? getproperty(x, s) : d

"""
    thriftenum(t, v)

Gets the thrift enum type `t` for value `v` as an all lowercase `Symbol`.
"""
thriftenum(t, v) = Symbol(lowercase(enumstr(t, v)))

"""
    thriftgetenum(t, x, s, d)

Get the thrift enum field `s` of type `t` from `x` with `d` as the default.

`d` can be either an integer, in which case it will be used as the enum numerical value,
or a `Symbol`, in which case it will be used as the returned `Symbol` value.
"""
thriftgetenum(t, x, s, d::Integer) = thriftenum(t, thriftget(x, s, Int32(d)))
function thriftgetenum(t, x, s, d::Symbol)
    hasproperty(x, s) || return d
    thriftenum(t, getproperty(x, s))
end

readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TMemoryTransport(v)), 𝒯)
readthrift(io::IO, ::Type{𝒯}) where {𝒯} = read(TCompactProtocol(TFileTransport(io)), 𝒯)

function readthrift(io::IO, ::Type{𝒯}, i::Integer) where {𝒯}
    fixedpos(io) do o
        seek(o, i-1)
        readthrift(o, 𝒯)
    end
end
readthrift(v::AbstractVector{UInt8}, ::Type{𝒯}, i::Integer) where {𝒯} = readthrift(IOBuffer(v), 𝒯, i-1)

"""
    readthriftδ(io, 𝒯)

Read the thrift typte `𝒯` returning `o, δ` where `o` is the object read and `δ` is the number of bytes read.
"""
function readthriftδ(io::IO, ::Type{𝒯}) where {𝒯}
    n = position(io)
    o = read(TCompactProtocol(TFileTransport(io)), 𝒯)
    δ = position(io) - n
    o, δ
end
readthriftδ(v::AbstractVector{UInt8}, ::Type{𝒯}) where {𝒯} = readthriftδ(IOBuffer(v), 𝒯)


