
#WARN: not supporting all encdoings of levels yet, will have to go back and clean up

#TODO: also whatever definition levels need to do

function loadnullable(pl::PageLoader, max_level::Integer=1)
    io = IOBuffer(view(pl))
    r = decodehybrid(UInt32, io, bytewidth(max_level))
    n = count(!iszero, r)
    @infiltrate
    v = if n == nvalues(pl)
        Arrow.Primitive(juliabasetype(pl), read(io), Arrow.ValidityBitmap(ones(Bool, n)), pl.page.buffer, n,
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
