
function basetype(s::Meta.SchemaElement)
    hasproperty(s, :_type) || return UnionAll
    n = s._type
    if n == 0
        Bool
    elseif n == 1
        Int32
    elseif n == 2
        Int64
    elseif n == 3
        Int128  #WARN: this is an Int96 in parquet, need to figure out how to deal with this
    elseif n == 4
        Float32
    elseif n == 5
        Float64
    elseif n == 6
        Vector{UInt8}
    elseif n == 7
        NTuple{s.type_length,UInt8}
    else
        error("schema has invalid basic type $n, this may indicate a corrupt schema")
    end
end

function _legacy_logicaltype(s::Meta.SchemaElement)
end

function logicaltype(s::Meta.SchemaElement)
    hasproperty(s, :logicalType) || _legacy_logicaltype(s)
    s.logicalType
end


struct SchemaElement
    name::String
    type::Type
    logical::Type
    children::Vector{SchemaElement}
    field_id::Union{Nothing,Int}
end

function SchemaElement(s::Meta.SchemaElement)
    fid = hasproperty(s, :field_id) ? nothing : s.field_id
    SchemaElement(s.name, basetype(s), logicaltype(s), SchemaElement[], fid)
end
