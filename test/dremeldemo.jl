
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

# this lame example comes from the paper
example() = [Dict(:DocId=>10,
                  :Links=>Dict(:Forward=>[20, 40, 60]),
                  :Name=>[Dict(:Language=>[Dict(:Code=>"en-us", :Country=>"us"),
                                           Dict(:Code=>"en"),
                                          ],
                               :Url=>"http://A",
                              ),
                          Dict(:Url=>"http://B"),
                          Dict(:Language=>[Dict(:Code=>"en-gb", :Country=>"gb")]),
                         ]
                 ),
             Dict(:DocId=>20,
                  :Links=>Dict(:Backward=>[10, 30],
                               :Forward=>[80],
                              ),
                  :Name=>[Dict(:Url=>"http://C")],
                 ),
            ]

# don't understand what this is supposed to be yet...
# somehow stores current state within deserializing structure
mutable struct Decoder{T}
    data::Vector{T}
    level::Int
end

mutable struct FieldWriter{T}
    replevel::Int
    deflevel::Int
    output::Vector{T}
end


function disassemble(dec::Decoder, W::FieldWriter, r::Integer=0)
    #TODO: how to add current levels to writer?
    ϕs = Set()
    for ϕ ∈ iterfields(dec)
    end
end
