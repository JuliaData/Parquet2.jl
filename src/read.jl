
#WARN: not supporting all encdoings of levels yet, will have to go back and clean up

#TODO: also whatever definition levels need to do

function _loadnullable(::Type{𝒯}, w::AbstractVector{𝒯}, r::AbstractVector{<:Integer}) where {𝒯}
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

function loadnullable(pl::PageLoader, max_level::Integer=1)
    v = view(pl)
    io = IOBuffer(v)
    r = decodehybrid(UInt32, io, bytewidth(max_level))
    i = position(io) + 1
    n = count(!iszero, r)
    𝒯 = juliabasetype(pl)
    w = reinterpret(𝒯, view(v, i:(i + n*sizeof(𝒯) - 1)))
    v = if n == nvalues(pl)
        w
    else
        _loadnullable(𝒯, w, r)
    end
end

function load(pl::PageLoader)
    mr = maxreplevel(pl)
    md = maxdeflevel(pl)
    if mr > 0
        error("some dumbass didn't implement repetition levels yet")
    end
    #TODO: need other methods
    md > 0 ? loadnullable(pl, md) : load(pl)
end
