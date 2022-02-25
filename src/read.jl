
# element type of byte arrays in parquet columns
const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

"""
    convertvalue(pt::ParquetType, x)

Provided the parquet encoded value `x` convert it to the Julia object appropriate for the parquet type `pt`.
"""
convertvalue(::ParquetType, ::Missing) = missing
convertvalue(pt::ParquetType, x) where {𝒯} = convert(juliatype(pt), x)
convertvalue(::ParqString, x::AbstractVector{UInt8}) = String(x)
convertvalue(::ParqString, x::Vector{UInt8}) = String(copy(x))
convertvalue(pt::ParqDateTime, x) = DateTime(pt, x)
convertvalue(pt::ParqDate, x) = Date(pt, x)
convertvalue(pt::ParqTime, x) = Time(pt, x)
# fixed-length strings will have trailing 0x00 bytes that should be omitted
convertvalue(pt::ParqString, x::SVector{N,UInt8}) where {N} = rstrip(String(x), Char(0x00))
convertvalue(pt::ParqDecimal, x::Integer) = Dec64(pt, x)
convertvalue(pt::ParqDecimal, x::StaticArray) = Dec64(pt, x)
convertvalue(pt::ParqUUID, x::StaticArray) = UUID(staticarray2int(UInt128, x))

# ensure this doesn't try to do something crazy
convertvalue(::ParqFixedByteArray, v::StaticArray) = v

convertvalue(::ParqJSON, x::AbstractVector{UInt8}) = JSON3.read(x, Union{Dict{String,Any},Vector{Any}})
convertvalue(pt::ParqJSON, x::AbstractString) = convertvalue(pt, codeunits(x))

# unfortunately LightBSON requires us to make this into a regular Vector
convertvalue(::ParqBSON, x::AbstractVector{UInt8}) = bson_read(Vector(x))

# the following are to resolve method ambiguities
for PT ∈ (:ParqDateTime, :ParqDate, :ParqTime)
    @eval convertvalue(::$PT, ::Missing) = missing
end

struct VectorWithStatistics{𝒯,𝒱<:AbstractVector{𝒯}} <: AbstractVector{𝒯}
    statistics::ColumnStatistics  # for now this is not fully typed in case of nulls
    data::𝒱

    VectorWithStatistics(stats::ColumnStatistics, v::AbstractVector) = new{eltype(v),typeof(v)}(stats, v)
end

Base.size(v::VectorWithStatistics) = size(v.data)

Base.getindex(v::VectorWithStatistics, i::Int) = v.data[i]::eltype(v)

Base.IndexStyle(::Type{<:VectorWithStatistics}) = IndexLinear()

Base.minimum(v::VectorWithStatistics) = v.statistics.min ≡ nothing ? minimum(v) : v.statistics.min
Base.maximum(v::VectorWithStatistics) = v.statistics.max ≡ nothing ? maximum(v) : v.statistics.max

function Base.count(::typeof(ismissing), v::VectorWithStatistics)
    v.statistics.n_null ≡ nothing ? count(ismissing, v) : v.statistics.n_null
end
Base.count(::typeof(!ismissing), v::VectorWithStatistics) = length(v) - count(ismissing, v)


mutable struct ColumnOutput{𝒞<:Column,𝒯,ℳ}
    column::𝒞
    values::Vector{𝒯}
    pool::Vector{ℳ}
    k::Int  # current index
end

pageloaders(co::ColumnOutput) = pageloaders(co.column)

function ColumnOutput(c::Column)
    vals = outputvector(c)
    pool = poolvector(c)
    ColumnOutput{typeof(c),eltype(vals),eltype(pool)}(c, vals, pool, 1)
end


function _loadplain_bits!(o::AbstractVector, k::Integer, v::AbstractVector, n::Integer, pt::ParquetType)
    i = 1
    for j ∈ k:(k+n-1)
        o[j] = convertvalue(pt, v[i])
        i += 1
    end
    nothing
