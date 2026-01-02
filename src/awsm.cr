# WebAssembly runtime for Crystal
module Awsm
  VERSION = "0.1.0"
end

require "./awsm/errors"
require "./awsm/leb128"
require "./awsm/types"
require "./awsm/binary/reader"
require "./awsm/ast/instruction"
require "./awsm/ast/module"
require "./awsm/binary/instruction_parser"
require "./awsm/binary/section_parser"
require "./awsm/binary/parser"
require "./awsm/validation/context"
require "./awsm/validation/validator"
require "./awsm/runtime/value"
require "./awsm/runtime/memory"
require "./awsm/runtime/store"
require "./awsm/runtime/stack"
require "./awsm/runtime/executor"
require "./awsm/runtime/linker"
require "./awsm/runtime/instance"
require "./awsm/component/wit"
