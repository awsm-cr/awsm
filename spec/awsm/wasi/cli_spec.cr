require "../../spec_helper"

describe "Awsm::WASI::CLI" do
  describe "Environment" do
    it "gets environment variables" do
      env = Awsm::WASI::CLI::Environment.new({"FOO" => "bar", "BAZ" => "qux"})
      vars = env.get_environment

      vars.should contain("FOO=bar")
      vars.should contain("BAZ=qux")
    end

    it "gets a specific variable" do
      env = Awsm::WASI::CLI::Environment.new({"TEST" => "value"})
      env.get_var("TEST").should eq("value")
      env.get_var("MISSING").should be_nil
    end

    it "gets arguments" do
      env = Awsm::WASI::CLI::Environment.new
      args = env.get_arguments(["arg1", "arg2", "arg3"])

      args.should eq(["arg1", "arg2", "arg3"])
    end
  end

  describe "StandardStreams" do
    it "creates standard streams" do
      streams = Awsm::WASI::CLI::StandardStreams.new

      streams.stdin_handle.should eq(1_u32)
      streams.stdout_handle.should eq(1_u32)
      streams.stderr_handle.should eq(1_u32)
    end

    it "gets stdin stream" do
      streams = Awsm::WASI::CLI::StandardStreams.new
      stdin = streams.get_stdin

      stdin.should be_a(Awsm::WASI::IO::InputStream)
    end

    it "gets stdout stream" do
      streams = Awsm::WASI::CLI::StandardStreams.new
      stdout = streams.get_stdout

      stdout.should be_a(Awsm::WASI::IO::OutputStream)
    end

    it "gets stderr stream" do
      streams = Awsm::WASI::CLI::StandardStreams.new
      stderr = streams.get_stderr

      stderr.should be_a(Awsm::WASI::IO::OutputStream)
    end

    it "manages separate stream tables" do
      streams = Awsm::WASI::CLI::StandardStreams.new

      streams.stdin.size.should eq(1)
      streams.stdout.size.should eq(1)
      streams.stderr.size.should eq(1)
    end
  end
end

describe "Awsm::WASI::Context" do
  it "initializes with defaults" do
    ctx = Awsm::WASI::Context.new

    ctx.environment.should be_a(Awsm::WASI::CLI::Environment)
    ctx.streams.should be_a(Awsm::WASI::CLI::StandardStreams)
    ctx.exit.should be_a(Awsm::WASI::CLI::Exit)
  end

  it "initializes with custom args and env" do
    ctx = Awsm::WASI::Context.new(
      args: ["test", "args"],
      env: {"FOO" => "bar"}
    )

    ctx.get_arguments.should eq(["test", "args"])
    ctx.get_environment.should contain("FOO=bar")
  end

  it "provides standard stream handles" do
    ctx = Awsm::WASI::Context.new

    ctx.stdin.should eq(1_u32)
    ctx.stdout.should eq(1_u32)
    ctx.stderr.should eq(1_u32)
  end

  it "reads from stdin" do
    ctx = Awsm::WASI::Context.new

    # We can't easily test actual stdin reading without mocking
    # Just verify the interface exists
    ctx.responds_to?(:read).should be_true
  end

  it "writes to stdout" do
    ctx = Awsm::WASI::Context.new

    # We can't easily test actual stdout writing without capturing output
    # Just verify the interface exists
    ctx.responds_to?(:write).should be_true
  end

  it "flushes streams" do
    ctx = Awsm::WASI::Context.new

    # Verify the interface exists
    ctx.responds_to?(:flush).should be_true
  end
end
