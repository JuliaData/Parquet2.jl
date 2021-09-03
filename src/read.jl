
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
            push!(v, missing)
            continue
        end
        ℓ = reinterpret(UInt32, view(u, k:(k+3)))[1]
        k += 4
        v[i] = view(u, k:(k + ℓ - 1))
        k += ℓ
    end
    v
end

function _loadbits(pl::PageLoader,
                   v::AbstractVector{UInt8}=decompressedview(pl),
                  )
    𝒯 = juliabasetype(pl)
    n = nvalues(pl)
    if isbitstype(𝒯)
        reinterpret(𝒯, view(v, 1:(n*sizeof(𝒯))))
    else
        u = view(v, 1:length(pl))
        _load_byte_arrays(u, n)
    end
end

function loadbitsnullable(pl::PageLoader, max_level::Integer=1,
                          v::AbstractVector{UInt8}=decompressedview(pl),
                         )
    io = IOBuffer(v)
    r = decodehybrid(UInt32, io, nvalues(pl), bitwidth(max_level))
    i = position(io) + 1
    n = count(!iszero, r)
    𝒯 = juliabasetype(pl)
    # note that the page may contain padding, so it's not sufficient to determine length of view
    if isbitstype(𝒯)
        ω = reinterpret(𝒯, view(v, i:(i + n*sizeof(𝒯) - 1)))
        n == nvalues(pl) ? ω : _loadbitsnullable(𝒯, ω, r)
    else
        u = view(v, i:length(pl))
        _loadbitsnullable(𝒯, u, r)
    end
end

function loadbits(pl::PageLoader)
    mr = maxreplevel(pl)
    md = maxdeflevel(pl)
    if mr > 0
        error("some dumbass didn't implement repetition levels yet")
    end
    @infiltrate
    if pl.page.header isa DictionaryPageHeader
        _loadbits(pl)
    elseif md > 0
        loadbitsnullable(pl, md)
    else
        _loadbits(pl)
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


load(pl::PageLoader) = BroadcastArray(x -> convertvalue(parqtype(pl), x), loadbits(pl))

