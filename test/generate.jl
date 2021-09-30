using PyCall, Dates, UUIDs, DataFrames, Random, BenchmarkTools, OrderedCollections, JSON3, LightBSON
using Parquet2

#TODO: will need to test on randomly generated tables as well

const pynone = pybuiltin("None")

const fastparquet = pyimport("fastparquet")
const pandas = pyimport("pandas")
const pyarrow = pyimport("pyarrow")
const pyarrowq = pyimport("pyarrow.parquet")

# these are Python stdlibs so they should always be present
const pyuuid = pyimport("uuid")
const pydecimal = pyimport("decimal")
const pydatetime = pyimport("datetime")

# this name so as not to conflict with FilePaths.filename
testfilename(s::Symbol) = joinpath(@__DIR__,"data",string(s)*".parq")

function standard_test_dataframe(N::Integer=500)
    a, b = divrem(N, 3)
    dct = OrderedDict("floats"=>collect(range(0.0, 1.0, length=N)),
                      "ints"=>collect(1:N),
                      "ints_missing"=>[1; nothing; 3:N],
                      "strings"=>[repeat(["kirk"], a); repeat(["spock"], a); repeat(["bones"], a+b)],
                      "strings_missing"=>["what up"; nothing; repeat(["what up"], N-2)],
                      "timestamp"=>DateTime(1970,1,1) .+ Minute.(1:N),
                      "timestamp_missing"=>[DateTime(1970,1,1); nothing; DateTime(1970,1,1) .- Second.(3:N)],
                      "missings"=>fill(pynone, N),
                     )
    # should partition on the below column when writing
    vc = pandas.Series([repeat([1], a); repeat([2], a); repeat([3], a+b)]; dtype="category")
    vcm = pandas.Series([1; nothing; repeat([3], N-2)]; dtype="category")
    df = pandas.DataFrame(dct)
    set!(df, "dictionary", vc)
    set!(df, "dictionary_missing", vcm)
    df
end

make_json_dicts() = repeat([Dict("a"=>1, "b"=>[1, "kirk"], "c"=>Dict("name"=>"chekov", "rank"=>100))], 5)

function save_standard_test_fastparquet(df=standard_test_dataframe())
    fastparquet.write(testfilename(:std_fastparquet), df)
end

function save_standard_test_pyarrow(df=standard_test_dataframe())
    pyarrowq.write_table(pyarrow.Table.from_pandas(df), testfilename(:std_pyarrow), row_group_size=df.shape[1]÷2,
                         version="2.0")
end

function save_extra_types_fastparquet()
    df = pandas.DataFrame()
    set!(df, "jsons", make_json_dicts())
    set!(df, "bsons", make_json_dicts())
    set!(df, "jvm_timestamps", [DateTime(2022,3,8) + Day(i) + Minute(1) for i ∈ 0:4])
    set!(df, "fixed_strings", ["a", "ab", "abc", "abcd", "abcde"])
    set!(df, "bools", [false, true, true, false, true])
    fastparquet.write(testfilename(:extra_types_fastparquet), df,
                      times="int96",
                      # it doesn't actually make these strings for some reason, but they are still
                      # fixed arrays
                      fixed_text=Dict("fixed_strings"=>5),
                      object_encoding=Dict("jsons"=>"json", "bsons"=>"bson", "bools"=>"bool")
                     )
end

function save_extra_types_pyarrow()
    df = pandas.DataFrame()
    set!(df, "decimals", pydecimal.Decimal.(["1.0", "2.1", "3.2", "4.3", "5.4"]))
    set!(df, "dates", [Date(1990,1,i) for i ∈ 1:5])
    set!(df, "times_of_day", [pydatetime.time(i) for i ∈ 1:5])
    pyarrowq.write_table(pyarrow.Table.from_pandas(df), testfilename(:extra_types_pyarrow), version="2.0")
end

function save_hive_fastparquet()
    # if you don't delete it might get bizarre mixed thing
    rm(testfilename(:hive_fastparquet), recursive=true, force=true)
    df = pandas.DataFrame()
    set!(df, "A", [1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3])
    set!(df, "B", [fill("alpha", 8); fill("beta", 4)])
    set!(df, "data1", 1.0:12.0)
    set!(df, "data2", [1:11; nothing])
    fastparquet.write(testfilename(:hive_fastparquet), df,
                      file_scheme="hive",
                      partition_on=["A", "B"],
                     )
end


pyload(file::Symbol) = fastparquet.ParquetFile(testfilename(file)).to_pandas()

testload(file::Symbol) = Parquet2.Dataset(testfilename(file))
