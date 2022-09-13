using DataStructures, Infiltrator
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


#FUCK: serialization was taking way more effort than it was worth, just do deserialization
