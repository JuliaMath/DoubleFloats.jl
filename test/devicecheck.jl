using KernelAbstractions: CPU

include("gpu32/checks.jl")
check_device(CPU())
