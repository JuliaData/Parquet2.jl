```@meta
CurrentModule = Parquet2
```

# API

```@index
```

## Basic Usage
```@docs
Dataset
readfile
ColumnOption
RowGroup
Column
load
metadata
FileWriter
writefile
writeiterable!
```

## Schema and Introspection
```@docs
SchemaNode
PartitionNode
Page
ColumnStatistics
VectorWithStatistics

PageHeader
DataPageHeader
DictionaryPageHeader

parqtype
juliatype
juliamissingtype
nvalues
iscompressed
isdictencoded
pages
pages!
```

## Internals
See [Internals](@ref internals_api).
