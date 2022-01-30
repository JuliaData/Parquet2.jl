using Parquet2, Tables, FilePathsBase, FastParquet
using TableOperations; const TO = TableOperations
using QuickMenus

using Parquet2: Dataset, SchemaNode, PageIterator, Column, Page, PageLoader, RowGroup
using Parquet2: leb128encode, leb128decode
using Parquet2: loadbits, load
using Parquet2: Fetcher, VectorFetcher
using Parquet2: nrowgroups

using Parquet2: bitpack, BitUnpackVector

includet("genparquet.jl")

_fastparquet_test_dir() = "/home/expandingman/src/fastparquet/test-data/"

_sparkparq() = joinpath(_fastparquet_test_dir(), "spark-date-empty-rg.parq")

test_table() = (A=1.0:5.0, B=1:5, C=[1,missing,3,4,5])

function pyarrow_testbuffer(tbl=test_table())
    df = to_pandas(tbl)
    mktemp() do path, io
        fastparquet.write(path, df)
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

function setup()
    quote
        pyv = pyarrow_testbuffer()
        v = testbuffer()

        pyds = Dataset(pyv)
        pyrg = pyds[1]
        pyc = pyrg[3]
        pypl = pyc[1]

        ds = Dataset(v)
        rg = ds[1]
        c = rg[3]
        pl = c[1]
    end
end


#FUCK: we are now reading this ok but pyarrow segfaults now and fastparquet is MIA

# can't find the difference... for the third column, my buffer is 38 bytes and theres is 48...
# neither of these looks like 8 byte padding...
# possible that whatever is fucking up the metadata is causing pyarrow to segfault

