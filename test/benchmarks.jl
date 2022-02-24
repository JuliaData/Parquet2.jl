using BenchmarkTools
using Parquet2

using Parquet2: HybridDecoder, BitUnpackVector

cyclic_test_vector(N::Integer=10^5, m::Integer=5) = repeat(1:m, cld(N, m))[1:N]

function bitpacked_test_buffer_long(N::Integer=10^5, m::Integer=5)
    Parquet2.bitpack(cyclic_test_vector(N, m), 16)
end

function bitpacked_test_buffer(N::Integer=10^5, m::Integer=5)
    Parquet2.bitpack(cyclic_test_vector(N, m), Parquet2.bitwidth(m))
end

# this includes the preface
function hybrid_bitpacked_test_buffer(N::Integer=10^5, m::Integer=5)
    io = IOBuffer()
    Parquet2.encodehybrid_bitpacked(io, cyclic_test_vector(N, m))
    take!(io)
end

function benchtest(::Type{HybridDecoder}, v::AbstractVector, w::Integer, ℓ::Integer)
    @benchmark begin
        for (i, x) ∈ enumerate(hd)
            @inbounds o[i] = x
        end
    end setup=begin
        io = IOBuffer($v)
        hd = HybridDecoder{Int32}(io, $w, $ℓ)
        o = Vector{eltype(hd)}(undef, length(hd))
    end evals=1
end
function benchtest(::Type{HybridDecoder}, N::Integer=10^5, m::Integer=5)
    v = hybrid_bitpacked_test_buffer(N, m)
    benchtest(HybridDecoder, v, Parquet2.bitwidth(m), N)
end