end
function _loadplain_bits!(o::AbstractVector{Union{Missing,𝒯}}, k::Integer, v::AbstractVector, n::Integer,
                          pt::ParquetType,
                         ) where {𝒯}
    i = 1
    for j ∈ k:(k+n-1)
        isassigned(o, j) && ismissing(o[j]) && continue
        o[j] = convertvalue(pt, v[i])
        i += 1
    end
    nothing
end

function _loadplain_bytearrays!(o::AbstractVector, k::Integer, v::AbstractVector, n::Integer, pt::ParquetType)
    m = 1
    for j ∈ k:(k+n-1)
        ℓ = reinterpret(UInt32, view(v, m:(m+3)))[1]
        m += 4
        o[j] = convertvalue(pt, view(v, m:(m + ℓ - 1)))
        m += ℓ
    end
    nothing
end
function _loadplain_bytearrays!(o::AbstractVector{Union{𝒯,Missing}}, k::Integer, v::AbstractVector, n::Integer,
                                pt::ParquetType) where {𝒯}
    m = 1
    for j ∈ k:(k+n-1)
        isassigned(o, j) && ismissing(o[j]) && continue
        ℓ = reinterpret(UInt32, view(v, m:(m+3)))[1]
        m += 4
        o[j] = convertvalue(pt, view(v, m:(m + ℓ - 1)))
        m += ℓ
    end
    nothing
end

function _loadbits_refs!(o::AbstractVector{Union{𝒯,Missing}}, k::Integer, n::Integer, p::AbstractVector,
                         hd::HybridDecoder) where {𝒯}
    for x ∈ hd
        while isassigned(o, k) && ismissing(o[k])
            k += 1
        end
        o[k] = p[x+1]
        k += 1
    end
    k
end
function _loadbits_refs!(o::AbstractVector, k::Integer, n::Integer, p::AbstractVector, hd::HybridDecoder)
    for x ∈ hd
        o[k] = p[x+1]
        k += 1
    end
    k
end

function _load_def_levels!(o::AbstractVector, k::Integer, hd::HybridDecoder)
    n = 0
    for (j, x) ∈ enumerate(hd)
        if iszero(x)
            o[k+j-1] = missing
            n += 1
        end
    end
    n
end

function _loadplain!(o::AbstractVector, k::Integer, v::AbstractVector, n::Integer,
                     pt::ParquetType,
                     bt::ParquetBitsType,  # parquet base type
                     ::Type{ℬ};  # julia base type
                     n_non_null::Integer=n,
                    ) where {ℬ}
    if bt isa ParqBool
        w = BitUnpackVector{Bool}(v, 1, n)
        _loadplain_bits!(o, k, w, n, pt)
    elseif isbitstype(nonmissingtype(eltype(o))) || bt isa ParqFixedByteArray
        w = reinterpret(ℬ, view(v, 1:(n_non_null*sizeof(ℬ))))
        _loadplain_bits!(o, k, w, n, pt)
    else
        _loadplain_bytearrays!(o, k, v, n, pt)
    end
end

function _checkreplevels(pl::PageLoader)
    if hasreplevels(pl)
        error("tried to load repetition levels; this indicates an unsupported nested data format is improperly\
              trying to load")
    end
    nothing
end

function _loaddeflevels!(co::ColumnOutput, pl::PageLoader, io::IO=IOBuffer(view(pl)))
    m = maxdeflevel(pl)
    n = nvalues(pl)
    if !hasdeflevels(pl, m)
        pl.n_non_null[] = n
        return nothing
    end
    hd = HybridDecoder{UInt32}(io, bitwidth(m), n)
    n_null = _load_def_levels!(co.values, co.k, hd)
    pl.δ[] += position(io)
    pl.n_non_null[] = n - n_null
    nothing
end

function _loadpool!(co::ColumnOutput, pl::PageLoader)
    k = length(co.pool) + 1
    n = nvalues(pl)
    v = view(pl)
    resize!(co.pool, length(co.pool) + nvalues(pl))
    # this assumes the dict pool is always plain encoded
    _loadplain!(co.pool, k, v, n, parqtype(pl), parqbasetype(pl), juliabasetype(pl))
