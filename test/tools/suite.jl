# julia --project=ENV test/tools/suite.jl
#
# The whole suite. Exits with status 1 if it fails.
using Pkg
ok = try
    Pkg.test("DoubleFloats")
    true
catch err
    showerror(stderr, err)
    println(stderr)
    false
end
exit(ok ? 0 : 1)
