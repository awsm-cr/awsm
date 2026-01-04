require "option_parser"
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
        puts "AWSM v#{VERSION}"
        return 0
      when "help", nil
        print_help
        return 0
      else
        STDERR.puts "Unknown command: #{@command}"
        print_help
        return 1
      end

      0
    rescue ex : EarlyExit
      ex.code
    rescue ex : Exception
      STDERR.puts "Error: #{ex.message}"
      STDERR.puts ex.backtrace.join("\n") if @verbose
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
            STDERR.puts "ERROR: Invalid env format. Use KEY=VALUE"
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
          puts "AWSM v#{VERSION}"
          raise EarlyExit.new(0)
        end

        opts.invalid_option do |flag|
          STDERR.puts "ERROR: #{flag} is not a valid option."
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
      puts <<-HELP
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
    end

    # Parse a WIT file
    private def parse_wit
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      puts "Parsing WIT file: #{input_file}" if @verbose

      # Read and parse WIT file
      wit_content = File.read(input_file)
      lexer = Component::WIT::Lexer.new(wit_content)
      tokens = lexer.tokenize

      puts "Lexed #{tokens.size} tokens" if @verbose

      parser = Component::WIT::Parser.new(tokens)
      doc = parser.parse

      puts "Successfully parsed WIT file"
      puts

      # Print document structure
      if pkg = doc.package
        version_str = pkg.version ? "@#{pkg.version}" : ""
        puts "Package: #{pkg.namespace}:#{pkg.name}#{version_str}"
        puts
      end

      puts "Items: #{doc.items.size}"
      doc.items.each do |item|
        case item
        when Component::WIT::AST::Interface
          puts "  Interface: #{item.name} (#{item.items.size} items)"
        when Component::WIT::AST::World
          puts "  World: #{item.name} (#{item.items.size} items)"
        when Component::WIT::AST::UseStatement
          puts "  Use: #{item.path}"
        end
      end

      # Write output if specified
      if output_file = @output_file
        printer = Component::WIT::Printer.new
        output = printer.print(doc)
        File.write(output_file, output)
        puts "\nWrote formatted WIT to: #{output_file}"
      end
    end

    # Parse a component binary
    private def parse_component
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      puts "Parsing component binary: #{input_file}" if @verbose

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      puts "Successfully parsed component binary"
      puts

      # Print component structure
      puts "Sections:"
      puts "  Core Modules: #{component.core_modules.size}"
      puts "  Core Instances: #{component.core_instances.size}"
      puts "  Core Types: #{component.core_types.size}"
      puts "  Components: #{component.components.size}"
      puts "  Instances: #{component.instances.size}"
      puts "  Aliases: #{component.aliases.size}"
      puts "  Types: #{component.types.size}"
      puts "  Canonicals: #{component.canonicals.size}"
      puts "  Start: #{component.start ? "yes" : "no"}"
      puts "  Imports: #{component.imports.size}"
      puts "  Exports: #{component.exports.size}"
      puts "  Values: #{component.values.size}"
    end

    # Validate a component binary
    private def validate_component
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      puts "Validating component: #{input_file}" if @verbose

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      # Validate
      validator = Component::Validator.new(component)
      valid = validator.validate

      if valid
        puts "✓ Component is valid"
      else
        puts "✗ Component has validation errors:"
        validator.errors.each do |error|
          puts "  - #{error}"
        end
        raise EarlyExit.new(1)
      end
    end

    # Inspect a component and show detailed structure
    private def inspect_component
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      puts "Inspecting component: #{input_file}"
      puts

      # Read and parse component
      bytes = File.read(input_file).to_slice
      parser = Component::Binary::Parser.new(bytes)
      component = parser.parse

      # Show detailed information
      puts "Component Structure:"
      puts "=" * 50
      puts

      # Imports
      unless component.imports.empty?
        puts "Imports (#{component.imports.size}):"
        component.imports.each do |import|
          puts "  - #{import.name}: #{import.descriptor.class.name.split("::").last}"
        end
        puts
      end

      # Exports
      unless component.exports.empty?
        puts "Exports (#{component.exports.size}):"
        component.exports.each do |export|
          puts "  - #{export.name}: #{export.descriptor.class.name.split("::").last}"
        end
        puts
      end

      # Types
      unless component.types.empty?
        puts "Types (#{component.types.size}):"
        component.types.each_with_index do |type, index|
          puts "  [#{index}] #{type.definition.class.name.split("::").last}"
        end
        puts
      end

      # Instances
      unless component.instances.empty?
        puts "Instances (#{component.instances.size}):"
        component.instances.each_with_index do |instance, index|
          puts "  [#{index}] #{instance.instantiation.class.name.split("::").last}"
        end
        puts
      end

      # Canonicals
      unless component.canonicals.empty?
        puts "Canonical Functions (#{component.canonicals.size}):"
        component.canonicals.each_with_index do |canonical, index|
          puts "  [#{index}] #{canonical.definition.class.name.split("::").last}"
        end
        puts
      end

      # Validate
      validator = Component::Validator.new(component)
      valid = validator.validate

      puts "Validation: #{valid ? "✓ Valid" : "✗ Invalid"}"
      unless valid
        puts "Errors:"
        validator.errors.each do |error|
          puts "  - #{error}"
        end
      end
    end

    # Compile command: Parse and re-encode a WASM module (validates roundtrip)
    private def compile_module
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      # Default output to same name with _compiled suffix
      output_file = @output_file || input_file.sub(/\.wasm$/, "_compiled.wasm")

      puts "Compiling: #{input_file}" if @verbose

      # Read and parse
      original_bytes = File.read(input_file).to_slice
      puts "  Parsing binary..." if @verbose
      module_ast = Binary::Parser.parse(original_bytes)

      # Re-encode
      puts "  Re-encoding..." if @verbose
      encoded_bytes = Binary::Encoder.encode(module_ast)

      # Verify roundtrip
      if encoded_bytes == original_bytes
        puts "✓ Roundtrip validation passed (byte-identical)" if @verbose
      else
        puts "⚠ Warning: Re-encoded bytes differ from original" if @verbose
        puts "  Original size: #{original_bytes.size} bytes" if @verbose
        puts "  Encoded size:  #{encoded_bytes.size} bytes" if @verbose
      end

      # Write output
      File.write(output_file, encoded_bytes)
      puts "Wrote: #{output_file}"
      puts "  Size: #{encoded_bytes.size} bytes"
    end

    # Disassemble command: Convert WASM binary to WAT text
    private def disassemble_module
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      # Default output to .wat extension
      output_file = @output_file || input_file.sub(/\.wasm$/, ".wat")

      puts "Disassembling: #{input_file}" if @verbose

      # Read and parse binary
      bytes = File.read(input_file).to_slice
      puts "  Parsing binary..." if @verbose
      module_ast = Binary::Parser.parse(bytes)

      # Print to WAT
      puts "  Generating WAT..." if @verbose
      wat_text = Text::Printer.print(module_ast)

      # Write output
      File.write(output_file, wat_text)
      puts "Wrote: #{output_file}"
      puts "  Lines: #{wat_text.lines.size}"
    end

    # Assemble command: Convert WAT text to WASM binary
    private def assemble_module
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      # Default output to .wasm extension
      output_file = @output_file || input_file.sub(/\.wat$/, ".wasm")

      puts "Assembling: #{input_file}" if @verbose

      # Read and parse WAT
      wat_text = File.read(input_file)
      puts "  Parsing WAT..." if @verbose
      module_ast = Text::Parser.parse(wat_text)

      # Encode to binary
      puts "  Encoding binary..." if @verbose
      wasm_bytes = Binary::Encoder.encode(module_ast)

      # Write output
      File.write(output_file, wasm_bytes)
      puts "Wrote: #{output_file}"
      puts "  Size: #{wasm_bytes.size} bytes"
    end

    # Component-new command: Wrap a core WASM module in a component
    private def create_component
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        raise EarlyExit.new(1)
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        raise EarlyExit.new(1)
      end

      # Default output to _component.wasm suffix
      output_file = @output_file || input_file.sub(/\.wasm$/, "_component.wasm")

      puts "Creating component from: #{input_file}" if @verbose

      # Read the core module
      core_module_bytes = File.read(input_file).to_slice

      # Create a simple component wrapping the core module
      # This is a minimal component with just the core module embedded
      component = Component::ComponentAST::Component.new

      # Add the core module
      component.core_modules << core_module_bytes

      # Encode the component
      puts "  Encoding component..." if @verbose
      component_bytes = Component::Binary::Encoder.encode(component)

      # Write output
      File.write(output_file, component_bytes)
      puts "Wrote: #{output_file}"
      puts "  Size: #{component_bytes.size} bytes"
      puts "  Core module size: #{core_module_bytes.size} bytes"
    end

    # Run a WASM module
    private def run_wasm : Int32
      unless input_file = @input_file
        STDERR.puts "Error: Input file required (use -i or --input)"
        return 1
      end

      unless File.exists?(input_file)
        STDERR.puts "Error: File not found: #{input_file}"
        return 1
      end

      puts "Running WASM module: #{input_file}" if @verbose

      # Read WASM file
      bytes = File.read(input_file).to_slice

      # Check magic number to determine if it's a core module or component
      if bytes.size < 4
        STDERR.puts "Error: Invalid WASM file (too small)"
        return 1
      end

      # Both core modules and components start with the WASM magic number
      unless bytes[0] == 0x00 && bytes[1] == 0x61 && bytes[2] == 0x73 && bytes[3] == 0x6D
        STDERR.puts "Error: Invalid WASM magic number"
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
        puts "Detected component format" if @verbose
        return run_component(bytes)
      else
        puts "Detected core module format" if @verbose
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

      puts "WASI context created with:" if @verbose
      puts "  Args: #{@wasm_args.inspect}" if @verbose && !@wasm_args.empty?
      puts "  Env vars: #{@env_vars.size}" if @verbose && !@env_vars.empty?
      puts "  Preopens: #{@preopen_dirs.inspect}" if @verbose && !@preopen_dirs.empty?

      # Parse and execute core module
      begin
        ast_module = Binary::Parser.parse(bytes)

        puts "Parsed core WASM module" if @verbose

        # Create store and linker
        store = Runtime::Store.new
        linker = Runtime::Linker.new

        # Register WASI functions
        setup_wasi_imports(linker, wasi, store)

        # Instantiate module
        instance = linker.instantiate(store, ast_module)

        puts "Module instantiated" if @verbose

        # Look for _start export (WASI entry point)
        begin
          puts "Calling _start function" if @verbose
          instance.call("_start", [] of Runtime::Value)
          puts "Execution completed successfully" if @verbose
          return 0
        rescue ex : KeyError
          # No _start, try main
          begin
            puts "Calling main function" if @verbose
            results = instance.call("main", [] of Runtime::Value)
            # If main returns an i32, use it as exit code
            if results.size > 0 && results[0].i32?
              return results[0].as_i32
            end
            return 0
          rescue ex2 : KeyError
            STDERR.puts "Error: No _start or main export found"
            return 1
          end
        end
      rescue ex : WASI::CLI::ExitException
        # WASI exit was called
        return ex.code
      rescue ex : Exception
        STDERR.puts "Error executing WASM module: #{ex.message}"
        STDERR.puts ex.backtrace.join("\n") if @verbose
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

      puts "WASI Preview 2 context created" if @verbose
      puts "  Args: #{@wasm_args.inspect}" if @verbose && !@wasm_args.empty?
      puts "  Env vars: #{@env_vars.size}" if @verbose && !@env_vars.empty?

      begin
        # Parse component
        component = Component::Binary::Parser.new(bytes).parse
        puts "Parsed component with #{component.core_modules.size} core module(s)" if @verbose

        # Extract and run the first core module
        # For simple components, this is just a wrapped core module
        if component.core_modules.empty?
          STDERR.puts "Error: Component has no core modules to execute"
          return 1
        end

        core_module_bytes = component.core_modules[0]
        puts "Extracted core module (#{core_module_bytes.size} bytes)" if @verbose

        # Parse the core module
        mod = Binary::Parser.parse(core_module_bytes)
        puts "Parsed core module" if @verbose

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
          puts "Using WASI Preview 1 bindings for core module" if @verbose
          wasi_p1 = WASI::Context.new(@wasm_args, @env_vars, @preopen_dirs)
          setup_wasi_imports(linker, wasi_p1, store)
        else
          # Bind Preview 2 interfaces as host functions
          puts "Using WASI Preview 2 bindings for core module" if @verbose
          setup_preview2_imports(linker, store, wasi)
        end

        # Instantiate the module
        instance = linker.instantiate(store, mod)
        puts "Module instantiated" if @verbose

        # Find and call the entry point
        # Try _start first (WASI), then main, then run
        begin
          puts "Calling _start function" if @verbose
          instance.call("_start", [] of Runtime::Value)
        rescue
          begin
            puts "Calling main function" if @verbose
            instance.call("main", [] of Runtime::Value)
          rescue
            begin
              puts "Calling run function" if @verbose
              instance.call("run", [] of Runtime::Value)
            rescue ex
              STDERR.puts "Error: No entry point found (_start, main, or run)"
              return 1
            end
          end
        end

        return 0

      rescue ex : WASI::Preview1::CLI::ExitException
        # WASI exit was called (Preview 2 uses Preview 1's exception for now)
        return ex.code
      rescue ex : Exception
        STDERR.puts "Error executing component: #{ex.message}"
        STDERR.puts ex.backtrace.join("\n") if @verbose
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
      fd_write_type = FuncType.new(
        params: [ValueType::I32, ValueType::I32, ValueType::I32, ValueType::I32],
        results: [ValueType::I32]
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
      args_sizes_type = FuncType.new(
        params: [ValueType::I32, ValueType::I32],
        results: [ValueType::I32]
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
      args_get_type = FuncType.new(
        params: [ValueType::I32, ValueType::I32],
        results: [ValueType::I32]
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
      environ_sizes_type = FuncType.new(
        params: [ValueType::I32, ValueType::I32],
        results: [ValueType::I32]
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
      environ_get_type = FuncType.new(
        params: [ValueType::I32, ValueType::I32],
        results: [ValueType::I32]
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
    end
  end
end
