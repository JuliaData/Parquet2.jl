
"""
    ParquetTable

Tables.jl compatible abstract type of parquet table-like objects, such as `Dataset` and `RowGroup`.
"""
abstract type ParquetTable end

isnrowsknown(t::ParquetTable) = false

#TODO:! replace this stuff with TableOperations.jl
#... might need getproperty to do this

struct Select{𝒯<:ParquetTable} <: ParquetTable
    table::𝒯
    name_index::NameIndex

    Select(t::ParquetTable, cols) = new{typeof(t)}(t, cols |> Map(string) |> collect |> NameIndex)
end

select(t::ParquetTable, cols) = Select(t, cols)

Base.length(t::Select) = length(t.table)

load(t::Select, n::Union{Integer,AbstractString}) = load(t.table, t.name_index[String, n])

isnrowsknown(t::Select) = isnrowsknown(t.table)


NameIndex(t::ParquetTable) = t.name_index

partition_column_names(t::ParquetTable) = OrderedSet{String}()
partition_column_names(t::Select) = t.columns |> Filter(x -> x ∈ partition_column_names(t.table)) |> OrderedSet

npartitioncols(t::ParquetTable) = length(partition_column_names(t))

root_schema_node(t::ParquetTable) = t.schema
root_schema_node(t::Select) = root_schema_node(t.table)


column_schema_nodes(t::ParquetTable) = collect(children(root_schema_node(t)))

Base.names(t::ParquetTable) = names(NameIndex(t))

DataAPI.ncol(t::ParquetTable) = length(names(t))
# methods for getting schema nodes in with SchemaNode in schema.jl

function check_partition_column(t::ParquetTable, n::Integer)
    if n < 1
        throw(BoundsError(t, n))
    elseif n ≤ npartitioncols(t)
        true
    elseif n ≤ ncol(t)
        false
    else
        throw(BoundsError(t, n))
    end
end

function parqtype(t::ParquetTable, n::Integer)
    check_partition_column(t, n) ? ParqString() : parqtype(SchemaNode(t, n - npartitioncols(t)))
end
parqtype(t::ParquetTable, n::AbstractString) = parqtype(t, NameIndex(t)[Int, n])
parqtype(t::Select, n::Union{Integer,AbstractString}) = parqtype(t.table, NameIndex(t)[String, n])

function juliatype(t::ParquetTable, n::Integer)
    check_partition_column(t, n) ? String : juliatype(SchemaNode(t, n - npartitioncols(t)))
end
juliatype(t::ParquetTable, n::AbstractString) = juliatype(t, NameIndex(t)[Int, n])
juliatype(t::Select, n::Union{Integer,AbstractString}) = juliatype(t.table, NameIndex(t)[String, n])

function juliamissingtype(t::ParquetTable, n::Integer)
    check_partition_column(t, n) ? String : juliamissingtype(SchemaNode(t, n - npartitioncols(t)))
end
juliamissingtype(t::ParquetTable, n::AbstractString) = juliatype(t, NameIndex(t)[Int, n])
juliamissingtype(t::Select, n::Union{Integer,AbstractString}) = juliamissingtype(t.table, NameIndex(t)[String, n])

juliatypes(t::ParquetTable) = [juliamissingtype(t, n) for n ∈ 1:ncol(t)]


Tables.istable(::ParquetTable) = true

Tables.columnaccess(::ParquetTable) = true

Tables.schema(t::ParquetTable) = Tables.Schema(names(t), juliatypes(t))

Tables.columns(t::ParquetTable) = NamedTuple(Symbol(n)=>load(t, n) for n ∈ names(t))

