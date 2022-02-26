using Parquet2, Tables, FilePathsBase, FastParquet
const Meta = Parquet2.Meta
using TableOperations; const TO = TableOperations
using QuickMenus, PrettyPrinting

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups

using Parquet2: thriftshow

using Cthulhu

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

_sparkparq() = joinpath(_fastparquet_test_dir(), "spark-date-empty-rg.parq")

test_table() = (#floats=1.0:5.0,
                #ints=1:5,
                #ints_missing=[1,missing,3,4,5],
                #strings=["", "a", "ab", "abc", "abcd"],
                #strings_missing=["", "a", missing, "abc", "abcd"],
                #timestamps=DateTime(1970,1,1) .+ Minute.(1:5),
                #timestamps_missing=[DateTime(2001,1,1),missing,DateTime(2001,3,1),DateTime(2001,4,1),DateTime(2001,5,1)],
                #dates=Date(1939,1,1) .+ Day.(1:5),
                #dates_missing=[Date(1993,1,1),missing,Date(1993,1,3),Date(1993,1,4),Date(1993,1,5)],
                #missings=fill(missing, 5),
                #jsons=[Dict("a"=>n, "b"=>n+1) for n ∈ 1:5],
                #jsons_missing=[Dict("a"=>1), missing, Dict("a"=>3), Dict("a"=>4), Dict("a"=>5)],
                #bsons=[Dict("a"=>n, "b"=>n+1) for n ∈ 1:5],
                #byte_arrays=Vector{UInt8}[[0,1], [1,2], [2,3], [3,4], [4,5]],
                arrays=[[1,2],[3,4],[5,6,7],missing,[9]],
               )

function py_testbuffer(tbl=test_table())
    df = to_pandas(tbl)
    tmp = mktemp()
    mktemp() do path, io
        #fastparquet.write(path, df)
        pyarrowq.write_table(pyarrow.Table.from_pandas(df), path; use_dictionary=false, compression="none")
        seekstart(io)
        read(io)
    end
end

function testbuffer(tbl=test_table())
    io = IOBuffer()
    fmd = Parquet2.writefile(io, tbl;
                             #compression_codec=:snappy,
                             bson_columns=[:bsons])
    take!(io)
end

function fastparquetfile(v::AbstractVector{UInt8}; kw...)
    mktemp() do path, io
        write(io, v)
        close(io)
        fastparquet.ParquetFile(path; kw...).to_pandas()
    end
end

function hybrid_test_buffer()
    [0x40; 0x00; 0x00; 0x00; 0x7f; 0xfd; fill(0xff, 62)]
end

function test_decoder(buf=hybrid_test_buffer())
    io = IOBuffer(view(buf, :))
    HybridDecoder{UInt32}(io, 1, 500)
end

function test(c)
    pl = Parquet2.PageLoader(c, 1)
    Parquet2.reset!(pl)
    v = Vector{Union{Missing,Float64}}(undef, 500)
    io = IOBuffer(hybrid_test_buffer())
    @descend_code_warntype Parquet2.loaddeflevels!(v, pl)
end

function benchtest(c)
    @benchmark begin
        Parquet2.loaddeflevels!(v, pl)
    end setup=begin
        pl = Parquet2.PageLoader(c, 1)
        v = Parquet2.outputvector(c)
    end evals=1
end

#====================================================================================================
    Performance progress:

HybridIterator is definitely faster but we are still worryingly slower than Parquet.jl for the
problematic test case...

Looks like there are still excessive allocations, 500 MB more than Parquet.jl on whole dataset.

Otherwise, pretty stumped at this point, will have to re-do all the microbenches, but I'm not sure what
to do at this point other than elide all the string allocations.
====================================================================================================#
