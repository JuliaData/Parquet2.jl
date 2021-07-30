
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
