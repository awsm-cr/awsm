# Lists what a module imports, exports and defines.

require "../src/awsm"

path = ARGV[0]? || File.join(__DIR__, "preview1/hello.wasm")
mod = Awsm::Engine.new.load_file(path).module

puts "Types:"
mod.types.each_with_index { |type, index| puts "  #{index}: #{type}" }

puts "Imports:"
mod.imports.each { |import| puts "  #{import.module_name}.#{import.name} (#{import.kind})" }

puts "Exports:"
mod.exports.each { |export| puts "  #{export.name} (#{export.kind.to_wat})" }

puts "Functions:"
mod.functions.each_with_index { |function, index| puts "  #{index}: #{function.body.size} instructions" }
