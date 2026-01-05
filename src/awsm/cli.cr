require "option_parser"
require "log"
require "./component"
require "./runtime/store"
require "./runtime/linker"
require "./runtime/instance"
require "./runtime/value"
require "./wasi"
require "./binary/parser"

module Awsm
  # CLI for AWSM - WebAssembly Component Model tools
  class CLI
    Log = ::Log.for(self)

    # Exception for early CLI exit
    class EarlyExit < Exception
      getter code : Int32

      def initialize(@code : Int32)
      end
    end

    @command : String?
    @input_file : String?
    @output_file : String?
    @verbose : Bool
    @wasm_args : Array(String)
    @env_vars : Hash(String, String)
    @preopen_dirs : Array(String)

    def initialize
      @command = nil
      @input_file = nil
      @output_file = nil
      @verbose = false
      @wasm_args = [] of String
      @env_vars = {} of String => String
      @preopen_dirs = [] of String
    end

    # Run the CLI
    # Returns exit code: 0 for success, 1 for error
    def run(args : Array(String)) : Int32
      parse_options(args)

      case @command
      when "run"
        return run_wasm
      when "compile"
        compile_module
      when "disassemble"
        disassemble_module
      when "assemble"
        assemble_module
      when "component-new"
        create_component
      when "parse-wit"
        parse_wit
      when "parse-component"
        parse_component
      when "validate"
        validate_component
      when "inspect"
        inspect_component
      when "version"
        Log.info { "AWSM v#{VERSION}" }
        return 0
      when "help", nil
        print_help
        return 0
      else
        Log.error { "Unknown command: #{@command}" }
        print_help
        return 1
      end

      0
    rescue ex : EarlyExit
      ex.code
    rescue ex : Exception
      Log.error { "Error: #{ex.message}" }
      Log.debug { ex.backtrace.join("\n") }
      1
    end

    # Parse command-line options
    private def parse_options(args : Array(String))
      parser = OptionParser.new do |opts|
        opts.banner = "Usage: awsm [command] [options]"

        opts.on("-i FILE", "--input=FILE", "Input file") do |file|
          @input_file = file
        end

        opts.on("-o FILE", "--output=FILE", "Output file") do |file|
          @output_file = file
        end

        opts.on("--env KEY=VALUE", "Set environment variable (for run command)") do |env|
          if env =~ /^([^=]+)=(.*)$/
            @env_vars[$1] = $2
          else
            Log.error { "Invalid env format. Use KEY=VALUE" }
            raise EarlyExit.new(1)
          end
        end

        opts.on("--dir PATH", "Preopen directory (for run command)") do |path|
          @preopen_dirs << path
        end

        opts.on("-v", "--verbose", "Verbose output") do
          @verbose = true
        end

        opts.on("-h", "--help", "Show this help") do
          print_help
          raise EarlyExit.new(0)
        end

        opts.on("--version", "Show version") do
          Log.info { "AWSM v#{VERSION}" }
          raise EarlyExit.new(0)
        end

        opts.invalid_option do |flag|
          Log.error { "#{flag} is not a valid option." }
          print_help
          raise EarlyExit.new(1)
        end
      end

      # Parse options
      parser.parse(args)

      # Get command from remaining args
      if args.size > 0
        @command = args[0]
        # For 'run' command, capture remaining args for the WASM program
        if @command == "run" && args.size > 1
          @wasm_args = args[1..-1]
        end
      end
    end

    # Print help message
    private def print_help
      Log.info { <<-HELP
      AWSM - WebAssembly Component Model Tools

      Commands:
        run                 Execute a WebAssembly module
        compile             Parse and re-encode a WASM module (validates roundtrip)
        disassemble         Convert WASM binary to WAT text format
        assemble            Convert WAT text to WASM binary format
        component-new       Wrap a core WASM module in a component
        parse-wit           Parse a WIT file and display the AST
        parse-component     Parse a component binary
        validate            Validate a component binary
        inspect             Inspect a component and show its structure
        version             Show version information
        help                Show this help message

      Options:
        -i, --input FILE    Input file path
        -o, --output FILE   Output file path (optional)
            --env KEY=VALUE Set environment variable (run command)
            --dir PATH      Preopen directory (run command)
        -v, --verbose       Verbose output
        -h, --help          Show this help message
            --version       Show version information

      Examples:
        awsm run -i program.wasm arg1 arg2
        awsm run -i program.wasm --env FOO=bar --dir /tmp
        awsm compile -i module.wasm -o module_copy.wasm
        awsm disassemble -i module.wasm -o module.wat
        awsm assemble -i module.wat -o module.wasm
        awsm component-new -i module.wasm -o component.wasm
        awsm parse-wit -i my-interface.wit
        awsm parse-component -i component.wasm
        awsm validate -i component.wasm
        awsm inspect -i component.wasm

      HELP
 }
    end

    # Parse a WIT file
    private def parse_wit
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      Log.debug { "Parsing WIT file: #{input_file}" }

      # Read and parse WIT file
      wit_content = File.read(input_file)
      lexer = Component::WIT::Lexer.new(wit_content)
      tokens = lexer.tokenize

      Log.debug { "Lexed #{tokens.size} tokens" }

      parser = Component::WIT::Parser.new(tokens)
      doc = parser.parse

      Log.info { "Successfully parsed WIT file" }

      # Print document structure
      if pkg = doc.package
        version_str = pkg.version ? "@#{pkg.version}" : ""
        Log.info { "Package: #{pkg.namespace}:#{pkg.name}#{version_str}" }
      end

      Log.info { "Items: #{doc.items.size}" }
      doc.items.each do |item|
        case item
        when Component::WIT::AST::Interface
          Log.info { "  Interface: #{item.name} (#{item.items.size} items)" }
        when Component::WIT::AST::World
          Log.info { "  World: #{item.name} (#{item.items.size} items)" }
        when Component::WIT::AST::UseStatement
          Log.info { "  Use: #{item.path}" }
        end
      end

      # Write output if specified
      if output_file = @output_file
        printer = Component::WIT::Printer.new
        output = printer.print(doc)
        File.write(output_file, output)
        Log.info { "Wrote formatted WIT to: #{output_file}" }
      end
    end

    # Parse a component binary
    private def parse_component
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      Log.debug { "Parsing component binary: #{input_file}" }

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      Log.info { "Successfully parsed component binary" }

      # Print component structure
      Log.info { "Sections:" }
      Log.info { "  Core Modules: #{component.core_modules.size}" }
      Log.info { "  Core Instances: #{component.core_instances.size}" }
      Log.info { "  Core Types: #{component.core_types.size}" }
      Log.info { "  Components: #{component.components.size}" }
      Log.info { "  Instances: #{component.instances.size}" }
      Log.info { "  Aliases: #{component.aliases.size}" }
      Log.info { "  Types: #{component.types.size}" }
      Log.info { "  Canonicals: #{component.canonicals.size}" }
      Log.info { "  Start: #{component.start ? "yes" : "no"}" }
      Log.info { "  Imports: #{component.imports.size}" }
      Log.info { "  Exports: #{component.exports.size}" }
      Log.info { "  Values: #{component.values.size}" }
    end

    # Validate a component binary
    private def validate_component
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      Log.debug { "Validating component: #{input_file}" }

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      # Validate
      validator = Component::Validator.new(component)
      valid = validator.validate

      if valid
        Log.info { "✓ Component is valid" }
      else
        Log.error { "✗ Component has validation errors:" }
        validator.errors.each do |error|
          Log.error { "  - #{error}" }
        end
        raise EarlyExit.new(1)
      end
    end

    # Inspect a component and show detailed structure
    private def inspect_component
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      Log.info { "Inspecting component: #{input_file}" }

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      # Show detailed information
      Log.info { "Component Structure:" }
      Log.info { "=" * 50 }

      # Imports
      unless component.imports.empty?
        Log.info { "Imports (#{component.imports.size}):" }
        component.imports.each do |import|
          Log.info { "  - #{import.name}: #{import.descriptor.class.name.split("::").last}" }
        end
      end

      # Exports
      unless component.exports.empty?
        Log.info { "Exports (#{component.exports.size}):" }
        component.exports.each do |export|
          Log.info { "  - #{export.name}: #{export.descriptor.class.name.split("::").last}" }
        end
      end

      # Types
      unless component.types.empty?
        Log.info { "Types (#{component.types.size}):" }
        component.types.each_with_index do |type, index|
          Log.info { "  [#{index}] #{type.definition.class.name.split("::").last}" }
        end
      end

      # Instances
      unless component.instances.empty?
        Log.info { "Instances (#{component.instances.size}):" }
        component.instances.each_with_index do |instance, index|
          Log.info { "  [#{index}] #{instance.instantiation.class.name.split("::").last}" }
        end
      end

      # Canonicals
      unless component.canonicals.empty?
        Log.info { "Canonical Functions (#{component.canonicals.size}):" }
        component.canonicals.each_with_index do |canonical, index|
          Log.info { "  [#{index}] #{canonical.definition.class.name.split("::").last}" }
        end
      end

      # Validate
      validator = Component::Validator.new(component)
      valid = validator.validate

      Log.info { "Validation: #{valid ? "✓ Valid" : "✗ Invalid"}" }
      unless valid
        Log.info { "Errors:" }
        validator.errors.each do |error|
          Log.info { "  - #{error}" }
        end
      end
    end

    # Compile command: Parse and re-encode a WASM module (validates roundtrip)
    private def compile_module
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      # Default output to same name with _compiled suffix
      output_file = @output_file || input_file.sub(/\.wasm$/, "_compiled.wasm")

      Log.debug { "Compiling: #{input_file}" }

      # Read and parse
      original_bytes = File.read(input_file).to_slice
      Log.debug { "  Parsing binary..." }
      module_ast = Binary::Parser.parse(original_bytes)

      # Re-encode
      Log.debug { "  Re-encoding..." }
      encoded_bytes = Binary::Encoder.encode(module_ast)

      # Verify roundtrip
      if encoded_bytes == original_bytes
        Log.debug { "✓ Roundtrip validation passed (byte-identical)" }
      else
        Log.debug { "⚠ Warning: Re-encoded bytes differ from original" }
        Log.debug { "  Original size: #{original_bytes.size} bytes" }
        Log.debug { "  Encoded size:  #{encoded_bytes.size} bytes" }
      end

      # Write output
      File.write(output_file, encoded_bytes)
      Log.info { "Wrote: #{output_file}" }
      Log.info { "  Size: #{encoded_bytes.size} bytes" }
    end

    # Disassemble command: Convert WASM binary to WAT text
    private def disassemble_module
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      # Default output to .wat extension
      output_file = @output_file || input_file.sub(/\.wasm$/, ".wat")

      Log.debug { "Disassembling: #{input_file}" }

      # Read and parse binary
      bytes = File.read(input_file).to_slice
      Log.debug { "  Parsing binary..." }
      module_ast = Binary::Parser.parse(bytes)

      # Print to WAT
      Log.debug { "  Generating WAT..." }
      wat_text = Text::Printer.print(module_ast)

      # Write output
      File.write(output_file, wat_text)
      Log.info { "Wrote: #{output_file}" }
      Log.info { "  Lines: #{wat_text.lines.size}" }
    end

    # Assemble command: Convert WAT text to WASM binary
    private def assemble_module
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      # Default output to .wasm extension
      output_file = @output_file || input_file.sub(/\.wat$/, ".wasm")

      Log.debug { "Assembling: #{input_file}" }

      # Read and parse WAT
      wat_text = File.read(input_file)
      Log.debug { "  Parsing WAT..." }
      module_ast = Text::Parser.parse(wat_text)

      # Encode to binary
      Log.debug { "  Encoding binary..." }
      wasm_bytes = Binary::Encoder.encode(module_ast)

      # Write output
      File.write(output_file, wasm_bytes)
      Log.info { "Wrote: #{output_file}" }
      Log.info { "  Size: #{wasm_bytes.size} bytes" }
    end

    # Component-new command: Wrap a core WASM module in a component
    private def create_component
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        raise EarlyExit.new(1)
      end

      # Default output to _component.wasm suffix
      output_file = @output_file || input_file.sub(/\.wasm$/, "_component.wasm")

      Log.debug { "Creating component from: #{input_file}" }

      # Read the core module
      core_module_bytes = File.read(input_file).to_slice

      # Create a simple component wrapping the core module
      # This is a minimal component with just the core module embedded
      component = Component::ComponentAST::Component.new

      # Add the core module
      component.core_modules << core_module_bytes

      # Encode the component
      Log.debug { "  Encoding component..." }
      component_bytes = Component::Binary::Encoder.encode(component)

      # Write output
      File.write(output_file, component_bytes)
      Log.info { "Wrote: #{output_file}" }
      Log.info { "  Size: #{component_bytes.size} bytes" }
      Log.info { "  Core module size: #{core_module_bytes.size} bytes" }
    end

    # Run a WASM module
    private def run_wasm : Int32
      unless input_file = @input_file
        Log.error { "Input file required (use -i or --input)" }
        return 1
      end

      unless File.exists?(input_file)
        Log.error { "File not found: #{input_file}" }
        return 1
      end

      Log.debug { "Running WASM module: #{input_file}" }

      # Read WASM file
      bytes = File.read(input_file).to_slice

      # Check magic number to determine if it's a core module or component
      if bytes.size < 4
        Log.error { "Invalid WASM file (too small)" }
        return 1
      end

      # Both core modules and components start with the WASM magic number
      unless bytes[0] == 0x00 && bytes[1] == 0x61 && bytes[2] == 0x73 && bytes[3] == 0x6D
        Log.error { "Invalid WASM magic number" }
        return 1
      end

      # Check if this is a component or core module
      # Core module v1: bytes[4..7] = 0x01 0x00 0x00 0x00 (little-endian u32 version)
      # Component: bytes[4] = layer byte (0x01 or 0x0d), followed by sections
      # We can distinguish by checking if bytes[5..7] are all zeros
      is_core_v1 = bytes.size >= 8 &&
                   bytes[4] == 0x01 &&
                   bytes[5] == 0x00 &&
                   bytes[6] == 0x00 &&
                   bytes[7] == 0x00

      is_component = !is_core_v1 && bytes.size >= 5 && (bytes[4] == 0x01 || bytes[4] == 0x0d)

      if is_component
        Log.debug { "Detected component format" }
        return run_component(bytes)
      else
        Log.debug { "Detected core module format" }
        return run_core_module(bytes)
      end
    end

    # Run a core WASM module with WASI Preview 1
    private def run_core_module(bytes : Bytes) : Int32
      # Create WASI context with args, env, and preopens
      wasi = WASI::Context.new(
        args: @wasm_args.empty? ? nil : @wasm_args,
        env: @env_vars.empty? ? nil : @env_vars,
        preopen_dirs: @preopen_dirs.empty? ? nil : @preopen_dirs
      )

      Log.debug { "WASI context created with:" }
      Log.debug { "  Args: #{@wasm_args.inspect}" } unless @wasm_args.empty?
      Log.debug { "  Env vars: #{@env_vars.size}" } unless @env_vars.empty?
      Log.debug { "  Preopens: #{@preopen_dirs.inspect}" } unless @preopen_dirs.empty?

      # Parse and execute core module
      begin
        ast_module = Binary::Parser.parse(bytes)

        Log.debug { "Parsed core WASM module" }

        # Create store and linker
        store = Runtime::Store.new
        linker = Runtime::Linker.new

        # Register WASI functions
        setup_wasi_imports(linker, wasi, store)

        # Instantiate module
        instance = linker.instantiate(store, ast_module)

        Log.debug { "Module instantiated" }

        # Look for _start export (WASI entry point)
        begin
          Log.debug { "Calling _start function" }
          instance.call("_start", [] of Runtime::Value)
          Log.debug { "Execution completed successfully" }
          return 0
        rescue ex : KeyError
          # No _start, try main
          begin
            Log.debug { "Calling main function" }
            results = instance.call("main", [] of Runtime::Value)
            # If main returns an i32, use it as exit code
            if results.size > 0 && results[0].i32?
              return results[0].as_i32
            end
            return 0
          rescue ex2 : KeyError
            Log.error { "No _start or main export found" }
            return 1
          end
        end
      rescue ex : WASI::CLI::ExitException
        # WASI exit was called
        return ex.code
      rescue ex : Exception
        Log.error { "Error executing WASM module: #{ex.message}" }
        Log.debug { ex.backtrace.join("\n") }
        return 1
      end
    end

    # Run a WASM component with WASI Preview 2
    # Setup WASI Preview 2 imports as host functions
    # This binds the Preview 2 context to the core module
    private def setup_preview2_imports(linker : Runtime::Linker, store : Runtime::Store, wasi : WASI::Preview2::Context)
      # For now, we don't have any Preview 2 imports to bind
      # Core modules inside components don't directly import WASI Preview 2 interfaces
      # Instead, the component layer handles the canonical ABI
      # So for a simple wrapped module with no imports, this is a no-op

      # When we have proper canonical ABI adapters, we'll bind:
      # - Memory allocation functions
      # - Canonical lift/lower functions
      # - Interface method implementations
    end

    private def run_component(bytes : Bytes) : Int32
      # Create WASI Preview 2 context with builder pattern
      wasi = WASI::Preview2::Context.build
        .args(@wasm_args)
        .env(@env_vars.empty? ? {} of String => String : @env_vars)
        .inherit_stdio
        .build

      Log.debug { "WASI Preview 2 context created" }
      Log.debug { "  Args: #{@wasm_args.inspect}" } unless @wasm_args.empty?
      Log.debug { "  Env vars: #{@env_vars.size}" } unless @env_vars.empty?

      begin
        # Parse component
        component = Component::Binary::Parser.new(bytes).parse
        Log.debug { "Parsed component with #{component.core_modules.size} core module(s)" }

        # Extract and run the first core module
        # For simple components, this is just a wrapped core module
        if component.core_modules.empty?
          Log.error { "Component has no core modules to execute" }
          return 1
        end

        core_module_bytes = component.core_modules[0]
        Log.debug { "Extracted core module (#{core_module_bytes.size} bytes)" }

        # Parse the core module
        mod = Binary::Parser.parse(core_module_bytes)
        Log.debug { "Parsed core module" }

        # Create a store and linker
        store = Runtime::Store.new
        linker = Runtime::Linker.new

        # Bind WASI Preview 2 interfaces to the module
        # For now, we'll use a hybrid approach:
        # - If the module has Preview 1 imports (wasi_snapshot_preview1), use Preview 1
        # - If it has Preview 2 imports, bind them to our Preview 2 interfaces

        has_preview1_imports = mod.imports.any? { |imp| imp.module_name == "wasi_snapshot_preview1" }

        if has_preview1_imports
          # Use Preview 1 bindings (backward compatibility)
          Log.debug { "Using WASI Preview 1 bindings for core module" }
          wasi_p1 = WASI::Context.new(@wasm_args, @env_vars, @preopen_dirs)
          setup_wasi_imports(linker, wasi_p1, store)
        else
          # Bind Preview 2 interfaces as host functions
          Log.debug { "Using WASI Preview 2 bindings for core module" }
          setup_preview2_imports(linker, store, wasi)
        end

        # Instantiate the module
        instance = linker.instantiate(store, mod)
        Log.debug { "Module instantiated" }

        # Find and call the entry point
        # Try _start first (WASI), then main, then run
        begin
          Log.debug { "Calling _start function" }
          instance.call("_start", [] of Runtime::Value)
        rescue
          begin
            Log.debug { "Calling main function" }
            instance.call("main", [] of Runtime::Value)
          rescue
            begin
              Log.debug { "Calling run function" }
              instance.call("run", [] of Runtime::Value)
            rescue ex
              Log.error { "No entry point found (_start, main, or run)" }
              return 1
            end
          end
        end

        return 0
      rescue ex : WASI::Preview1::CLI::ExitException
        # WASI exit was called (Preview 2 uses Preview 1's exception for now)
        return ex.code
      rescue ex : Exception
        Log.error { "Error executing component: #{ex.message}" }
        Log.debug { ex.backtrace.join("\n") }
        return 1
      end
    end

    # Setup WASI imports in the linker
    private def setup_wasi_imports(linker : Runtime::Linker, wasi : WASI::Context, store : Runtime::Store)
      # WASI Preview 1 functions (minimal stubs for now)
      # Full WASI implementation will be added in future updates

      # proc_exit: Exit the process (i32) -> ()
      linker.define_func_i32("wasi_snapshot_preview1", "proc_exit") do |code|
        raise WASI::CLI::ExitException.new(code)
      end

      # fd_write: Write to file descriptor (i32, i32, i32, i32) -> i32
      # Reads iovec structures from memory and writes to the specified file descriptor
      fd_write_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_write", fd_write_type) do |args|
        fd = args[0].as_i32
        iovs_ptr = args[1].as_i32
        iovs_len = args[2].as_i32
        nwritten_ptr = args[3].as_i32

        # Get memory from store
        memory = store.memory(0_u32)
        total_written = 0_u32

        # Read each iovec and write data
        iovs_len.times do |i|
          # Each iovec is 8 bytes: buf_ptr (4 bytes) + buf_len (4 bytes)
          iov_offset = iovs_ptr + (i * 8)

          # Read buf_ptr (u32 little-endian)
          buf_ptr_bytes = Bytes.new(4)
          memory.read(iov_offset.to_u32, buf_ptr_bytes)
          buf_ptr = IO::ByteFormat::LittleEndian.decode(UInt32, buf_ptr_bytes)

          # Read buf_len (u32 little-endian)
          buf_len_bytes = Bytes.new(4)
          memory.read((iov_offset + 4).to_u32, buf_len_bytes)
          buf_len = IO::ByteFormat::LittleEndian.decode(UInt32, buf_len_bytes)

          # Read the actual data
          data = Bytes.new(buf_len)
          memory.read(buf_ptr, data)

          # Write to appropriate file descriptor using WASI context
          bytes_written = case fd
                          when 1 # stdout
                            wasi.write_stdout(data)
                          when 2 # stderr
                            wasi.write_stderr(data)
                          else
                            0 # Unsupported fd
                          end

          total_written += bytes_written.to_u32
        end

        # Write total bytes written to nwritten_ptr
        nwritten_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(total_written, nwritten_bytes)
        memory.write(nwritten_ptr.to_u32, nwritten_bytes)

        [Runtime::Value.i32(0)] # Success (WASI errno 0)
      end

      # args_sizes_get: Get argument count and total size (i32, i32) -> i32
      args_sizes_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "args_sizes_get", args_sizes_type) do |args|
        argc_ptr = args[0].as_i32
        argv_buf_size_ptr = args[1].as_i32

        # Get memory from store
        memory = store.memory(0_u32)

        # Get arguments from WASI context
        arguments = wasi.get_arguments

        # Write argument count
        argc_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(arguments.size.to_u32, argc_bytes)
        memory.write(argc_ptr.to_u32, argc_bytes)

        # Calculate total buffer size needed (each arg + null terminator)
        total_size = arguments.sum { |arg| arg.bytesize + 1 }

        # Write buffer size
        buf_size_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(total_size.to_u32, buf_size_bytes)
        memory.write(argv_buf_size_ptr.to_u32, buf_size_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # args_get: Get arguments (i32, i32) -> i32
      args_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "args_get", args_get_type) do |args|
        argv_ptr = args[0].as_i32
        argv_buf_ptr = args[1].as_i32

        # Get memory from store
        memory = store.memory(0_u32)

        # Get arguments from WASI context
        arguments = wasi.get_arguments

        current_buf_offset = argv_buf_ptr.to_u32

        arguments.each_with_index do |arg, i|
          # Write pointer to string in argv array
          ptr_bytes = Bytes.new(4)
          IO::ByteFormat::LittleEndian.encode(current_buf_offset, ptr_bytes)
          memory.write((argv_ptr + i * 4).to_u32, ptr_bytes)

          # Write string data (with null terminator)
          arg_bytes = arg.to_slice
          memory.write(current_buf_offset, arg_bytes)
          memory.write(current_buf_offset + arg_bytes.size, Bytes[0]) # null terminator

          current_buf_offset += arg_bytes.size + 1
        end

        [Runtime::Value.i32(0)] # Success
      end

      # environ_sizes_get: Get environment variable count and total size (i32, i32) -> i32
      environ_sizes_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "environ_sizes_get", environ_sizes_type) do |args|
        environc_ptr = args[0].as_i32
        environ_buf_size_ptr = args[1].as_i32

        # Get memory from store
        memory = store.memory(0_u32)

        # Get environment variables from WASI context
        env_vars = wasi.get_environment

        # Write environment variable count
        environc_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(env_vars.size.to_u32, environc_bytes)
        memory.write(environc_ptr.to_u32, environc_bytes)

        # Calculate total buffer size needed (each var + null terminator)
        total_size = env_vars.sum { |var| var.bytesize + 1 }

        # Write buffer size
        buf_size_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(total_size.to_u32, buf_size_bytes)
        memory.write(environ_buf_size_ptr.to_u32, buf_size_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # environ_get: Get environment variables (i32, i32) -> i32
      environ_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "environ_get", environ_get_type) do |args|
        environ_ptr = args[0].as_i32
        environ_buf_ptr = args[1].as_i32

        # Get memory from store
        memory = store.memory(0_u32)

        # Get environment variables from WASI context
        env_vars = wasi.get_environment

        current_buf_offset = environ_buf_ptr.to_u32

        env_vars.each_with_index do |var, i|
          # Write pointer to string in environ array
          ptr_bytes = Bytes.new(4)
          IO::ByteFormat::LittleEndian.encode(current_buf_offset, ptr_bytes)
          memory.write((environ_ptr + i * 4).to_u32, ptr_bytes)

          # Write string data (with null terminator)
          var_bytes = var.to_slice
          memory.write(current_buf_offset, var_bytes)
          memory.write(current_buf_offset + var_bytes.size, Bytes[0]) # null terminator

          current_buf_offset += var_bytes.size + 1
        end

        [Runtime::Value.i32(0)] # Success
      end

      # clock_res_get: Get clock resolution (i32, i32) -> i32
      clock_res_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "clock_res_get", clock_res_get_type) do |args|
        clock_id = args[0].as_i32
        resolution_ptr = args[1].as_i32

        memory = store.memory(0_u32)

        # Resolution in nanoseconds
        # For all clocks, we use nanosecond resolution
        resolution = 1_u64 # 1 nanosecond

        # Write resolution (u64 little-endian)
        resolution_bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(resolution, resolution_bytes)
        memory.write(resolution_ptr.to_u32, resolution_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # clock_time_get: Get current time (i32, i64, i32) -> i32
      clock_time_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I64, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "clock_time_get", clock_time_get_type) do |args|
        clock_id = args[0].as_i32
        precision = args[1].as_i64
        time_ptr = args[2].as_i32

        memory = store.memory(0_u32)

        # Get current time in nanoseconds
        time_ns = case clock_id
                  when 0 # REALTIME
                    Time.utc.to_unix_ns.to_u64
                  when 1 # MONOTONIC
                    Time.monotonic.total_nanoseconds.to_u64
                  else
                    Time.utc.to_unix_ns.to_u64
                  end

        # Write time (u64 little-endian)
        time_bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(time_ns, time_bytes)
        memory.write(time_ptr.to_u32, time_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # random_get: Get random bytes (i32, i32) -> i32
      random_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "random_get", random_get_type) do |args|
        buf_ptr = args[0].as_i32
        buf_len = args[1].as_i32

        memory = store.memory(0_u32)

        # Generate random bytes
        random_bytes = Random::Secure.random_bytes(buf_len)
        memory.write(buf_ptr.to_u32, random_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # sched_yield: Yield execution () -> i32
      linker.define_func_i32("wasi_snapshot_preview1", "sched_yield") do
        Fiber.yield
        0 # Success
      end

      # fd_close: Close file descriptor (i32) -> i32
      linker.define_func_i32_i32("wasi_snapshot_preview1", "fd_close") do |fd|
        result = wasi.close_fd(fd.to_u32)
        result.ok? ? 0 : result.unwrap_err.value.to_i32
      end

      # fd_read: Read from file descriptor (i32, i32, i32, i32) -> i32
      fd_read_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_read", fd_read_type) do |args|
        fd = args[0].as_i32
        iovs_ptr = args[1].as_i32
        iovs_len = args[2].as_i32
        nread_ptr = args[3].as_i32

        memory = store.memory(0_u32)
        total_read = 0_u32
        error_code = nil

        # Read each iovec
        iovs_len.times do |i|
          iov_offset = iovs_ptr + (i * 8)

          # Read buf_ptr
          buf_ptr_bytes = Bytes.new(4)
          memory.read(iov_offset.to_u32, buf_ptr_bytes)
          buf_ptr = IO::ByteFormat::LittleEndian.decode(UInt32, buf_ptr_bytes)

          # Read buf_len
          buf_len_bytes = Bytes.new(4)
          memory.read((iov_offset + 4).to_u32, buf_len_bytes)
          buf_len = IO::ByteFormat::LittleEndian.decode(UInt32, buf_len_bytes)

          # Read from file descriptor
          result = wasi.file_read(fd.to_u32, buf_len.to_u64)
          if result.err?
            error_code = result.unwrap_err.value.to_i32
            break
          end

          data = result.unwrap
          memory.write(buf_ptr, data)
          total_read += data.size.to_u32
        end

        # Return error if one occurred
        next [Runtime::Value.i32(error_code)] if error_code

        # Write total bytes read
        nread_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(total_read, nread_bytes)
        memory.write(nread_ptr.to_u32, nread_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_seek: Reposition file offset (i32, i64, i32, i32) -> i32
      fd_seek_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I64, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_seek", fd_seek_type) do |args|
        fd = args[0].as_i32
        offset = args[1].as_i64
        whence_int = args[2].as_i32
        newoffset_ptr = args[3].as_i32

        memory = store.memory(0_u32)

        # Convert WASI whence to Crystal IO::Seek
        whence = case whence_int
                 when 0 then ::IO::Seek::Set
                 when 1 then ::IO::Seek::Current
                 when 2 then ::IO::Seek::End
                 else        ::IO::Seek::Set
                 end

        result = wasi.file_seek(fd.to_u32, offset, whence)
        next [Runtime::Value.i32(result.unwrap_err.value.to_i32)] if result.err?

        new_offset = result.unwrap

        # Write new offset (u64 little-endian)
        offset_bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(new_offset, offset_bytes)
        memory.write(newoffset_ptr.to_u32, offset_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_tell: Get current file position (i32, i32) -> i32
      fd_tell_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_tell", fd_tell_type) do |args|
        fd = args[0].as_i32
        offset_ptr = args[1].as_i32

        memory = store.memory(0_u32)

        result = wasi.file_tell(fd.to_u32)
        next [Runtime::Value.i32(result.unwrap_err.value.to_i32)] if result.err?

        offset = result.unwrap

        # Write offset (u64 little-endian)
        offset_bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(offset, offset_bytes)
        memory.write(offset_ptr.to_u32, offset_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_filestat_get: Get file stats (i32, i32) -> i32
      fd_filestat_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_filestat_get", fd_filestat_get_type) do |args|
        fd = args[0].as_i32
        buf_ptr = args[1].as_i32

        memory = store.memory(0_u32)

        result = wasi.file_stat(fd.to_u32)
        next [Runtime::Value.i32(result.unwrap_err.value.to_i32)] if result.err?

        stat = result.unwrap

        # Write filestat structure (64 bytes in WASI)
        # dev (u64), ino (u64), filetype (u8), padding (7 bytes), nlink (u64), size (u64), atim (u64), mtim (u64), ctim (u64)
        offset = buf_ptr.to_u32

        # dev
        bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(stat.dev, bytes)
        memory.write(offset, bytes)
        offset += 8

        # ino
        IO::ByteFormat::LittleEndian.encode(stat.ino, bytes)
        memory.write(offset, bytes)
        offset += 8

        # filetype (u8) + 7 bytes padding
        memory.write(offset, Bytes[stat.file_type.value, 0, 0, 0, 0, 0, 0, 0])
        offset += 8

        # nlink
        IO::ByteFormat::LittleEndian.encode(stat.nlink, bytes)
        memory.write(offset, bytes)
        offset += 8

        # size
        IO::ByteFormat::LittleEndian.encode(stat.size, bytes)
        memory.write(offset, bytes)
        offset += 8

        # atim
        IO::ByteFormat::LittleEndian.encode(stat.atim, bytes)
        memory.write(offset, bytes)
        offset += 8

        # mtim
        IO::ByteFormat::LittleEndian.encode(stat.mtim, bytes)
        memory.write(offset, bytes)
        offset += 8

        # ctim
        IO::ByteFormat::LittleEndian.encode(stat.ctim, bytes)
        memory.write(offset, bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_fdstat_get: Get file descriptor stats (i32, i32) -> i32
      fd_fdstat_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_fdstat_get", fd_fdstat_get_type) do |args|
        fd = args[0].as_i32
        buf_ptr = args[1].as_i32

        memory = store.memory(0_u32)

        # Get file descriptor from filesystem table
        fd_obj = wasi.filesystem.get(fd.to_u32)
        unless fd_obj
          next [Runtime::Value.i32(WASI::Errno::BadF.value.to_i32)]
        end

        # Write fdstat structure (24 bytes)
        offset = buf_ptr.to_u32

        # fs_filetype (u8)
        memory.write(offset, Bytes[fd_obj.descriptor_type.value])
        offset += 1

        # fs_flags (u16) - little endian
        flags_bytes = Bytes.new(2)
        IO::ByteFormat::LittleEndian.encode(fd_obj.flags.value.to_u16, flags_bytes)
        memory.write(offset, flags_bytes)
        offset += 2

        # padding (5 bytes)
        memory.write(offset, Bytes[0, 0, 0, 0, 0])
        offset += 5

        # fs_rights_base (u64) - all rights for now
        rights_bytes = Bytes.new(8)
        IO::ByteFormat::LittleEndian.encode(UInt64::MAX, rights_bytes)
        memory.write(offset, rights_bytes)
        offset += 8

        # fs_rights_inheriting (u64)
        IO::ByteFormat::LittleEndian.encode(UInt64::MAX, rights_bytes)
        memory.write(offset, rights_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_prestat_get: Get preopen info (i32, i32) -> i32
      fd_prestat_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_prestat_get", fd_prestat_get_type) do |args|
        fd = args[0].as_i32
        buf_ptr = args[1].as_i32

        memory = store.memory(0_u32)

        # Find matching preopen
        preopen = wasi.preopens.find { |p| p.descriptor == fd.to_u32 }
        unless preopen
          next [Runtime::Value.i32(WASI::Errno::BadF.value.to_i32)]
        end

        # Write prestat structure (8 bytes)
        # tag (u8): 0 for dir
        memory.write(buf_ptr.to_u32, Bytes[0, 0, 0, 0]) # tag + padding

        # pr_name_len (u32)
        len_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(preopen.path.bytesize.to_u32, len_bytes)
        memory.write(buf_ptr.to_u32 + 4, len_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # fd_prestat_dir_name: Get preopen directory name (i32, i32, i32) -> i32
      fd_prestat_dir_name_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "fd_prestat_dir_name", fd_prestat_dir_name_type) do |args|
        fd = args[0].as_i32
        path_ptr = args[1].as_i32
        path_len = args[2].as_i32

        memory = store.memory(0_u32)

        # Find matching preopen
        preopen = wasi.preopens.find { |p| p.descriptor == fd.to_u32 }
        unless preopen
          next [Runtime::Value.i32(WASI::Errno::BadF.value.to_i32)]
        end

        # Write path (no null terminator for WASI)
        path_bytes = preopen.path.to_slice
        max_len = [path_bytes.size, path_len].min
        memory.write(path_ptr.to_u32, path_bytes[0, max_len])

        [Runtime::Value.i32(0)] # Success
      end

      # path_open: Open file by path - simplified version (i32, i32, i32, i32, i32, i64, i64, i32, i32) -> i32
      path_open_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32,
                 Types::ValueType::I32, Types::ValueType::I64, Types::ValueType::I64, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_open", path_open_type) do |args|
        dirfd = args[0].as_i32
        dirflags = args[1].as_i32
        path_ptr = args[2].as_i32
        path_len = args[3].as_i32
        oflags = args[4].as_i32
        fs_rights_base = args[5].as_i64
        fs_rights_inheriting = args[6].as_i64
        fdflags = args[7].as_i32
        fd_ptr = args[8].as_i32

        memory = store.memory(0_u32)

        # Read path
        path_bytes = Bytes.new(path_len)
        memory.read(path_ptr.to_u32, path_bytes)
        path = String.new(path_bytes)

        # Convert WASI oflags to OpenFlags
        open_flags = WASI::Filesystem::OpenFlags::None
        open_flags |= WASI::Filesystem::OpenFlags::Create if (oflags & 0x01) != 0
        open_flags |= WASI::Filesystem::OpenFlags::Directory if (oflags & 0x02) != 0
        open_flags |= WASI::Filesystem::OpenFlags::Exclusive if (oflags & 0x04) != 0
        open_flags |= WASI::Filesystem::OpenFlags::Truncate if (oflags & 0x08) != 0

        result = wasi.open_file(path, open_flags)
        next [Runtime::Value.i32(result.unwrap_err.value.to_i32)] if result.err?

        fd = result.unwrap

        # Write fd
        fd_bytes = Bytes.new(4)
        IO::ByteFormat::LittleEndian.encode(fd, fd_bytes)
        memory.write(fd_ptr.to_u32, fd_bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # path_filestat_get: Get file stats by path (i32, i32, i32, i32, i32) -> i32
      path_filestat_get_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_filestat_get", path_filestat_get_type) do |args|
        dirfd = args[0].as_i32
        flags = args[1].as_i32
        path_ptr = args[2].as_i32
        path_len = args[3].as_i32
        buf_ptr = args[4].as_i32

        memory = store.memory(0_u32)

        # Read path
        path_bytes = Bytes.new(path_len)
        memory.read(path_ptr.to_u32, path_bytes)
        path = String.new(path_bytes)

        result = wasi.path_filestat_get(path)
        next [Runtime::Value.i32(result.unwrap_err.value.to_i32)] if result.err?

        stat = result.unwrap

        # Write filestat (same as fd_filestat_get)
        offset = buf_ptr.to_u32
        bytes = Bytes.new(8)

        IO::ByteFormat::LittleEndian.encode(stat.dev, bytes)
        memory.write(offset, bytes)
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.ino, bytes)
        memory.write(offset, bytes)
        offset += 8

        memory.write(offset, Bytes[stat.file_type.value, 0, 0, 0, 0, 0, 0, 0])
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.nlink, bytes)
        memory.write(offset, bytes)
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.size, bytes)
        memory.write(offset, bytes)
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.atim, bytes)
        memory.write(offset, bytes)
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.mtim, bytes)
        memory.write(offset, bytes)
        offset += 8

        IO::ByteFormat::LittleEndian.encode(stat.ctim, bytes)
        memory.write(offset, bytes)

        [Runtime::Value.i32(0)] # Success
      end

      # path_create_directory: Create directory (i32, i32, i32) -> i32
      path_create_directory_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_create_directory", path_create_directory_type) do |args|
        dirfd = args[0].as_i32
        path_ptr = args[1].as_i32
        path_len = args[2].as_i32

        memory = store.memory(0_u32)

        # Read path
        path_bytes = Bytes.new(path_len)
        memory.read(path_ptr.to_u32, path_bytes)
        path = String.new(path_bytes)

        result = wasi.path_create_directory(path)
        result.ok? ? [Runtime::Value.i32(0)] : [Runtime::Value.i32(result.unwrap_err.value.to_i32)]
      end

      # path_remove_directory: Remove directory (i32, i32, i32) -> i32
      path_remove_directory_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_remove_directory", path_remove_directory_type) do |args|
        dirfd = args[0].as_i32
        path_ptr = args[1].as_i32
        path_len = args[2].as_i32

        memory = store.memory(0_u32)

        # Read path
        path_bytes = Bytes.new(path_len)
        memory.read(path_ptr.to_u32, path_bytes)
        path = String.new(path_bytes)

        result = wasi.path_remove_directory(path)
        result.ok? ? [Runtime::Value.i32(0)] : [Runtime::Value.i32(result.unwrap_err.value.to_i32)]
      end

      # path_unlink_file: Delete file (i32, i32, i32) -> i32
      path_unlink_file_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_unlink_file", path_unlink_file_type) do |args|
        dirfd = args[0].as_i32
        path_ptr = args[1].as_i32
        path_len = args[2].as_i32

        memory = store.memory(0_u32)

        # Read path
        path_bytes = Bytes.new(path_len)
        memory.read(path_ptr.to_u32, path_bytes)
        path = String.new(path_bytes)

        result = wasi.path_unlink_file(path)
        result.ok? ? [Runtime::Value.i32(0)] : [Runtime::Value.i32(result.unwrap_err.value.to_i32)]
      end

      # path_rename: Rename file or directory (i32, i32, i32, i32, i32, i32) -> i32
      path_rename_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32,
                 Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "path_rename", path_rename_type) do |args|
        old_dirfd = args[0].as_i32
        old_path_ptr = args[1].as_i32
        old_path_len = args[2].as_i32
        new_dirfd = args[3].as_i32
        new_path_ptr = args[4].as_i32
        new_path_len = args[5].as_i32

        memory = store.memory(0_u32)

        # Read old path
        old_path_bytes = Bytes.new(old_path_len)
        memory.read(old_path_ptr.to_u32, old_path_bytes)
        old_path = String.new(old_path_bytes)

        # Read new path
        new_path_bytes = Bytes.new(new_path_len)
        memory.read(new_path_ptr.to_u32, new_path_bytes)
        new_path = String.new(new_path_bytes)

        result = wasi.path_rename(old_path, new_path)
        result.ok? ? [Runtime::Value.i32(0)] : [Runtime::Value.i32(result.unwrap_err.value.to_i32)]
      end

      # sock_accept: Accept a connection (i32, i32, i32, i32) -> i32
      # Note: Socket support in Preview 1 requires file descriptor refactoring.
      # Use Preview 2 wasi:sockets interfaces for full socket support.
      sock_accept_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "sock_accept", sock_accept_type) do |args|
        # Return ENOSYS (52) - function not supported
        # Full socket support available via WASI Preview 2 interfaces
        [Runtime::Value.i32(52)]
      end

      # sock_recv: Receive from socket (i32, i32, i32, i32, i32, i32) -> i32
      sock_recv_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "sock_recv", sock_recv_type) do |args|
        # Return ENOSYS (52) - function not supported
        [Runtime::Value.i32(52)]
      end

      # sock_send: Send to socket (i32, i32, i32, i32, i32) -> i32
      sock_send_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "sock_send", sock_send_type) do |args|
        # Return ENOSYS (52) - function not supported
        [Runtime::Value.i32(52)]
      end

      # sock_shutdown: Shutdown socket (i32, i32) -> i32
      sock_shutdown_type = Types::FuncType.new(
        params: [Types::ValueType::I32, Types::ValueType::I32],
        results: [Types::ValueType::I32]
      )
      linker.define_function("wasi_snapshot_preview1", "sock_shutdown", sock_shutdown_type) do |args|
        # Return ENOSYS (52) - function not supported
        [Runtime::Value.i32(52)]
      end
    end
  end
end
