

show_nbytes(io::IO, n::Integer) = print(io, "(", n, " bytes)") 

function show_schema_row(io::IO, n::Integer, name, type)
    print(io, "\t$n. ")
    printstyled(io, "\"", string(name), "\"", color=:yellow)
    print(io, ": ")
    printstyled(io, string(type), color=:cyan)
    print(io, "\n")
end

function Base.show(io::IO, t::ParquetTable)
    printstyled(io, "≔ ", color=:blue)
    print(io, typeof(t), " ")
    show_nbytes(io, length(t))
    isnrowsknown(t) && printstyled(io, " (", nrow(t), " rows)", color=:green)
    print(io, "\n")
    sch = Tables.schema(t)
    if isempty(sch.names)
        printstyled(io, "\t[no columns]\n", color=:red)
    else
        foreach(tpl -> show_schema_row(io, tpl...), zip(1:length(sch.names), sch.names, sch.types))
    end
end

function Base.show(io::IO, c::ColumnChunk)
    printstyled(io, "⫶ ", color=:blue)
    print(io, typeof(c), " ")
    show_nbytes(io, length(c))
    printstyled(io, " (", nvalues(c), " rows)", color=:green)
    print(io, "\n\t")
    if isempty(c.pages)
        printstyled(io, "[pages not loaded]")
    else
        printstyled(io, "[$(length(c.pages)) pages]", color=:magenta)
        isdictencoded(c) && print(io, "  (dict encoded)")
    end
    print(io, "\n")
end
