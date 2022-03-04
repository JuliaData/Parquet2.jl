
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

BitUnpackVector{𝒯}() where {𝒯} = BitUnpackVector{𝒯}(UInt8[], 0, 0)

Base.size(v::BitUnpackVector) = (v.length,)

Base.IndexStyle(::Type{<:BitUnpackVector}) = IndexLinear()

function Base.getindex(v::BitUnpackVector{𝒯}, i::Int) where {𝒯}
    a₀, b₀ = fldmod1((i-1)*v.width+1, 8)
    a₁, b₁ = fldmod1(i*v.width, 8)
    x = zero(𝒯)
    if a₀ == a₁
        return x | bitjustify(@inbounds(v.data[a₀]), b₀, b₁)
    end
    ns = 0
    for α ∈ a₀:a₁
        δ = ns
        if α == a₀
            ns += 8 + 1 - b₀
            @inbounds m = bitjustify(v.data[α], b₀, 8)
        elseif α == a₁
            ns += b₁
            @inbounds m = bitjustify(v.data[α], 1, b₁)
        else
            ns += 8
            @inbounds m = v.data[α]
        end
        x = x | (𝒯(m) << δ)
    end
    x
end


"""
    StringViewVector <: AbstractVector

A 1-dimensional array of byte views (`AbstractVector{UInt8}`) which, when indexed, will return strings.

Note that it is expected that the underlying data elements are some sort of view, since `String` will be called
on them directly, meaning that the data will be "stolen" if it happens to be a `Vector{UInt8}`.  In other words,
don't use this on `Vector{UInt8}`.
"""
struct StringViewVector{𝒯,𝒱,ℛ} <: AbstractVector{𝒯}
    ref::RefValue{ℛ}
    parent::Vector{𝒱}
end

function StringViewVector(v::AbstractVector{𝒱}, ref::Ref{ℛ}=Ref(nothing)) where {𝒱,ℛ}
    𝒯 = eltype(v) >: Missing ? Union{Missing,String} : String
    StringViewVector{𝒯,𝒱,ℛ}(ref, v)
end

Base.parent(v::StringViewVector) = v.parent

Base.size(v::StringViewVector) = size(parent(v))

Base.IndexStyle(::Type{<:StringViewVector}) = IndexLinear()

Base.@propagate_inbounds function Base.getindex(v::StringViewVector, i::Int)
    @boundscheck checkbounds(v, i)
    @inbounds String(v.parent[i])
end

Base.@propagate_inbounds function Base.getindex(v::StringViewVector{Union{Missing,𝒯}}, i::Int) where {𝒯}
    @boundscheck checkbounds(v, i)
    @inbounds o = v.parent[i]
    ismissing(o) ? missing : String(o)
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

