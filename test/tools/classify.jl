# julia test/tools/classify.jl FILE
#
# FILE is the output of test/golden/diff.jl. Counts the differing inputs by
# kind and prints, for the kinds that change a finite value or a class, the
# number per subject and two examples of each.
kind(a, b) = begin
    nonfinite(t) = occursin("Inf", t) || occursin("NaN", t)
    occursin("NaN", a) && !occursin("NaN", b) ? "NaN to a value" :
    nonfinite(a) && nonfinite(b) ? "stored form of a non-finite value" :
    replace(a, "-0.0" => "0.0") == replace(b, "-0.0" => "0.0") ? "sign of zero" :
    nonfinite(a) != nonfinite(b) ? "class change" : "finite value"
end

lines = readlines(ARGS[1])
counts = Dict{String,Int}()
persubject = Dict{String,Int}()
examples = String[]
subject = ""
i = 1
while i <= length(lines)
    line = lines[i]
    if occursin(r"^\S+/Double\d+$", line)
        global subject = line
    elseif startswith(line, "  input ") && i + 2 <= length(lines) && occursin("A: ", lines[i+1]) && occursin("B: ", lines[i+2])
        a = split(lines[i+1], "A: "; limit = 2)[2]
        b = split(lines[i+2], "B: "; limit = 2)[2]
        k = kind(a, b)
        counts[k] = get(counts, k, 0) + 1
        if k in ("finite value", "class change")
            n = persubject[subject] = get(persubject, subject, 0) + 1
            n <= 2 && push!(examples, string(k, "  ", subject, "  ", first(strip(line), 100), "\n      was ", first(a, 70), "\n      is  ", first(b, 70)))
        end
        global i += 2
    end
    global i += 1
end
for (k, n) in sort!(collect(counts); by = last, rev = true)
    println(rpad(n, 8), k)
end
isempty(persubject) || println("\nfinite values and classes, by subject: ", join(("$s $n" for (s, n) in sort!(collect(persubject))), ", "))
foreach(println, examples)
