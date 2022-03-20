using Parquet2, Tables, FilePathsBase, FastParquet, PooledArrays, DecFP, UUIDs
const Meta = Parquet2.Meta
using TableOperations; const TO = TableOperations
using QuickMenus, PrettyPrinting

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: load, columnload
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups
using Parquet2: writefile

using Parquet2: thriftshow

using Cthulhu

includet("genparquet.jl")

test_table() = (dates=Date(1997,1,1) .+ Day.(1:5),
                times=Time(0) .+ Minute.(1:5),
                bools=[false,true,false,true,false],
                bools_missing=[false,missing,false,true,false],
                jsons=make_json_dicts(5),
                bsons=make_json_dicts(5),
                uuids=map(x -> uuid4(), 1:5),
               )

function py_testbuffer(tbl=test_table())
    df = to_pandas(tbl)
    tmp = mktemp()
    mktemp() do path, io
        fastparquet.write(path, df)
        #pyarrowq.write_table(pyarrow.Table.from_pandas(df), path; use_dictionary=true, compression="none")
        seekstart(io)
        read(io)
    end
end

function testbuffer(tbl=test_table(); kw...)
    io = IOBuffer()
    fmd = Parquet2.writefile(io, tbl;
                             compression_codec=:zstd,
                             bson_columns=[:bsons],
                             npages=1,
                             kw...
                            )
    take!(io)
end

function fastparquetfile(v::AbstractVector{UInt8}; kw...)
    mktemp() do path, io
        write(io, v)
        close(io)
        fastparquet.ParquetFile(path; kw...).to_pandas()
    end
end

function find_data_start(v::AbstractVector, 𝒻=Parquet2.getdecompressor(:zstd))
    for i ∈ 1:length(v)
        try
            return 𝒻(v[i:end])
        catch
            @error("nope $i")
        end
    end
end

function parallel_load(ds::Dataset)
    names(ds) |> Map(n -> Symbol(n)=>load(ds, n)) |> tcollect |> NamedTuple |> DataFrame
end

scrap() = quote
    tbl = standard_test_table(5)

    v = writefile(Vector{UInt8}, tbl; compute_statistics=[:ints])

    ds = Dataset(v)
end

