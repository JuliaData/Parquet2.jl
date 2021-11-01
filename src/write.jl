
function Meta.KeyValue(p::Pair)
    o = Meta.KeyValue(;key=p[1])
    (isnothing(p) || ismissing(p)) || (o.value = p[2])
    o
end

function Metadata.FileMetaData(sch::AbstractVector{<:Meta.SchemaElement}, nrows::Integer;
                               metadata::AbstractDict=Dict{String,String}())
    m = Meta.FileMetaData(
                          version = 1,
                          schema = sch,
                          num_rows = nrows,
                          row_groups = Meta.RowGroup[],
                         )
    if !isempty(metadata)
        m.key_value_metadata = pack_thrift_metadata(metadata)
    end
    m
end
