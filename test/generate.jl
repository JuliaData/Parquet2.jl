using PyCall, Dates, DataFrames, Random, BenchmarkTools, OrderedCollections
using Parquet2

#TODO: this is not going to stay as a test dependency
import Parquet


const pynone = pybuiltin("None")
const fastparquet = pyimport("fastparquet")
const pandas = pyimport("pandas")
const pyarrow = pyimport("pyarrow")
const pyarrowq = pyimport("pyarrow.parquet")

const FILENAMES = Dict(:std_fastparquet=>joinpath(@__DIR__,"data","std_fastparquet.parq"),
                       :std_pyarrow=>joinpath(@__DIR__,"data","std_pyarrow.parq"),
                      )


function standard_test_dataframe(N::Integer=500)
    a, b = divrem(N, 3)
    dct = OrderedDict("floats"=>collect(range(0.0, 1.0, length=N)),
                      "ints"=>collect(1:N),
                      "ints_missing"=>[1; nothing; 3:N],
                      "strings"=>[repeat(["kirk"], a); repeat(["spock"], a); repeat(["bones"], a+b)],
                      "strings_missing"=>["what up"; nothing; repeat(["what up"], N-2)],
                      "timestamp"=>DateTime(1970,1,1) .+ Minute.(1:N),
                      "timestamp_missing"=>[DateTime(1970,1,1); nothing; DateTime(1970,1,1) .- Second.(3:N)],
                     )
    # should partition on the below column when writing
    vc = pandas.Series([repeat([1], a); repeat([2], a); repeat([3], a+b)]; dtype="category")
    vcm = pandas.Series([1; nothing; repeat([3], N-2)]; dtype="category")
    df = pandas.DataFrame(dct)
    set!(df, "dictionary", vc)
    set!(df, "dictionary_missing", vcm)
    df
end

function save_standard_test_fastparquet(df=standard_test_dataframe())
    fastparquet.write(FILENAMES[:std_fastparquet], df)
end

#TODO: even fastparquet can't read pyarrow output! schema is different somehow
function save_standard_test_pyarrow(df=standard_test_dataframe())
    pyarrowq.write_table(pyarrow.Table.from_pandas(df), FILENAMES[:std_pyarrow], row_group_size=df.shape[1]÷2,
                         version="2.0")
end

pyload(file::Symbol) = fastparquet.ParquetFile(FILENAMES[file]).to_pandas()

testload(file::Symbol) = Parquet2.Dataset(FILENAMES[file])
