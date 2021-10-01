module Parquet2Tests

using Parquet2
using ReTest, Random, Dates
using Tables

const ≐ = isequal

include("gentables.jl")


testload(file::Symbol) = Parquet2.Dataset(testfilename(file))


# this is deliberately broken into multiple tests to be more manageable
function table_compare(df1, df2)
    cols1, cols2 = Tables.Columns.(Tables.columns.((df1, df2)))
    @test propertynames(cols1) == propertynames(cols2)
    for ((k1,v1), (k2,v2)) ∈ zip(pairs(cols1), pairs(cols2))
        @test string(k1) == string(k2)
        @test v1 ≐ v2
    end
end


@testset "reference" begin
    @testset "std_rand_fastparquet" begin
        table_compare(standard_test_table(), testload(:std_fastparquet))
        table_compare(random_test_table(), testload(:rand_fastparquet))
    end

    @testset "std_rand_pyarrow" begin
        table_compare(standard_test_table(), testload(:std_pyarrow))
        table_compare(random_test_table(), testload(:rand_pyarrow))
    end
end


end
