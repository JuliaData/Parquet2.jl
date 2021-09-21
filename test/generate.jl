using PyCall, Dates, DataFrames, Random, BenchmarkTools, OrderedCollections, REPL, REPL.TerminalMenus
import Parquet  # has some annoying exports like ncols


const pynone = pybuiltin("None")
const fastparquet = pyimport("fastparquet")
const pandas = pyimport("pandas")

#TODO: next try some more of these columns with nulls as handling nulls is by far the messiest thing


function maketest()
    df = pandas.DataFrame(OrderedDict("floats"=>collect(range(0.0, 1.0, length=100)),
                                      "ints"=>collect(1:100),
                                      "ints_missings"=>[1; nothing; 3:100],
                                      "strings"=>["what up" for i ∈ 1:100],
                                      "timestamp"=>DateTime(1970,1,1) .+ Minute.(1:100),
                                     )
                         )
    df
end

function dict_encoding_wtf(fname="dictwtf.parq")
    df = pandas.DataFrame(OrderedDict("wtf"=>1:82), dtype="category")
    fastparquet.write(fname, df)
    ds = Dataset(fname)
    ld1 = PageLoader(RowGroup(ds,1), 1, 1)
    @show load(ld1)
    ld = PageLoader(RowGroup(ds, 1), 1, 2)
    ds, ld
end

function save_dict_test(fname="dictwtf.parq", df=make_dict_test())
    fastparquet.write(fname, df)
end

function savetest(fname="test1.parq", df=maketest())
    isfile(fname) && rm(fname)
    fastparquet.write(fname, df, times="int96", has_nulls=["ints_missings"],
                      fixed_text=Dict("strings"=>10),
                      compression=Dict("floats"=>Dict("type"=>"snappy")),
                     )
end

testparqsdir(fname="") = joinpath(ENV["HOME"],"src","fastparquet","test-data",fname)

testfiles() = readdir(testparqsdir())

testparq(name::AbstractString) = joinpath(testparqsdir(),name)

legacytestload(name) = Parquet.read_parquet(testparq(name))

function listtestfiles() 
    filter(readdir(testparqsdir())) do f
        s = split(f, ".")[end]
        occursin("parq", s)
    end
end

function pythontestload(name)
    pq = fastparquet.ParquetFile(testparq(name))
    df = pq.to_pandas()
end

function pythontestload()
    fs = readdir(testparqsdir())
    idx = request("python open:", RadioMenu(fs, charset=:unicode))
    pythontestload(name)
end
