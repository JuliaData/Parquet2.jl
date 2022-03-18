```@meta
CurrentModule = Parquet2
```

# API

```@index
```

## Basic Usage
```@docs
Dataset
RowGroup
Column
load
metadata
FileWriter
writefile
```

## Schema and Introspection
```@docs
SchemaNode
PartitionNode
Page
ColumnStatistics

parqtype
juliatype
juliamissingtype
nvalues
iscompressed
isdictencoded
pages
```

## Internals
See [Internals](@ref internals_api).
