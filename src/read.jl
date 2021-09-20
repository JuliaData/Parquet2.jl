
const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

function _loadbitsnullable(::Type{𝒯}, w::AbstractVector{𝒯}, r::AbstractVector{<:Integer}) where {𝒯}
    v = Vector{Union{𝒯,Missing}}(undef, length(r))
    i = 1
    @inbounds for j ∈ 1:length(r)
        if r[j] > 0
            v[j] = w[i]
            i += 1
        else
            v[j] = missing
        end
    end
    v
end

function _load_byte_arrays(u::AbstractVector{UInt8}, n::Integer)
    v = Vector{ByteArrayView}(undef, n)
    k = 1
    @inbounds for i ∈ 1:n
        ℓ = reinterpret(UInt32, view(u, k:(k+3)))[1]
        k += 4
        v[i] = view(u, k:(k + ℓ - 1))
        k += ℓ
    end
    v
end

function _loadbitsnullable(::Type{<:Array}, u::AbstractVector{UInt8}, r::AbstractVector{<:Integer})
    v = Vector{Union{Missing,ByteArrayView}}(undef, length(r))
    k = 1
    @inbounds for (i, ρ) ∈ enumerate(r)
        if ρ == 0
            v[i] = missing
            continue
        end
        # should try to confirm this isn't too slow...
        ℓ = reinterpret(UInt32, view(u, k:(k+3)))[1]
        k += 4
        v[i] = view(u, k:(k + ℓ - 1))
        k += ℓ
    end
    v
end

function loadnullmask!(pl::PageLoader)
    md = maxdeflevel(pl)
    hasnullmask(pl, md) || return nothing
    io = IOBuffer(view(pl))
    r = decodehybrid(io, UInt32, bitwidth(md), nvalues(pl))
    pl.δ += position(io)
    pl.n_non_null = count(!iszero, r)
    r
end

function loadbitsplain(::Type{𝒯}, pl::PageLoader, ::Nothing=nothing) where {𝒯}
    n = nvalues(pl)
    if isbitstype(𝒯)
        reinterpret(𝒯, view(view(pl), 1:(n*sizeof(𝒯))))
    else
        _load_byte_arrays(view(pl), n)
    end
end
loadbitsplain(pl::PageLoader, ::Nothing=nothing) = loadbitsplain(juliabasetype(pl), pl, nothing)

function loadbitsplain(::Type{𝒯}, pl::PageLoader, r::AbstractVector{<:Integer}) where {𝒯}
    v = view(pl)
    # note that the page may contain padding, so it's not sufficient to determine length of view
    u = isbitstype(𝒯) ? reinterpret(𝒯, view(v, 1:(pl.n_non_null*sizeof(𝒯)))) : v
    _loadbitsnullable(𝒯, u, r)
end
loadbitsplain(pl::PageLoader, r::AbstractVector) = loadbitsplain(juliabasetype(pl), pl, r)

# since this can only be used for "dremel levels" or boos, bit width is always 1
function loadbitshybrid(::Type{𝒯}, pl::PageLoader, ::Nothing=nothing;
                     width::Integer=1) where {𝒯}
    decodehybrid(IOBuffer(view(pl)), 𝒯, width, nvalues(pl); nbytes=length(view(pl)))
end
loadbitshybrid(pl::PageLoader, ::Nothing=nothing; width::Integer=1) = loadbitshybrid(juliabasetype(pl), pl, nothing; width)

function loadbitshybrid(::Type{𝒯}, pl::PageLoader, r::AbstractVector;
                        width::Integer=1) where {𝒯}
    v = decodehybrid(IOBuffer(view(pl)), 𝒯, width, pl.n_non_null; nbytes=length(view(pl)))
    _loadbitsnullable(𝒯, v, r)
end
loadbitshybrid(pl::PageLoader, r::AbstractVector; width::Integer=1) = loadbitshybrid(juliabasetype(pl), pl, r; width)

function loadbitshybrid_dictrefs(pl::PageLoader, r::Union{AbstractVector,Nothing}=nothing)
    io = IOBuffer(view(pl))
    width = Int(leb128decode(UInt32, io))
    pl.δ += position(io)
    loadbitshybrid(UInt32, pl, r; width)
end

function loadbits(pl::PageLoader)
    reset!(pl)
    r = loadnullmask!(pl)
    enc = encoding(pl)
    if enc == :plain
        loadbitsplain(pl, r)
    elseif enc == :plain_dictionary  # deprecated
        isdictpool(pl) ? loadbitsplain(pl) : loadbitshybrid_dictrefs(pl, r)
    elseif enc == :rle_dictionary
        isdictpool(pl) ? loadbitsplain(pl) : loadbitshybrid_dictrefs(pl, r)
    else
        error("unkown encoding: $enc")
    end
end


#TODO: obviously not done with these yet...
convertvalue(::ParquetType, ::Missing) = missing
convertvalue(pt::ParquetType, x) where {𝒯} = convert(juliatype(pt), x)
convertvalue(::ParqString, x::AbstractVector{UInt8}) = String(x)
convertvalue(::ParqString, x::Vector{UInt8}) = String(copy(x))
convertvalue(pt::ParqDateTime, x) = DateTime(pt, x)
convertvalue(pt::ParqDate, x) = Date(pt, x)
convertvalue(pt::ParqTime, x) = Time(pt, x)
# fixed-length strings will have trailing 0x00 bytes that should be omitted
convertvalue(pt::ParqString, x::SVector{N,UInt8}) where {N} = rstrip(String(x), Char(0x00))

_load_direct(pl::PageLoader) = BroadcastArray(x -> convertvalue(parqtype(pl), x), loadbits(pl))

function load(pl::PageLoader)
    if isdictencoded(pl)
        pl.page.header isa DictionaryPageHeader ? _load_direct(pl) : loadbits(pl)
    else
        _load_direct(pl)
    end
end

function _split_dictionary_pages(pl)
    𝒻 = p -> p.page.header isa DictionaryPageHeader
    filter(𝒻, pl), filter(!𝒻, pl)
end

function load(rg::RowGroup, c::ColumnChunk)
    @infiltrate
    if length(children(rg.schema[c.schema_path])) > 0
        error("column $(last(c.schema_path)) has a nested schema which is not yet supported by Parquet2.jl")
    end
    pl = [PageLoader(rg, c, i) for i ∈ 1:npages(c)]
    if isdictencoded(c)
        vs, rs = _split_dictionary_pages(pl)
        vs = vcat_check_single(load.(vs))
        rs = vcat_check_single(load.(rs))
        PooledVector(vs, rs)
    else
        vcat_check_single(load.(pl))
    end
end
load(rg::RowGroup, n::Union{Integer,AbstractString}) = load(rg, ColumnChunk(rg, n))
