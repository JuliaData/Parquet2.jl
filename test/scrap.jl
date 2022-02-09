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

test_table() = (A=1.0:5.0, B=1:5, C=[1,missing,3,4,5])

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
    fmd = Parquet2.writefile(io, tbl)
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
    ds.meta_orig.row_groups[1].columns[3]
end
function get_schema_node(ds::Dataset)
    ds.meta_orig.schema[4]
end
function get_page(ds::Dataset)
    c = ds[1][3]
    pgs = collect(Parquet2.pages(c))
    only(pgs)
end

function setup()
    quote
        pyv = py_testbuffer()
        v = testbuffer()

        pyds = Dataset(pyv)
        pymeta = pyds.meta_orig
        pyc = get_column_meta(pyds)
        pyn = get_schema_node(pyds)
        pyp = get_page(pyds)

        ds = Dataset(v)
        meta = ds.meta_orig
        c = get_column_meta(ds)
        n = get_schema_node(ds)
        p = get_page(ds)
    end
end


#FUCK: gave up on DataPageHeaderV2 because fastparquet implementation seems screwed up and I can't
#debug it
#
#fastparquet now seems to be working with nullables but pyarrow gives bogus output.
#
#*problem must be with metadata*; can verify we have exactly the same page buffer as pyarrow

