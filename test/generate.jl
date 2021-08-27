using PyCall, Parquet, Dates, DataFrames, Random, BenchmarkTools


const pynone = pybuiltin("None")
const fastparquet = pyimport("fastparquet")
const pandas = pyimport("pandas")

#TODO: next try some more of these columns with nulls as handling nulls is by far the messiest thing


function maketest()
    df = pandas.DataFrame(Dict("floats"=>collect(range(0.0, 1.0, length=100)),
                               "ints"=>collect(1:100),
                               "ints_missings"=>[1; nothing; 3:100],
                               "strings"=>["what up" for i ∈ 1:100],
                               "timestamp"=>DateTime(1970,1,1) .+ Minute.(1:100),
                              )
                         )
    #set!(df.ints, 0, pynone)
    df
end

function savetest(fname="test1.parq", df=maketest())
    isfile(fname) && rm(fname)
    fastparquet.write(fname, df, times="int96", has_nulls=["ints_missings"],
                      fixed_text=Dict("strings"=>10))
end

loadtestfile(fname="test1.parq") = getfield(read_parquet(fname), :parfile)

function testfile(fname="test1.parq", df=maketest())
    isfile(fname) && rm(fname)
    savetest(fname, df)
    loadtestfile(fname)
end

