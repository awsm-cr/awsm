require "vfs"
require "./types"
require "../common/resource_table"
require "../common/io"
require "./cli"
require "./filesystem"

module Awsm::WASI::Preview1
  VERSION = "snapshot1" # WASI Preview 1

  # WASI context - provides all WASI functionality for a component instance
  class Context
    # Components - nil means not available
    getter cli : CLI::Component?

    # Internal state built from components (for backward compat)
    @environment : CLI::Environment?
    @streams : CLI::StandardStreams?
    @exit : CLI::Exit?
    getter filesystem : ResourceTable(Filesystem::FileDescriptor)
    getter preopens : Array(Filesystem::PreopenedDirectory)
    getter vfs : VFS::FileSystem

    # Legacy constructor for backward compatibility
    def initialize(args : Array(String)? = nil, env : Hash(String, String)? = nil, preopen_dirs : Array(String)? = nil, vfs : VFS::FileSystem? = nil)
      # Build CLI component from legacy args
      @cli = CLI::Component.build
        .inherit_stdio
        .args(args || [] of String)
        .env(env || {} of String => String)
        .inherit_env
        .build

      # Build internal state from CLI component
      build_internal_state

      # Initialize VFS (default to local filesystem)
      @vfs = vfs || VFS.local

      @filesystem = ResourceTable(Filesystem::FileDescriptor).new
      @preopens = [] of Filesystem::PreopenedDirectory

      # Setup preopened directories
      if preopen_dirs
        preopen_dirs.each do |path|
          add_preopen(path)
        end
      end
    end

    # Component-based constructor
    protected def initialize(@cli : CLI::Component?, vfs : VFS::FileSystem? = nil)
      build_internal_state if @cli

      # Initialize VFS (default to local filesystem)
      @vfs = vfs || VFS.local

      @filesystem = ResourceTable(Filesystem::FileDescriptor).new
      @preopens = [] of Filesystem::PreopenedDirectory
    end

    def self.build : Builder
      Builder.new
    end

    # Check if CLI component is available
    def has_cli? : Bool
      !@cli.nil?
    end

    # Delegate accessors to legacy internal state for backward compat
    def environment : CLI::Environment
      @environment.not_nil!
    end

    def streams : CLI::StandardStreams
      @streams.not_nil!
    end

    def exit : CLI::Exit
      @exit.not_nil!
    end

    private def build_internal_state
      # Build legacy internal state from CLI component for backward compat
      cli = @cli
      return unless cli

      @streams = CLI::StandardStreams.new(cli.stdin, cli.stdout, cli.stderr)
      @environment = CLI::Environment.new(cli.args, cli.env)
      @exit = CLI::Exit.new
    end

    # Get command-line arguments
    def get_arguments : Array(String)
      @cli.try(&.args) || [] of String
    end

    # Get environment variables
    def get_environment : Array(String)
      cli = @cli
      return [] of String unless cli
      cli.env.map { |k, v| "#{k}=#{v}" }
    end

    # Write to stdout using CLI component
    def write_stdout(data : Bytes) : Int32
      @cli.try(&.write_stdout(data)) || 0
    end

    # Write to stderr using CLI component
    def write_stderr(data : Bytes) : Int32
      @cli.try(&.write_stderr(data)) || 0
    end

    # Get stdin handle
    def stdin : UInt32
      streams.stdin_handle
    end

    # Get stdout handle
    def stdout : UInt32
      streams.stdout_handle
    end

    # Get stderr handle
    def stderr : UInt32
      streams.stderr_handle
    end

    # Read from an input stream
    def read(stream_handle : UInt32, max_bytes : UInt64) : Result(Bytes, StreamError)
      stream = streams.stdin.get(stream_handle)
      return Result(Bytes, StreamError).err(StreamError::Closed) unless stream
      stream.read(max_bytes)
    end

    # Write to an output stream
    def write(stream_handle : UInt32, data : Bytes) : Result(UInt64, StreamError)
      # Try stdout first
      stream = streams.stdout.get(stream_handle)
      # Try stderr if not in stdout
      stream ||= streams.stderr.get(stream_handle)
      return Result(UInt64, StreamError).err(StreamError::Closed) unless stream
      stream.write(data)
    end

    # Flush an output stream
    def flush(stream_handle : UInt32) : Result(Nil, StreamError)
      stream = streams.stdout.get(stream_handle)
      stream ||= streams.stderr.get(stream_handle)
      return Result(Nil, StreamError).err(StreamError::Closed) unless stream
      stream.flush
    end

    # Exit the process
    def exit(code : UInt32)
      cli = @cli
      if cli
        cli.exit_handler.exit(code.to_i)
      else
        raise CLI::ExitException.new(code.to_i)
      end
    end

    # Add a preopened directory
    def add_preopen(path : String) : Result(UInt32, Errno)
      begin
        # Verify the directory exists and is accessible using VFS
        unless @vfs.provider.directory?(path)
          return Result(UInt32, Errno).err(Errno::NoEnt)
        end

        # Create a directory descriptor (no IO handle needed for directories)
        fd = Filesystem::FileDescriptor.new(
          path,
          Filesystem::DescriptorType::Directory,
          Filesystem::DescriptorFlags::Read,
          @vfs
        )
        handle = @filesystem.add(fd)

        # Track the preopen
        @preopens << Filesystem::PreopenedDirectory.new(path, handle)

        Result(UInt32, Errno).ok(handle)
      rescue ex : File::NotFoundError
        Result(UInt32, Errno).err(Errno::NoEnt)
      rescue ex : File::AccessDeniedError
        Result(UInt32, Errno).err(Errno::Access)
      rescue ex
        Result(UInt32, Errno).err(Errno::Io)
      end
    end

    # Open a file
    def open_file(path : String, flags : Filesystem::OpenFlags, mode : Filesystem::Permissions = Filesystem::Permissions::None) : Result(UInt32, Errno)
      begin
        # Determine Crystal open mode from WASI flags
        crystal_mode = ""
        descriptor_flags = Filesystem::DescriptorFlags::None

        if flags.includes?(Filesystem::OpenFlags::Create)
          if flags.includes?(Filesystem::OpenFlags::Exclusive)
            crystal_mode = "x"
            descriptor_flags |= Filesystem::DescriptorFlags::Write
          elsif flags.includes?(Filesystem::OpenFlags::Truncate)
            crystal_mode = "w"
            descriptor_flags |= Filesystem::DescriptorFlags::Write
          else
            crystal_mode = "a+"
            descriptor_flags |= Filesystem::DescriptorFlags::Read | Filesystem::DescriptorFlags::Write
          end
        else
          if flags.includes?(Filesystem::OpenFlags::Truncate)
            crystal_mode = "w"
            descriptor_flags |= Filesystem::DescriptorFlags::Write
          else
            crystal_mode = "r"
            descriptor_flags |= Filesystem::DescriptorFlags::Read
          end
        end

        # Open file using VFS
        io = @vfs.provider.open(path, crystal_mode)
        fd = Filesystem::FileDescriptor.new(io, path, descriptor_flags, @vfs)
        handle = @filesystem.add(fd)

        Result(UInt32, Errno).ok(handle)
      rescue ex : File::NotFoundError
        Result(UInt32, Errno).err(Errno::NoEnt)
      rescue ex : File::AccessDeniedError
        Result(UInt32, Errno).err(Errno::Access)
      rescue ex : File::AlreadyExistsError
        Result(UInt32, Errno).err(Errno::Exist)
      rescue ex
        Result(UInt32, Errno).err(Errno::Io)
      end
    end

    # Open a directory
    def open_dir(path : String) : Result(UInt32, Errno)
      begin
        # Verify directory exists using VFS
        unless @vfs.provider.directory?(path)
          return Result(UInt32, Errno).err(Errno::NoEnt)
        end

        # Create directory descriptor (no IO handle needed)
        fd = Filesystem::FileDescriptor.new(
          path,
          Filesystem::DescriptorType::Directory,
          Filesystem::DescriptorFlags::Read,
          @vfs
        )
        handle = @filesystem.add(fd)

        Result(UInt32, Errno).ok(handle)
      rescue ex : File::NotFoundError
        Result(UInt32, Errno).err(Errno::NoEnt)
      rescue ex : File::AccessDeniedError
        Result(UInt32, Errno).err(Errno::Access)
      rescue ex
        Result(UInt32, Errno).err(Errno::Io)
      end
    end

    # Get file stat
    def file_stat(fd_handle : UInt32) : Result(Filesystem::FileStat, Errno)
      fd = @filesystem.get(fd_handle)
      return Result(Filesystem::FileStat, Errno).err(Errno::BadF) unless fd
      fd.stat
    end

    # Read from file descriptor
    def file_read(fd_handle : UInt32, max_bytes : UInt64) : Result(Bytes, Errno)
      fd = @filesystem.get(fd_handle)
      return Result(Bytes, Errno).err(Errno::BadF) unless fd
      fd.read(max_bytes)
    end

    # Write to file descriptor
    def file_write(fd_handle : UInt32, data : Bytes) : Result(UInt64, Errno)
      fd = @filesystem.get(fd_handle)
      return Result(UInt64, Errno).err(Errno::BadF) unless fd
      fd.write(data)
    end

    # Read directory entries
    def read_dir(fd_handle : UInt32) : Result(Array(Filesystem::DirectoryEntry), Errno)
      fd = @filesystem.get(fd_handle)
      return Result(Array(Filesystem::DirectoryEntry), Errno).err(Errno::BadF) unless fd
      fd.read_dir
    end

    # Close file descriptor
    def close_fd(fd_handle : UInt32) : Result(Nil, Errno)
      fd = @filesystem.remove(fd_handle)
      return Result(Nil, Errno).err(Errno::BadF) unless fd
      fd.close
      Result(Nil, Errno).ok(nil)
    end

    # Builder for constructing WASI contexts with custom components
    class Builder
      @cli : CLI::Component?
      @vfs : VFS::FileSystem?

      def initialize
        @cli = nil
        @vfs = nil
      end

      # Add pre-built CLI component
      def cli(component : CLI::Component) : self
        @cli = component
        self
      end

      # Configure CLI inline with block
      def cli(&block : CLI::Component::Builder -> _) : self
        builder = CLI::Component::Builder.new
        block.call(builder)
        @cli = builder.build
        self
      end

      # Use default CLI (system stdio, inherited env)
      def default_cli : self
        @cli = CLI::Component.default
        self
      end

      # Set VFS provider (defaults to local filesystem)
      def vfs(filesystem : VFS::FileSystem) : self
        @vfs = filesystem
        self
      end

      # Use local filesystem (default)
      def local_fs : self
        @vfs = VFS.local
        self
      end

      # Use in-memory filesystem (isolated, safe for testing)
      def memory_fs : self
        @vfs = VFS.memory
        self
      end

      def build : Context
        Context.new(cli: @cli, vfs: @vfs)
      end
    end
  end
end
