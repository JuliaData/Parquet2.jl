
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
    a₀, b₀ = fldmod1((i-1)*v.width+1, 8)
    a₁, b₁ = fldmod1(i*v.width, 8)
    x = zero(𝒯)
    if a₀ == a₁
        m = bitmask(UInt8, b₀, b₁)
        return x | ((m & v.data[a₀]) >> (b₀ - 1))
    end
    ns = 0
    for α ∈ a₀:a₁
        δ = ns
        if α == a₀
            ns += 8 + 1 - b₀
            m = (v.data[α] & bitmask(UInt8, b₀, 8)) >> (b₀ - 1)
        elseif α == a₁
            ns += b₁
            m = v.data[α] & bitmask(UInt8, 1, b₁)
        else
            ns += 8
            m = v.data[α]
        end
        x = x | (𝒯(m) << δ)
    end
    x
end


"""
    PooledVector <: AbstractVector

A simple implementation of a "pooled" (or "dictionary encoded) rank-1 array, providing read-only access.

In the future this type should be replaced by that provided by PooledArrays.jl, see the issue
[here](https://github.com/JuliaData/PooledArrays.jl/issues/72).
"""
struct PooledVector{𝒯,ℛ<:AbstractVector{<:Union{Integer,Missing}},𝒱} <: AbstractVector{𝒯}
    pool::𝒱
    refs::ℛ
end

PooledVector{𝒯}(vs, rs) where {𝒯} = PooledVector{𝒯,typeof(rs),typeof(vs)}(vs, rs)
function PooledVector(vs, rs)
    𝒯 = eltype(rs) >: Missing ? Union{eltype(vs),Missing} : eltype(vs)
    PooledVector{𝒯}(vs, rs)
end

Base.size(v::PooledVector) = size(v.refs)

Base.IndexStyle(::Type{<:PooledVector}) = IndexLinear()

DataAPI.refarray(v::PooledVector) = v.refs
DataAPI.refpool(v::PooledVector) = v.pool
DataAPI.levels(v::PooledVector) = v.pool

Base.@propagate_inbounds function Base.getindex(v::PooledVector, i::Int)
    @boundscheck checkbounds(v, i)
    @inbounds v.pool[v.refs[i]+1]
end

Base.@propagate_inbounds function Base.getindex(v::PooledVector{Union{𝒯,Missing}}, i::Int) where {𝒯}
    @boundscheck checkbounds(v, i)
    @inbounds ismissing(v.refs[i]) ? missing : v.pool[v.refs[i]+1]
end

#FIX: dump this in favor of SentinelArrays.ChainVector!!

"""
    CatVector{𝒯} <: AbstractVector{𝒯}

A vector consisting of some number of "sub-vectors" which are lazily concatenated.  Similar to `LazyArrays.Vcat`
but is intended to be a lighter load on the compiler.

For performance reasons, the element type of `CatVector`, if not given explicitly, will be inferred from the
element type of the *first* element of the provided iterable.

## Constructors
```
CatVector(vs)
```

## Arguments
- `vs`: An iterable of `AbstractVector` objects to be concatenated.
"""
struct CatVector{𝒯,𝒱<:AbstractVector} <: AbstractVector{𝒯}
    subvectors::Vector{𝒱}  # 𝒱 is not constrained, so we can e.g. use Vector{Int} with Union{Int,Missing}
    ranges::Vector{UnitRange{Int}}
    ℓ::Int  # keep total length so it doesn't have to be computed
end

Base.size(v::CatVector) = (v.ℓ,)

Base.IndexStyle(::Type{<:CatVector}) = IndexLinear()

#TODO: this has suspicious allocations
function _findindex(l, r, i::Integer)
    l′, r′ = if i < first(r)[2][1]  # first element of first range on right
        halve(l)
    else
        if i ∈ first(r)[2]
            a = first(r)[1]
            b = i - first(r)[2][1] + 1
            return a, b
        end
        halve(r)
    end
    _findindex(l′, r′, i)
end

Base.@propagate_inbounds function Base.getindex(v::CatVector{𝒯}, i::Int)::𝒯 where 𝒯
    @boundscheck checkbounds(v, i)
    l, r = halve(enumerate(v.ranges))
    a, b = _findindex(l, r, i)
    @inbounds v.subvectors[a][b]
end

function _build_ranges(vs)
    rs = Vector{UnitRange{Int}}(undef, length(vs))
    n = 1
    for (j, v) ∈ enumerate(vs)
        rs[j] = n:(n + length(v) - 1)
        n += length(v)
    end
    rs, n-1
end

function CatVector{𝒯}(vs) where {𝒯}
    rs, ℓ = _build_ranges(vs)
    CatVector{𝒯,typeof(first(vs))}(collect(vs), rs, ℓ)
end

CatVector(vs) = CatVector{eltype(first(vs))}(vs)

Base.vcat(v::CatVector, w::CatVector) = CatVector([v.subvectors; w.subvectors])

function Base.vcat(v::CatVector, w::AbstractVector) 
    sv = copy(v.subvectors)
    push!(sv, w)
    CatVector(sv)
end

function Base.vcat(w::AbstractVector, v::CatVector)
    sv = copy(v.subvectors)
    pushfirst!(sv, w)
    CatVector(sv)
end

function Base.Vector{𝒯}(v::CatVector{𝒯}) where {𝒯}
    o = Vector{𝒯}(undef, length(v))
    n = 1
    for w ∈ v.subvectors
        copyto!(o, n, w, 1, length(w))
        n += length(w)
    end
    o
end

Base.copy(v::CatVector) = Vector(v)

Base.getindex(v::CatVector, ::Colon) = copy(v)
