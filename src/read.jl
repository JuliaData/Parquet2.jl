
#TODO: also whatever definition levels need to do

const ByteArrayView = SubArray{UInt8,1,Vector{UInt8},Tuple{UnitRange{Int64}},true}

function _loadbitsnullable(::Type{𝒯}, w::AbstractVector{𝒯}, r::AbstractVector{<:Integer}) where {𝒯}
    v = Vector{Union{𝒯,Missing}}(undef, length(r))
    i = 1
    for j ∈ 1:length(r)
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
    for i ∈ 1:n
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
    for (i, ρ) ∈ enumerate(r)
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

function loadbitsplain(::Type{𝒯}, pl::PageLoader,
                       v::AbstractVector{UInt8}=decompressedview(pl),
                      ) where {𝒯}
    n = nvalues(pl)
    if isbitstype(𝒯)
        reinterpret(𝒯, view(v, 1:(n*sizeof(𝒯))))
    else
        _load_byte_arrays(v, n)
    end
end
loadbitsplain(pl::PageLoader, v::AbstractVector{UInt8}=decompressedview(pl)) = loadbitsplain(juliabasetype(pl), pl, v)

function _load_dremel_preface(pl::PageLoader, max_level::Integer=1, v::AbstractVector{UInt8}=decompressedview(pl))
    io = IOBuffer(v)
    r = decodehybrid(UInt32, io, nvalues(pl), bitwidth(max_level))
    i = position(io) + 1
    n = count(!iszero, r)
    io, r, i, n
end

function loadbitsnullable(::Type{𝒯}, pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                          v::AbstractVector{UInt8}=decompressedview(pl),
                         ) where {𝒯}
    io, r, i, n = _load_dremel_preface(pl, max_level, v)
    # note that the page may contain padding, so it's not sufficient to determine length of view
    if isbitstype(𝒯)
        ω = reinterpret(𝒯, view(v, i:(i + n*sizeof(𝒯) - 1)))
        n == nvalues(pl) ? ω : _loadbitsnullable(𝒯, ω, r)
    else
        u = view(v, i:length(pl))
        _loadbitsnullable(𝒯, u, r)
    end
end
function loadbitsnullable(pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                          v::AbstractVector{UInt8}=decompressedview(pl))
    loadbitsnullable(juliabasetype(pl), pl, max_level, v)
end

function loadbitsplain_dictrefs(::Type{𝒯}, pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                                v::AbstractVector{UInt8}=decompressedview(pl),
                               ) where {𝒯}
    io, r, i, n = _load_dremel_preface(pl, max_level, v)
    w = Int(leb128decode(UInt32, io))
    #NOTE: as far as I can tell, the below has *completely different* formatting from the regular
    # decodehybrid case, and this is basically *undocumented*
    nbytes = Int(leb128decode(UInt32, io))
    u = decodebitpacked(io, nbytes, n, w)
    n == nvalues(pl) ? u : _loadbitsnullable(UInt32, u, r)
end
function loadbitsplain_dictrefs(pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                                v::AbstractVector{UInt8}=decompressedview(pl))
    loadbitsplain_dictrefs(UInt32, pl, max_level, v)
end

function loadbitsrle(::Type{𝒯}, pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                     v::AbstractVector{UInt8}=decompressedview(pl),
                    ) where {𝒯}
    io, r, i, n = _load_dremel_preface(pl, max_level, v)
    o = decodehybrid(𝒯, io, n, sizeof(𝒯))
    #TODO: have to handle where this is nullable
    o
end
function loadbitsrle(pl::PageLoader, max_level::Integer=maxdeflevel(pl),
                     v::AbstractVector{UInt8}=decompressedview(pl))
    loadbitsrle(juliabasetype(pl), pl, max_level, v)
end

function loadbits(pl::PageLoader)
    mr = maxreplevel(pl)
    md = maxdeflevel(pl)
    if mr > 0
        error("some dumbass didn't implement repetition levels yet")
    end
    enc = encoding(pl)
    if enc == :plain
        md > 0 ? loadbitsnullable(pl, md) : loadbitsplain(pl)
    elseif isdictencoded(pl)
        # need to check whether this is the values or ref page
        pl.page.header isa DictionaryPageHeader ? loadbitsplain(pl) : loadbitsplain_dictrefs(UInt32, pl, md)
    elseif enc == :rle
        error("encoding not implemented: $enc")
    elseif enc == :bit_packed
        error("encoding not implemented: $enc")
    elseif enc == :delta_binary_packed
        error("encoding not implemented: $enc")
    elseif enc == :delta_byte_array
        error("encoding not implemented: $enc")
    elseif enc == :byte_stream_split
        error("encoding not implemented: $enc")
    else
        error("unknown encoding: $enc")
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
