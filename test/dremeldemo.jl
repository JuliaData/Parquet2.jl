using DataStructures
const ODict = OrderedDict
#====================================================================================================
DremelDemo:

Dremel is a confusing format for columnar storage of arbitrary nested data structures with a
fixed schema.  One way to look at why it is so confusing is because it consists of multiple distinct
tree structures superimposed on each other.

In this file I work out what an implementation might look out without worrying about the really
tricky part I will have to address in Parquet2: getting everything properly typed without incurring
runtime costs.

## References:
- https://blog.twitter.com/engineering/en_us/a/2013/dremel-made-simple-with-parquet is the only
post I found that actually makes "repetition levels" comprehensible.
- http://www.goldsborough.me/distributed-systems/2019/05/18/21-09-00-a_look_at_dremel/ is somewhat
helpful if you read the former one.
- https://storage.googleapis.com/pub-tools-public-publication-data/pdf/36632.pdf is the original
paper.
====================================================================================================#

simple_example() = [1,
                    2,
                    ODict(:a=>1),
                    ODict(:b=>[1,2]),
                   ]

# this lame example comes from the paper
example() = [ODict(:DocId=>10,
                   :Links=>ODict(:Forward=>[20, 40, 60]),
                   :Name=>[ODict(:Language=>[ODict(:Code=>"en-us", :Country=>"us"),
                                             ODict(:Code=>"en"),
                                            ],
                                 :Url=>"http://A",
                                ),
                           ODict(:Url=>"http://B"),
                           ODict(:Language=>[ODict(:Code=>"en-gb", :Country=>"gb")]),
                          ]
                  ),
             ODict(:DocId=>20,
                   :Links=>ODict(:Backward=>[10, 30],
                                 :Forward=>[80],
                                ),
                   :Name=>[ODict(:Url=>"http://C")],
                  ),
            ]

getel(v, i::Integer) = v[i]
getel(v::ODict, i::Integer) = v[v.keys[i]]

getelname(v, i::Integer) = nothing
getelname(v::ODict, i::Integer) = v.keys[i]


mutable struct Decoder{T}
    obj::T
    state::Int
    name::Union{Symbol,Nothing}

    Decoder(x, state::Integer=1, name::Union{Symbol,Nothing}=nothing) = new{typeof(x)}(x, state, name)
end

Base.length(dec::Decoder) = length(dec.obj)

struct DecodeValue{T}
    x::T
    name::Union{Nothing,Symbol}

    DecodeValue(x, name::Union{Symbol,Nothing}=nothing) = new{typeof(x)}(x, name)
end

function Base.get(dec::Decoder)
    x = getel(dec.obj, dec.state)
    name = getelname(dec.obj, dec.state)
    if x isa Union{AbstractDict,AbstractArray}
        Decoder(x, 1, name)
    else
        DecodeValue(x, name)
    end
end

isdone(dec::Decoder) = dec.state > length(dec)

function next!(dec::Decoder)
    isdone(dec) && return nothing
    o = get(dec)
    dec.state += 1
    o
end

reset!(dec::Decoder) = (dec.state = 1; nothing)


mutable struct FieldWriter{T}
    replevel::Int
    deflevel::Int
    output::Vector{T}
end

#FUCK: ok, think I understand how this is supposed to work...
# the decoder needs to iterate over both bare values and values that are in arrays that are the
# immediate child of the current object...
# for example the decoder of Dict(:a=>1, :b=>[2,3,4]) should iterate through 1,2,3,4

function disassemble(dec::Decoder, W::Union{Nothing,FieldWriter}=nothing, r::Integer=0;
                     depth::Integer=0,
                    )
    ϕs = Set{Symbol}()
    while !isdone(dec)
        v = next!(dec)
        if v isa Decoder
            disassemble(v, nothing, r; depth=depth+1)
        else
            name = v.name
            isnothing(name) && (name = dec.name)
            @info("write value:", name, v.x, r, depth)
        end
    end
end
