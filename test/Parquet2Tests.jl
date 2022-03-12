module Parquet2Tests
__revise_mode__ = :eval  # required for Revise to work with ReTest

using Parquet2
using ReTest, Random, Dates, DecFP
using Tables

using Parquet2: Dataset, writefile

const ≐ = isequal

include("gentables.jl")


testload(file::Symbol) = Dataset(testfilename(file))


# this is deliberately broken into multiple tests to be more manageable
function table_compare(df1, df2)
    cols1, cols2 = Tables.Columns.(Tables.columns.((df1, df2)))
    @test collect(propertynames(cols1)) == collect(propertynames(cols2))
    for ((k1,v1), (k2,v2)) ∈ zip(pairs(cols1), pairs(cols2))
        @test string(k1) == string(k2)
        @test v1 ≐ v2
    end
end

# we set npages to 2 for a somewhat trickier test case
function write_file_buffer(tbl; npages=2, kw...)
    io = IOBuffer()
    writefile(io, tbl; npages, kw...)
    take!(io)
end

# we deliberately do this awkwardly to test reading/writing by filename
function write_file(𝒻, tbl)
    path = tempname()
    writefile(path, tbl)
    𝒻(path)
    isfile(path) && rm(path)
end


@testset "read_reference" begin
    @testset "std" begin
        tbl = standard_test_table()
        @testset "fastparquet" begin
            table_compare(tbl, testload(:std_fastparquet))
        end
        @testset "pyarrow" begin
            table_compare(tbl, testload(:std_pyarrow))
        end
    end

    @testset "rand" begin
        tbl = random_test_table()
        @testset "fastparquet" begin
            table_compare(tbl, testload(:rand_fastparquet))
        end
        @testset "pyarrow" begin
            table_compare(tbl, testload(:rand_pyarrow))
        end
    end

    @testset "compressed" begin
        tbl = standard_test_table()
        @testset "fastparquet" begin
            table_compare(tbl, testload(:compressed_fastparquet))
        end
        tbl = random_test_table()  # try to get a bit more variety in tests
        @testset "pyarrow" begin
            table_compare(tbl, testload(:compressed_pyarrow))
        end
    end

    @testset "extratypes_fastparquet" begin
        ds = testload(:extra_types_fastparquet)
        tbl = Tables.Columns(ds)
        dct = make_json_dicts(1)[1]
        @test all(==(dct), tbl.jsons)
        @test tbl.jvm_timestamps == [DateTime(2022,3,8) + Day(i) + Minute(1) for i ∈ 0:4]
        # note that fastparquet outputs these not as strings but arrays
        vs = [b"a\0\0\0\0", b"ab\0\0\0", b"abc\0\0", b"abcd\0", b"abcde"]
        @test tbl.fixed_strings == vs
    end

    @testset "extratypes_pyarrow" begin
        ds = testload(:extra_types_pyarrow)
        tbl = Tables.Columns(ds)
        @test all(x -> x isa DecFP.DecimalFloatingPoint, tbl.decimals)
        @test tbl.decimals == Dec64[1.0, 2.1, 3.2, 4.3, 5.4]
        @test tbl.dates == [Date(1990,1,i) for i ∈ 1:5]
        @test tbl.times_of_day == [Time(i) for i ∈ 1:5]
    end

    @testset "hive_fastparquet" begin
        ds = testload(:hive_fastparquet)
        tbl = Tables.Columns(ds)
        @test tbl.A == string.([1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])
        @test tbl.B == [fill("alpha", 8); fill("beta", 4)]
        @test tbl.data1 == 1.0:12.0
        @test tbl.data2 ≐ [1:11; missing]
    end

    @testset "simple_spark" begin
        ds = testload(:simple_spark)
        append!.((ds,), Parquet2.filelist(ds))
        tbl = Tables.Columns(ds)
        @test tbl.A == ["test1", "test2"]
        @test tbl.id == [1, 2]
        @test tbl.Date == [Date(2020,1,1), Date(2020,1,2)]
    end

    @testset "read_modes" begin
        tbl = random_test_table()
        @testset "from_vector" begin
            ds = Dataset(read(testfilename(:rand_fastparquet)))
            table_compare(tbl, ds)
        end
        @testset "from_io" begin
            open(testfilename(:rand_pyarrow)) do io
                table_compare(tbl, Dataset(io))
            end
        end
        @testset "by_column" begin
            ds = Dataset(testfilename(:rand_fastparquet), subset_length=512, fetch_by_column=true)
            table_compare(tbl, ds)
        end
    end
end

@testset "write_reference" begin
    @testset "std" begin
        tbl = standard_test_table()
        @testset "buffer" begin
            v = write_file_buffer(tbl)
            table_compare(Dataset(v), tbl)
        end
        @testset "file" begin
            write_file(tbl) do path
                table_compare(Dataset(path), tbl)
            end
        end
    end

    @testset "rand" begin
        tbl = random_test_table()
        @testset "buffer" begin
            v = write_file_buffer(tbl)
            table_compare(Dataset(v), tbl)
        end
        @testset "file" begin
            write_file(tbl) do path
                table_compare(Dataset(path), tbl)
            end
        end
    end

    #TODO: still need to test types not covered by the standard tables
end


end
