module Parquet2Tests

using Parquet2
using ReTest, Random, Dates
using Tables


@testset "outer" begin
    @testset "inner" begin
        @test "what"*"up" == "whatup"
    end
end


end
