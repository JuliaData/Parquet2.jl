using Parquet2, Tables, FilePathsBase
const Meta = Parquet2.Meta
using BenchmarkTools, QuickMenus, Cthulhu, ProfileView

using Parquet2: Dataset, Column, ColumnAllocLoader, PageLoader, HybridIterator, BitUnpackVector
using Parquet2: load, load!, pageloaders, pages!, pages, outputvector, reset!, bitpack!
using Parquet2: maxdeflevel, nvalues, hasdeflevels, bitwidth, isdictpool, isdictrefs
using Parquet2: leb128decode
using Parquet2: _loaddeflevels!, _loadrefs!, _loadbits_refs!


testdataset(fname="testfile.parq") = Dataset(fname)

testcolumn(n=1, ds=testdataset()) = ds[1][n]

function getproblemdata(c=testcolumn())
    co = ColumnAllocLoader(c)
    pl1 = PageLoader(c, pages(c)[1])
    load!(co, pl1)
    pl2 = PageLoader(c, pages(c)[2])
    co, pl2
end

function wtf(c)
    co, pl = getproblemdata(c)
    _loaddeflevels!(co, pl)
    # from _loadrefs!
    v = view(pl)
    n = pl.n_non_null[]
    w, δ = leb128decode(UInt32, v, 1)
    pl.δ[] += δ - 1
    hi = HybridIterator{UInt32}(v, δ, w, n, length(v)-δ)
    N = nvalues(pl)
    @code_warntype _loadbits_refs!(co.values, co.k, N, co.pool, hi)
end

function benchtest(c)
    @benchmark begin
        _loadbits_refs!(co.values, co.k, N, co.pool, hi)
    end setup=begin
        co, pl = getproblemdata($c)
        _loaddeflevels!(co, pl)
        # from _loadrefs!
        v = view(pl)
        n = pl.n_non_null[]
        w, δ = leb128decode(UInt32, v, 1)
        pl.δ[] += δ - 1
        hi = HybridIterator{UInt32}(v, δ, w, n, length(v)-δ)
        N = nvalues(pl)
    end evals=1
end

function bitpack_test_buffer()
    io = IOBuffer()
    bitpack!(io, repeat(1:5, 10^4), 3)
    take!(io)
end

#FIX: looks like _loadbits_refs is really slow
# suspect type stability but not sure... looks like bit unpacking is more of a problem but
# microbenchmark on BitUnpackVector look extremely fast
#
# also I still suspect the strings are slower than the other columns
#
#
# I think I probably give up with this stuff for now...
# should implement stuff like parallel page loading and PooledVector outputs
#
# also _loadplain_bytearrays is maybe slow?
