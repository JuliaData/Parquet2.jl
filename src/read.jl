
#WARN: not supporting all encdoings of levels yet, will have to go back and clean up

#TODO: also whatever definition levels need to do

function loadnullable(pl::PageLoader, max_level::Integer=1)
    v = view(pl)
    io = IOBuffer(v)
    r = decodehybrid(UInt32, io, bytewidth(max_level))
    i = position(io) + 1
    n = count(!iszero, r)
    𝒯 = juliabasetype(pl)
    v = if n == nvalues(pl)
        b = reinterpret(𝒯, view(v, i:(i + n*sizeof(𝒯) - 1)))
        Arrow.Primitive(𝒯, pl.page.buffer.v, Arrow.ValidityBitmap(ones(Bool, n)), b, n,
                        Dict{String,String}())
    else
        error("didn't get here yet")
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
