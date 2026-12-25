# Prints the module that a generator makes for a seed: `generate dense|bounds|unwinding SEED`.
require "./generators/*"

seed = ARGV[1]?.try(&.to_i64?) || 0_i64
case ARGV[0]?
when "dense"     then puts Generators::Dense.module(seed)
when "bounds"    then puts Generators::Bounds.module(seed)
when "unwinding" then puts Generators::Unwinding.module(seed)
else                  abort "Usage: generate dense|bounds|unwinding SEED"
end
