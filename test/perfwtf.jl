using Parquet2, Tables, FilePathsBase
const Meta = Parquet2.Meta
using BenchmarkTools, QuickMenus

using Parquet2: Dataset, Column, ColumnAllocLoader, PageLoader, HybridDecoder
using Parquet2: load, load!, pageloaders, pages!, pages, outputvector, reset!
using Parquet2: maxdeflevel, nvalues, hasdeflevels, bitwidth
using Parquet2: _loaddeflevels!, _load_def_levels!

using Parquet2: HybridIterator, Fill


testdataset(fname="testfile.parq") = Dataset(fname)

testcolumn(n=1, ds=testdataset()) = ds[1][n]

function getproblemdata(c=testcolumn())
    co = ColumnAllocLoader(c)
    pl1 = PageLoader(c, pages(c)[1])
    load!(co, pl1)
    pl2 = PageLoader(c, pages(c)[2])
    co, pl2
end

function extract_hybrid_buffer(c::Column)
    co, pl = getproblemdata(c)
    n = nvalues(pl)
    # this is a length 4194304 of all 1's
    n, view(pl)
end

function hybrid_bench_decoder(c::Column)
    n, buf = extract_hybrid_buffer(c)
    hd = HybridDecoder{UInt32}(IOBuffer(buf), 1, n)
end

function bench_hybrid_buffer(c::Column)
    @benchmark begin
        collect(hd)
    end setup=begin
        hd = hybrid_bench_decoder($c)
    end evals=1
end

function iobench_contig()
    v = zeros(UInt8, 10^5)
    @benchmark begin
        read(io, 10^5)
        i = 1
        while i < 10^5
            i += 1
        end
    end setup=begin
        io = IOBuffer($v)
    end evals=1
end

function iobench()
    v = zeros(UInt8, 10^5)
    @benchmark begin
        for i ∈ 1:10^5
            read(io, UInt8)
        end
    end setup=begin
        io = IOBuffer($v)
    end evals=1
end



# yes, this is blazing fast
function benchbuffreading(pl)
    @benchmark begin
        #read(io, 64)
        for i ∈ 1:64
            read(io, UInt8)
        end
    end setup=begin
        io = IOBuffer(view($pl))
    end evals=1
end


testing() = quote
    c = testcolumn()

    @benchmark begin
        _load_def_levels!(co.values, co.k, hd)
    end setup=begin
        co, pl = getproblemdata($c)
        io = IOBuffer(view(pl))
        m = maxdeflevel(pl)
        n = nvalues(pl)
        if !hasdeflevels(pl, m)
            pl.n_non_null[] = n
            return nothing
        end
        hd = HybridDecoder{UInt32}(io, bitwidth(m), n)
    end evals=1
end


#FIX: I know what's happening... reading small amounts form IOBuffer is very slow,
# need to do everything on a vector
