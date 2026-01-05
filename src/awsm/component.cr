require "./component/wit"
require "./component/component_ast"
require "./component/binary/reader"
require "./component/binary/type_decoder"
require "./component/binary/parser"
require "./component/binary/writer"
require "./component/binary/type_encoder"
require "./component/binary/encoder"
require "./component/validator"
require "./component/canonical_abi"
require "./component/instance"
require "./component/linker"

# WebAssembly Component Model implementation for Crystal.
#
# This module implements the [WebAssembly Component Model](https://github.com/WebAssembly/component-model),
# which provides a higher-level abstraction over core WebAssembly modules. The Component Model enables:
#
# - **Interface Types**: Rich type system including records, variants, resources, and more
# - **Composition**: Combining multiple WebAssembly modules and components
# - **Virtualization**: Creating component instances with imports satisfied by other components
# - **Canonical ABI**: Standardized data representation for passing values between components
#
# ## Key Concepts
#
# ### Components vs Modules
#
# A **component** is a higher-level construct that wraps core WebAssembly modules and provides
# a richer interface. Components can:
# - Import and export typed interfaces (not just functions)
# - Contain nested components
# - Define custom types (records, variants, enums, flags, resources)
# - Use the Canonical ABI for value passing
#
# ### WIT (WebAssembly Interface Types)
#
# WIT is a textual format for defining component interfaces. Example:
#
# ```wit
# interface example {
#   record person {
#     name: string,
#     age: u32,
#   }
#
#   greet: func(p: person) -> string;
# }
# ```
#
# See `Awsm::Component::WIT` for parsing and printing WIT files.
#
# ### Binary Format
#
# Components are encoded in a binary format similar to core WebAssembly but with additional
# sections for component-specific features. See `Awsm::Component::Binary` for parsing and encoding.
#
# ### Canonical ABI
#
# The Canonical ABI defines how component values are represented in linear memory and passed
# between components. It handles:
# - **Lifting**: Converting flat core values to rich component values
# - **Lowering**: Converting component values to flat core values
# - String encoding (UTF-8, UTF-16, Compact UTF-16)
# - Memory management (allocation via realloc)
#
# See `Awsm::Component::CanonicalABI` for the implementation.
#
# ## Usage
#
# ```
# # Parse a component binary
# bytes = File.read("component.wasm")
# parser = Awsm::Component::Binary::Parser.new(bytes)
# component = parser.parse
#
# # Validate the component
# validator = Awsm::Component::Validator.new(component)
# if validator.validate
#   puts "Component is valid"
# else
#   puts "Errors: #{validator.errors}"
# end
#
# # Parse WIT file
# wit_source = File.read("example.wit")
# lexer = Awsm::Component::WIT::Lexer.new(wit_source)
# tokens = lexer.tokenize
# parser = Awsm::Component::WIT::Parser.new(tokens)
# document = parser.parse
# ```
module Awsm::Component
end
