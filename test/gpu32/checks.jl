function check_device(backend)
    @testset "devicecheck on $(typeof(backend))" begin
        report = DoubleFloats.devicecheck(backend)
        @test report.underflow == (operand = :gradual, result = :gradual)
        for name in (:rounding, :fma, :contraction, :eft, :sqrt, :div, :transport, :int64, :tables)
            @test getproperty(report, name) === true
        end
    end
end
