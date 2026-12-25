require "./spec_helper"
require "./support"

private EXPECTED = {
  "run_factorial"     => "factorial(0) = 1\nfactorial(1) = 1\nfactorial(5) = 120\nfactorial(10) = 3628800\n",
  "run_simple_add"    => "host: add_ten(0)\ndouble_plus_ten(0) = 10\nhost: add_ten(14)\ndouble_plus_ten(7) = 24\nhost: add_ten(200)\ndouble_plus_ten(100) = 210\n",
  "run_string_length" => "strlen(0) = 12\nstrlen(\"AWSM\") = 4\nstrlen(\"Crystal\") = 7\nstrlen(\"WebAssembly\") = 11\n",
  "run_wasi"          => "Hello, World!\nexit code: 0\n",
  "run_component"     => "Hello from a component!\nexit code: 0\n",
  "serve_http"        => "200\nHello over HTTP!\n",
  "fiber_demo"        => "guest 0 waits\nguest 1 waits\nguest 2 waits\nresult: 200\nresult: 100\nresult: 0\n",
  "inspect_module"    => <<-TEXT,
    Types:
      0: func [i32] -> []
      1: func [i32, i32, i32, i32] -> [i32]
      2: func [] -> []
      3: func [] -> [i32]
    Imports:
      wasi_snapshot_preview1.proc_exit (Function)
      wasi_snapshot_preview1.fd_write (Function)
    Exports:
      memory (memory)
      _start (func)
      main (func)
    Functions:
      0: 8 instructions
      1: 7 instructions

    TEXT
}

describe "examples" do
  it "has an expectation for every example" do
    names = Dir.glob(File.join(Programs::ROOT, "examples/*.cr")).map { |path| File.basename(path, ".cr") }
    names.sort.should eq EXPECTED.keys.sort
  end

  it "print what they should" do
    paths = EXPECTED.keys.map { |name| File.join(Programs::ROOT, "examples/#{name}.cr") }
    EXPECTED.values.zip(Programs.run_all(paths)) do |expected, result|
      result.error.should eq ""
      result.output.should eq expected
    end
  end
end
