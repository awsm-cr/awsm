# Compiles and runs Crystal programs from documentation and examples.
module Programs
  ROOT = File.expand_path("..", __DIR__)

  # *error* is what a failed program or compilation reported.
  record Result, output : String, error : String

  # Runs *path* with `crystal run`, as a reader would, in *directory*.
  def self.run(path : String, directory : String = ROOT) : Result
    output, error = IO::Memory.new, IO::Memory.new
    crystal_path = {File.join(ROOT, "lib"), File.join(ROOT, "src"), ENV["CRYSTAL_PATH"]? || `crystal env CRYSTAL_PATH`.strip}.join(':')
    status = Process.run("crystal", ["run", "--no-color", path], chdir: directory,
      env: {"CRYSTAL_PATH" => crystal_path}, output: output, error: error)
    Result.new(output.to_s, status.success? ? "" : "#{status}\n#{error}")
  end

  # Runs every program at once and yields each with its result.
  def self.run_all(paths : Array(String), directory : String = ROOT) : Array(Result)
    channels = paths.map do |path|
      channel = Channel(Result).new(1)
      spawn { channel.send(run(path, directory)) }
      channel
    end
    channels.map(&.receive)
  end
end
