require "option_parser"
require "./component"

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

    def initialize
      @command = nil
      @input_file = nil
      @output_file = nil
      @verbose = false
    end

    # Run the CLI
    # Returns exit code: 0 for success, 1 for error
    def run(args : Array(String)) : Int32
      parse_options(args)

      case @command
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
      end
    end

    # Print help message
    private def print_help
      puts <<-HELP
      AWSM - WebAssembly Component Model Tools

      Commands:
        parse-wit           Parse a WIT file and display the AST
        parse-component     Parse a component binary
        validate            Validate a component binary
        inspect             Inspect a component and show its structure
        version             Show version information
        help                Show this help message

      Options:
        -i, --input FILE    Input file path
        -o, --output FILE   Output file path (optional)
        -v, --verbose       Verbose output
        -h, --help          Show this help message
            --version       Show version information

      Examples:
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
  end
end
