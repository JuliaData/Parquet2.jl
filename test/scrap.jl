using Parquet2, Tables, FilePathsBase, FastParquet, PooledArrays
const Meta = Parquet2.Meta
using TableOperations; const TO = TableOperations
using QuickMenus, PrettyPrinting

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: load, columnload
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups

using Parquet2: thriftshow

using Cthulhu

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

_sparkparq() = joinpath(_fastparquet_test_dir(), "spark-date-empty-rg.parq")

test_table() = (floats=1.0:5.0,
                ints=1:5,
                ints_missing=[1,missing,3,4,5],
                strings=["", "a", "ab", "abc", "abcd"],
                strings_missing=["", "a", missing, "abc", "abcd"],
                timestamps=DateTime(1970,1,1) .+ Minute.(1:5),
                timestamps_missing=[DateTime(2001,1,1),missing,DateTime(2001,3,1),DateTime(2001,4,1),DateTime(2001,5,1)],
                dates=Date(1939,1,1) .+ Day.(1:5),
                dates_missing=[Date(1993,1,1),missing,Date(1993,1,3),Date(1993,1,4),Date(1993,1,5)],
                missings=fill(missing, 5),
                jsons=[Dict("a"=>n, "b"=>n+1) for n ∈ 1:5],
                jsons_missing=[Dict("a"=>1), missing, Dict("a"=>3), Dict("a"=>4), Dict("a"=>5)],
                bsons=[Dict("a"=>n, "b"=>n+1) for n ∈ 1:5],
                byte_arrays=Vector{UInt8}[[0,1], [1,2], [2,3], [3,4], [4,5]],
                arrays=[[1,2],[3,4],[5,6,7],missing,[9]],
                dict=PooledArray(["a", "a", "ab", "abc", "ab"]),
                dict_missing=PooledArray(["a", missing, "ab", "abc", "ab"]),
               )

function py_testbuffer(tbl=test_table())
    df = to_pandas(tbl)
    tmp = mktemp()
    mktemp() do path, io
        #fastparquet.write(path, df)
        pyarrowq.write_table(pyarrow.Table.from_pandas(df), path; use_dictionary=true, compression="none")
        seekstart(io)
        read(io)
    end
end

function testbuffer(tbl=test_table(); kw...)
    io = IOBuffer()
    fmd = Parquet2.writefile(io, tbl;
                             compression_codec=:snappy,
                             bson_columns=[:bsons],
                             npages=2,
                             kw...
                            )
    take!(io)
end

function whatthefuck()
    v = [0x01, 0x00, 0x00, 0x00, 0x03, 0x02, 0x03, 0xe4]
end

function fastparquetfile(v::AbstractVector{UInt8}; kw...)
    mktemp() do path, io
        write(io, v)
        close(io)
        fastparquet.ParquetFile(path; kw...).to_pandas()
    end
end


scrap() = quote
    tbl = test_table()
    v = testbuffer(tbl)

    ds = Dataset(v)
    c = ds[1][2]
    pls = Parquet2.pageloaders(c) |> collect
    df = DataFrame(ds)

    pyf = pyloadbuffer_fastparquet(v)
    pya = pyloadbuffer_pyarrow(v)
end


#====================================================================================================
       TODO:

- I am nervous about DataAPI.refarray if null is present... are we guaranteed to get consistent
    indexing if we just remove missing? (think it would always have to be first level)
- pyarrow can't read us now for some fucking reason 😠
====================================================================================================#
