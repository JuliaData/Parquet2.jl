
# TODO: obviously these are not nearly done

abstract type ParquetType end

# for non-leaf nodes
struct ParqNoType <: ParquetType end
juliatype(::ParqNoType)::Type{Nothing} = Nothing

abstract type ParquetBitsType <: ParquetType end

struct ParqBool <: ParquetBitsType end
juliatype(::ParqBool)::Type{Bool} = Bool

struct ParqInt32 <: ParquetBitsType end
juliatype(::ParqInt32)::Type{Int32} = Int32

struct ParqInt64 <: ParquetBitsType end
juliatype(::ParqInt64)::Type{Int64} = Int64

struct ParqInt96 <: ParquetBitsType end
juliatype(::ParqInt96) = error("some dumbass probably didn't implement this yet")

struct ParqFloat32 <: ParquetBitsType end
juliatype(::ParqFloat32)::Type{Float32} = Float32

struct ParqFloat64 <: ParquetBitsType end
juliatype(::ParqFloat64)::Type{Float64} = Float64

struct ParqByteArray <: ParquetBitsType end
juliatype(::ParqByteArray)::Type{Vector{UInt8}} = Vector{UInt8}

struct ParqFixedByteArray{N} <: ParquetBitsType end
juliatype(::ParqFixedByteArray{N}) where {N} = SVector{N,UInt8}

abstract type ParquetLogicalType <: ParquetType end

struct ParqString <: ParquetLogicalType end
juliatype(::ParqString)::Type{String} = String

struct ParqMap{𝒦,𝒱} <: ParquetLogicalType end
juliatype(::ParqMap{𝒦,𝒱}) where {𝒦,𝒱} = Dict{𝒦,𝒱}

struct ParqEnum{ℐ} <: ParquetLogicalType end
juliatype(::ParqEnum{ℐ}) where {ℐ} = ℐ

struct ParqDate <: ParquetLogicalType end
juliatype(::ParqDate)::Type{Date} = Date

struct ParqTime <: ParquetLogicalType end
juliatype(::ParqTime)::Type{Time} = Time

struct ParqDateTime <: ParquetLogicalType end
juliatype(::ParqDateTime)::Type{DateTime} = DateTime

struct ParqMissingType <: ParquetLogicalType end
juliatype(::ParqMissingType)::Type{Missing} = Missing

struct ParqUUID <: ParquetLogicalType end
juliatype(::ParqUUID)::Type{UUID} = UUID

# seriously, WTF
function _thrift_extract_from_union(u)
    for ϕ ∈ propertynames(u)
        hasproperty(u, ϕ) && return getproperty(u, ϕ)
    end
end

function parqbasetype(s::Meta.SchemaElement)
    hasproperty(s, :_type) || return ParqNoType()
    t = s._type
    if t == 0
        ParqBool()
    elseif t == 1
        ParqInt32()
    elseif t == 2
        ParqInt64()
    elseif t == 3
        ParqInt96()
    elseif t == 4
        ParqFloat32()
    elseif t == 5
        ParqFloat64()
    elseif t == 6
        ParqByteArray()
    elseif t == 7
        ParqFixedByteArray{s.type_length}()
    else
        error("schema has invalid bits type $t, this may indicate a corrupt schema")
    end
end

function _legacy_parqtype(s::Meta.SchemaElement)
    hasproperty(s, :converted_type) || return parqbasetype(s)
    t = s.converted_type
    if t == 0
        ParqString()
    elseif t == 6
        ParqDate()
    else
        error("some dumbass probably did not implement type $t yet")
    end
end

function parqtype(s::Meta.SchemaElement)
    hasproperty(s, :logicalType) || return _legacy_parqtype(s)
    t = _thrift_extract_from_union(s.logicalType)
    if t isa Meta.StringType
        ParqString()
    elseif t isa Meta.DateType
        ParqDate()
    elseif t isa Meta.TimeType
        ParqTime()
    elseif t isa Meta.TimestampType
        ParqDateTime()
    elseif t isa Meta.NullType
        ParqMissingType()
    elseif t isa Meta.UUIDType
        ParqUUID()
    else
        error("some dumbass probably did not implement type $t yet")
    end
end

struct SchemaElement{𝒯}
    name::String
    type::𝒯
    field_id::Union{Nothing,Int}
end

function SchemaElement(s::Meta.SchemaElement)
    fid = hasproperty(s, :field_id) ? getproperty(s, :field_id) : nothing
    t = parqtype(s)
    #NOTE: children will be part of the inferred type, might need additional fields
    SchemaElement{typeof(t)}(s.name, t, fid)
end
