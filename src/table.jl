
abstract type ParquetTable end


root_schema_node(t::ParquetTable) = t.schema

DataAPI.ncol(t::ParquetTable) = length(children(root_schema_node(t)))

column_schema_nodes(t::ParquetTable) = collect(children(root_schema_node(t)))

Base.names(t::ParquetTable) = [n.name for n ∈ column_schema_nodes(t)]

# methods for getting schema nodes in with SchemaNode in schema.jl

parqtype(t::ParquetTable, n::Union{Integer,AbstractString}) = parqtype(SchemaNode(t, n))

juliatype(t::ParquetTable, n::Union{Integer,AbstractString}) = juliatype(SchemaNode(t, n))

juliatypes(t::ParquetTable) = [juliatype(t, n) for n ∈ 1:ncol(t)]

coltypes(t::ParquetTable) = [juliatype(n) for n ∈ column_schema_nodes(ds)]

Tables.istable(::ParquetTable) = true

Tables.columnaccess(::ParquetTable) = true

Tables.columns(t::ParquetTable) = t

Tables.schema(t::ParquetTable) = Tables.Schema(names(t), juliatypes(t))
