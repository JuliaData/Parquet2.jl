using Parquet2, Tables, FilePathsBase, FastParquet
const Meta = Parquet2.Meta
using TableOperations; const TO = TableOperations
using QuickMenus, PrettyPrinting

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups

using Parquet2: thriftshow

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

# for metadata comparisons...

function get_column_meta(ds::Dataset)
    ds.meta_orig.row_groups[1].columns[1]
end
function get_schema_node(ds::Dataset)
    ds.meta_orig.schema[2]
end
function get_page(ds::Dataset)
    c = ds[1][1]
    pgs = collect(Parquet2.pages(c))
    only(pgs)
end

function setup()
    quote
        #pyv = py_testbuffer()
        v = testbuffer()

        #pyds = Dataset(pyv)
        #pymeta = pyds.meta_orig
        #pyc = get_column_meta(pyds)
        #pyn = get_schema_node(pyds)
        #pyp = get_page(pyds)

        ds = Dataset(v)
        meta = ds.meta_orig
        c = get_column_meta(ds)
        n = get_schema_node(ds)
        p = get_page(ds)
    end
end


#FIX: don't seem to be writing static arrays properly
