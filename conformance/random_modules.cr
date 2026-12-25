require "awsm-ast/conformance/driver"
require "./generators/dense"

# Writes random modules that export functions to call. awsm-opt uses these as well.
class RandomModules
  def initialize(@tools : String)
  end

  # Writes module *number* and returns its path. Those with odd numbers come from
  # `Generators::Dense`, and the others from `wasm-tools smith`, with features chosen by
  # chance.
  def write(directory : String, number : Int32) : String
    path = File.join(directory, "#{number}.wasm")
    if number.odd?
      Driver.run!(@tools, ["parse", "-", "-o", path], input: Generators::Dense.module(number))
      return path
    end
    random = Random.new(number.to_u64)
    options = {
      "max-imports" => 0, "export-everything" => true, "canonicalize-nans" => true, "gc-enabled" => random.rand < 0.6,
      "exceptions-enabled" => random.rand < 0.5, "tail-call-enabled" => random.rand < 0.6, "simd-enabled" => random.rand < 0.6,
      "memory64-enabled" => random.rand < 0.3, "allow-start-export" => random.rand < 0.2, "disallow-traps" => random.rand < 0.4,
      "reference-types-enabled" => true, "bulk-memory-enabled" => true, "multi-value-enabled" => true, "extended-const-enabled" => true,
      "relaxed-simd-enabled" => false, "threads-enabled" => random.rand < 0.4, "wide-arithmetic-enabled" => false,
      "custom-page-sizes-enabled" => false, "generate-custom-sections" => false, "min-funcs" => 3, "max-memories" => 3, "max-tables" => 3,
      "max-memory32-bytes" => 2_000_000, "max-memory64-bytes" => 2_000_000, "max-table-elements" => 1000,
      "max-instructions" => {50, 300, 1000}.sample(random),
    }
    Driver.run!(@tools, ["smith", "--ensure-termination", "-o", path] + options.map { |name, value| "--#{name}=#{value}" },
      input: random.random_bytes({500, 3000, 12000}.sample(random)))
    path
  end
end
