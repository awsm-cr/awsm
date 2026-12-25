require "./spec_helper"
require "./support"

# What each Crystal snippet of README.md prints, in order.
private EXPECTED = [
  "Hello, World!\nexit code: 0\n",
  "Hello from a component!\nexit code: 0\n",
  "guest: 42\n8\n",
]

describe "README.md" do
  it "contains only snippets that work" do
    snippets = File.read(File.join(Programs::ROOT, "README.md")).scan(/^```crystal\n(.*?)^```/m).map(&.[1])
    snippets.size.should eq EXPECTED.size

    directory = File.tempname("awsm-readme")
    Dir.mkdir_p(File.join(directory, "data"))
    begin
      File.copy(File.join(Programs::ROOT, "examples/preview1/hello.wasm"), File.join(directory, "program.wasm"))
      File.copy(File.join(Programs::ROOT, "examples/component/hello.wasm"), File.join(directory, "component.wasm"))
      paths = snippets.map_with_index do |snippet, index|
        File.join(directory, "#{File.basename(directory)}-#{index}.cr").tap { |path| File.write(path, snippet) }
      end
      EXPECTED.zip(Programs.run_all(paths, directory)) do |expected, result|
        result.error.should eq ""
        result.output.should eq expected
      end
    ensure
      FileUtils.rm_rf(directory)
    end
  end
end
