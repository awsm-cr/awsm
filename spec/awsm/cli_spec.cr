require "../spec_helper"

describe "Awsm::CLI" do
  describe "#run" do
    it "shows help with no arguments" do
      cli = Awsm::CLI.new
      exit_code = cli.run([] of String)
      exit_code.should eq(0)
    end

    it "shows help with help command" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["help"])
      exit_code.should eq(0)
    end

    it "shows version with version command" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["version"])
      exit_code.should eq(0)
    end

    it "shows version with --version flag" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["--version"])
      exit_code.should eq(0)
    end

    it "shows help with -h flag" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["-h"])
      exit_code.should eq(0)
    end

    it "shows help with --help flag" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["--help"])
      exit_code.should eq(0)
    end

    it "errors on unknown command" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["unknown-command"])
      exit_code.should eq(1)
    end

    it "errors on invalid option" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["--invalid-option"])
      exit_code.should eq(1)
    end

    it "requires input file for parse-wit" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-wit"])
      exit_code.should eq(1)
    end

    it "errors on missing input file for parse-wit" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-wit", "-i", "nonexistent.wit"])
      exit_code.should eq(1)
    end

    it "requires input file for parse-component" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-component"])
      exit_code.should eq(1)
    end

    it "requires input file for validate" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["validate"])
      exit_code.should eq(1)
    end

    it "requires input file for inspect" do
      cli = Awsm::CLI.new
      exit_code = cli.run(["inspect"])
      exit_code.should eq(1)
    end
  end

  describe "parse-wit command" do
    it "parses a simple WIT file" do
      # Create a temporary WIT file
      wit_content = <<-WIT
      interface math {
        add: func(a: u32, b: u32) -> u32;
      }
      WIT

      File.write("spec/fixtures/test.wit", wit_content)

      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-wit", "-i", "spec/fixtures/test.wit"])
      exit_code.should eq(0)

      File.delete("spec/fixtures/test.wit")
    end

    it "parses WIT file with package" do
      wit_content = <<-WIT
      package test:example@1.0.0;

      interface math {
        add: func(a: u32, b: u32) -> u32;
      }
      WIT

      File.write("spec/fixtures/test-pkg.wit", wit_content)

      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-wit", "-i", "spec/fixtures/test-pkg.wit"])
      exit_code.should eq(0)

      File.delete("spec/fixtures/test-pkg.wit")
    end

    it "writes formatted output when -o is specified" do
      wit_content = <<-WIT
      interface math {
        add: func(a: u32, b: u32) -> u32;
      }
      WIT

      File.write("spec/fixtures/input.wit", wit_content)

      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-wit", "-i", "spec/fixtures/input.wit", "-o", "spec/fixtures/output.wit"])
      exit_code.should eq(0)

      # Check output file exists
      File.exists?("spec/fixtures/output.wit").should be_true
      output = File.read("spec/fixtures/output.wit")
      output.should contain("interface math")
      output.should contain("add: func(a: u32, b: u32) -> u32;")

      File.delete("spec/fixtures/input.wit")
      File.delete("spec/fixtures/output.wit")
    end
  end

  describe "parse-component command" do
    it "parses a minimal component binary" do
      # Create minimal component: magic + version + layer
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6d, # magic
        0x0d, 0x00, 0x00, 0x00, # version 0x0d
        0x01, 0x00, 0x00, 0x00, # layer 1
      ]

      File.write("spec/fixtures/minimal.wasm", bytes)

      cli = Awsm::CLI.new
      exit_code = cli.run(["parse-component", "-i", "spec/fixtures/minimal.wasm"])
      exit_code.should eq(0)

      File.delete("spec/fixtures/minimal.wasm")
    end
  end

  describe "validate command" do
    it "validates a valid component" do
      # Create minimal valid component
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6d, # magic
        0x0d, 0x00, 0x00, 0x00, # version 0x0d
        0x01, 0x00, 0x00, 0x00, # layer 1
      ]

      File.write("spec/fixtures/valid.wasm", bytes)

      cli = Awsm::CLI.new
      exit_code = cli.run(["validate", "-i", "spec/fixtures/valid.wasm"])
      exit_code.should eq(0)

      File.delete("spec/fixtures/valid.wasm")
    end

    it "rejects invalid component" do
      # Create component with invalid export (out of bounds index)
      io = IO::Memory.new

      # Magic + version + layer
      io.write(Bytes[0x00, 0x61, 0x73, 0x6d])
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00])
      io.write(Bytes[0x01, 0x00, 0x00, 0x00])

      # Export section with out of bounds type
      io.write_byte(4_u8) # Export section
      section_content = IO::Memory.new
      section_content.write_byte(1_u8) # 1 export
      section_content.write_byte(4_u8) # name length
      section_content.write("test".to_slice)
      section_content.write_byte(0x03_u8) # type sort
      section_content.write_byte(99_u8)   # invalid index

      # Write section size and content
      io.write_byte(section_content.size.to_u8)
      io.write(section_content.to_slice)

      File.write("spec/fixtures/invalid.wasm", io.to_slice)

      cli = Awsm::CLI.new
      exit_code = cli.run(["validate", "-i", "spec/fixtures/invalid.wasm"])
      exit_code.should eq(1)

      File.delete("spec/fixtures/invalid.wasm")
    end
  end

  describe "inspect command" do
    it "inspects a component" do
      # Create minimal component
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6d, # magic
        0x0d, 0x00, 0x00, 0x00, # version 0x0d
        0x01, 0x00, 0x00, 0x00, # layer 1
      ]

      File.write("spec/fixtures/inspect.wasm", bytes)

      cli = Awsm::CLI.new
      exit_code = cli.run(["inspect", "-i", "spec/fixtures/inspect.wasm"])
      exit_code.should eq(0)

      File.delete("spec/fixtures/inspect.wasm")
    end
  end
end