end

function _loadrefs!(co::ColumnOutput, pl::PageLoader, io::IO=IOBuffer(view(pl)))
    n = pl.n_non_null[]
    w = Int(leb128decode(UInt32, io))
    pl.δ[] += 4
    hd = HybridDecoder{UInt32}(io, w, n; nbytes=bytesavailable(io))
    co.k = _loadbits_refs!(co.values, co.k, nvalues(pl), co.pool, hd)
    nothing
end

function _loadplain!(co::ColumnOutput, pl::PageLoader)
    n = nvalues(pl)
    _loadplain!(co.values, co.k, view(pl), n, parqtype(pl), parqbasetype(pl), juliabasetype(pl);
                n_non_null=pl.n_non_null[],
               )
    co.k += n
end

function load!(co::ColumnOutput, pl::PageLoader)
    reset!(pl)
    _checkreplevels(pl)
    _loaddeflevels!(co, pl)
    if isdictpool(pl)
        _loadpool!(co, pl)
    elseif isdictrefs(pl)
        _loadrefs!(co, pl)
    else
        _loadplain!(co,pl)
    end
end

"""
    _defaultvalue(c::Column)

Get the default value that will fill an output column constructed for `c`.  This is important because of the way
`missing`s are handled, it must be possible to determine which elements of an uninitialized array are null.
"""
function _defaultvalue(c::Column)
    jt = juliatype(c)
    if jt <: DecFP.DecimalFloatingPoint
        jt(0.0)
    else
        jt(zero(juliabasetype(c)))
    end
end

"""
    outputvector(c::Column)

Create an uninitialized output vector to which the values of column `c` can be written.  There is some subtlety in
the element type in cases where `missing` is present because of the different semantics for uninitialized arrays
for bits-types and non-bits-types.
"""
function outputvector(c::Column, n::Integer=nvalues(c))
    jt = juliamissingtype(c)
    if jt >: Missing
        t = nonmissingtype(jt)
        if isbitstype(t)
            o = Vector{jt}(undef, n)
            o .= _defaultvalue(c)
            o
        elseif t <: StaticVector
            # don't specify further than StaticVector to avoid conversion catastrophes
            Vector{Union{Missing,StaticVector}}(undef, n)
        else
            # in this case we can use isassigned to determine if null
            Vector{jt}(undef, n)
        end
    else
        Vector{jt}(undef, n)  # no need for annoying shit
    end
end

poolvector(c::Column) = Vector{juliatype(c)}()

function load!(co::ColumnOutput)
    for pl ∈ pageloaders(co)
        load!(co, pl)
    end
    co.values
end

"""
    load(c::Column)
    load(rg::RowGroup, n::Union{Integer,AbstractString})

Deserialize the column `c` (or the `n`th column of `rg`).  The column will be decompressed and converted into
a format which is readable by Julia.  How this is done depends on the column.  If the column has nulls,
is a dictionary column or the `always_allocate` option is set, a new array will be allocated for all data.
This is often unavoidable because the parquet memory format is so different from Julia's (and other languages)
in-memory format.  In simpler cases, the column will be a view of decompressed data or, if there is no compression,
a view directly into the underlying data buffer which is lazily converted.
"""
function load(c::Column)
    # ignore unsupported nested column types
    if c.type isa Union{ParqTree,ParqMap,ParqList}
        @warn("column \"$(name(c))\" is nested and not supported by Parquet2.jl")
        return Fill(juliatype(c)(), nvalues(c))
    end
    try
        (juliamissingtype(c) ≡ Missing) && return Fill(missing, nvalues(c))
        co = ColumnOutput(c)
        load!(co)
        o = co.values
        has_any_statistics(c.statistics) && (o = VectorWithStatistics(c.statistics, o))
        o
    catch e
        @error("column \"$(name(c))\" hit an error when loading", exception=e, column=c)
        rethrow(e)
    end
end
load(rg::RowGroup, n::Union{Integer,AbstractString}) = load(rg[n])

# this is makes columns that are just vectors compatible with the interface
load(v::AbstractVector) = v

