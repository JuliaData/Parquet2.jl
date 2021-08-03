using PyCall, Parquet, Dates, DataFrames, Random, BenchmarkTools


const pynone = pybuiltin("None")
const fastparquet = pyimport("fastparquet")
const pandas = pyimport("pandas")


function maketest()
    vn = map(i -> rand() > 0.8 ? nothing : rand(0:15), 1:100)
    df = pandas.DataFrame(Dict("floats"=>rand(100),
                               "ints"=>rand(0:15, 100),
                               "ints_missings"=>vn,
                               "strings"=>[randstring(rand(0:15)) for i ∈ 1:100],
                               "timestamp"=>now() .+ Minute.(1:100),
                              )
                         )
    #set!(df.ints, 0, pynone)
    df
end

function savetest(fname="test1.parq", df=maketest())
    fastparquet.write(fname, df, times="int64")
end

loadtestfile(fname="test1.parq") = getfield(read_parquet(fname), :parfile)

function testfile(fname="test1.parq", df=maketest())
    isfile(fname) && rm(fname)
    savetest(fname, df)
    loadtestfile(fname)
end

