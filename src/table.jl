
abstract type ParquetTable end

isnrowsknown(t::ParquetTable) = false


struct Select{𝒯<:ParquetTable} <: ParquetTable
    table::𝒯
    columns::Vector{String}

    Select(t::ParquetTable, cols) = new{typeof(t)}(t, map(string, cols))
end

select(t::ParquetTable, cols) = Select(t, cols)

get_column_name(t::Select, n::Integer) = t.columns[n]
get_column_name(t::Select, n::AbstractString) = n

Base.length(t::Select) = length(t.table)

load(t::Select, n::Union{Integer,AbstractString}) = load(t.table, get_column_name(t, n))

isnrowsknown(t::Select) = isnrowsknown(t.table)


root_schema_node(t::ParquetTable) = t.schema
root_schema_node(t::Select) = root_schema_node(t.table)

DataAPI.ncol(t::ParquetTable) = length(children(root_schema_node(t)))
DataAPI.ncol(t::Select) = length(t.columns)

column_schema_nodes(t::ParquetTable) = collect(children(root_schema_node(t)))

Base.names(t::ParquetTable) = [n.name for n ∈ column_schema_nodes(t)]

Base.names(t::Select) = t.columns

# methods for getting schema nodes in with SchemaNode in schema.jl

parqtype(t::ParquetTable, n::Union{Integer,AbstractString}) = parqtype(SchemaNode(t, n))
parqtype(t::Select, n::Union{Integer,AbstractString}) = parqtype(t.table, get_column_name(t, n))

juliatype(t::ParquetTable, n::Union{Integer,AbstractString}) = juliatype(SchemaNode(t, n))
juliatype(t::Select, n::Union{Integer,AbstractString}) = juliatype(t.table, get_column_name(t, n))

juliamissingtype(t::ParquetTable, n::Union{Integer,AbstractString}) = juliamissingtype(SchemaNode(t, n))
juliamissingtype(t::Select, n::Union{Integer,AbstractString}) = juliamissingtype(t.table, get_column_name(t, n))

juliatypes(t::ParquetTable) = [juliamissingtype(t, n) for n ∈ 1:ncol(t)]

coltypes(t::ParquetTable) = [juliamissingtype(n) for n ∈ column_schema_nodes(ds)]

Tables.istable(::ParquetTable) = true

Tables.columnaccess(::ParquetTable) = true

Tables.schema(t::ParquetTable) = Tables.Schema(names(t), juliatypes(t))

Tables.columns(t::ParquetTable) = NamedTuple(Symbol(n)=>load(t, n) for n ∈ names(t))

