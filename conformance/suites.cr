# The official testsuites that run.cr runs, and where they and awsm are known to disagree.
class Suite
  # Where scripts come from. *places* are directories or single scripts, by what their
  # names begin with.
  record Source, repository : String, commit : String, places : Hash(String, String), large : Bool = false

  getter name : String
  getter sources : Array(Source)
  # Assertions that modules are rejected which WebAssembly 3.0 allows, or rejects later,
  # by reason. The rest of each script runs. It is a failure if one passes.
  getter superseded : Hash(String, String)
  # Scripts that are left out, and why.
  getter left_out : Hash(String, String)
  # Instructions that no script calls.
  getter never_called : Array(String)
  # Older spellings that wasm-tools does not read.
  getter spellings : Hash(String, String)?

  def initialize(@name, @sources, @superseded = {} of String => String, @left_out = {} of String => String,
                 @never_called = [] of String, @spellings = nil)
  end

  # Paths of all scripts by name. Fetches them if necessary.
  def scripts(work : String) : Hash(String, String)
    found = {} of String => String
    @sources.each do |source|
      root = Driver.checkout(work, source.repository, source.commit, source.large ? source.places.values : nil)
      source.places.each { |prefix, place| add(found, prefix, File.join(root, place)) }
    end
    add(found, "awsm/", File.join(__DIR__, "shared-everything")) if @name == "shared-everything"
    @left_out.each_key { |name| found.delete(name) || Driver.fail("there is no script #{name} to leave out") }
    found
  end

  private def add(found : Hash(String, String), prefix : String, place : String) : Nil
    return found[prefix] = place if File.file?(place)
    paths = Dir.glob(File.join(place, "**", "*.wast")).sort!
    Driver.fail("there are no scripts in #{place}") if paths.empty?
    paths.each { |path| found[prefix + path.lchop(place).lchop('/').rchop(".wast")] = path }
  end

  # Whether awsm has to convert a script, because wasm-tools cannot read it.
  def converted?(script : String) : Bool
    @name == "custom" || (@name == "shared-everything" && script.starts_with?(/orderings\/|binaryen\/|awsm\//))
  end

  # Whether a script may use the shared-everything-threads proposal.
  def shared_everything?(script : String) : Bool
    @name == "shared-everything" && !script.starts_with?("off/")
  end

  CORE = new("core", [Source.new("WebAssembly/spec", "7296ef2a49f97948933a429d754ef3beb4a132ac", {"" => "test/core"})],
    # Their script has no assertions, so awsm-runtime has a spec.
    never_called: %w(f32x4_s f32x4_u f64x2_s_zero f64x2_u_zero).map { |name| "i32x4.relaxed_trunc_#{name}" })

  THREADS = new("threads", [Source.new("WebAssembly/threads", "cc535ada1aa21cfaa3cabf3ac73b89acef78a0a0", {"" => "test/core"})], superseded: {
    "a module can have several memories, and instructions name one where a zero byte was" => "binary:146 binary:166 binary:185 binary:204 " \
                                                                                             "binary:243 binary:262 binary:280 binary:298 imports:483 imports:487 imports:491 memory:14 memory:15",
    "constant expressions can read every global before them"                         => "data:85 data:89 elem:171 elem:175 global:352 global:356",
    "sizes and offsets have 64 bits, which validation limits rather than the parser" => "address:214 binary-leb128:218 binary-leb128:226 " \
                                                                                        "memory:84 memory:88 memory:92 simd/simd_address:144 simd/simd_address:152 table:28 table:32 table:36",
  })

  SHARED_EVERYTHING = new("shared-everything", [
    Source.new("WebAssembly/shared-everything-threads", "de560922268ca89fd3303776c5c1b8f123da2aec",
      {"proposal/" => "test/core/shared-everything-threads/shared-everything-threads"}),
    # Those in `off` run without the proposal, and are to be rejected.
    Source.new("bytecodealliance/wasm-tools", "c42b6f1e79b4aa64cc5fa570d4bcaba3139a5f2c",
      %w(arrays globals structs tables types).to_h { |name|
        {"off/#{name}", "tests/cli/missing-features/shared-everything-threads-#{name}.wast"}
      }.merge({"tools/" => "tests/cli/shared-everything-threads"})),
    Source.new("WebAssembly/acquire-release-atomics", "c232051c97a5fd463698fcfe82fb63ba6eed0eb0", {"orderings/" => "test/core/acquire-release-atomics"}),
    # Version 134
    Source.new("WebAssembly/binaryen", "33cc6e97e5e5af2e60536f7191d0cea41411917c",
      %w(waitqueue shared-array shared-i31 shared-polymorphism shared-ref_eq shared-structs).to_h { |name| {"binaryen/#{name}", "test/spec/#{name}.wast"} },
      large: true),
  ], superseded: {
    # The overview lets segments say themselves that they are shared. This test is older,
    # and takes that from the type of the elements. wasm-tools removed it.
    "only a segment declared as shared has to be initialized from shared globals" => "proposal/shared-tables:50",
  }, left_out: {
    "proposal/shared-builtins" => "uses `thread.spawn`, which the proposal no longer has",
    "tools/builtins"           => "consists of components",
    "tools/descriptors"        => "needs the custom-descriptors proposal as well",
  }, spellings: {"acq_rel" => "acqrel"})

  # Annotations and custom sections. wasm-tools cannot convert the assertions.
  CUSTOM = new("custom", [Source.new("WebAssembly/spec", CORE.sources.first.commit, {"" => "test/custom"})])

  ALL = {CORE, CUSTOM, THREADS, SHARED_EVERYTHING}.to_h { |suite| {suite.name, suite} }

  # What to change in scripts that awsm converts: Binaryen lets read-modify-write
  # instructions on objects have two orderings or none, and calls every null reference
  # just that.
  OUR_SPELLINGS = {
    "binaryen/waitqueue"      => [{/("struct\.wait".*) "null ref"/, %(\\1 "null structure reference")}, {/"null ref"/, %("null reference")}],
    "binaryen/shared-structs" => [{/acqrel acqrel/, "acqrel"}, {/(struct\.atomic\.rmw\.\w+) \$/, "\\1 seqcst $"}],
  }
end
