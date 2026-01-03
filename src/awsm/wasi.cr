require "./wasi/types"
require "./wasi/resource_table"
require "./wasi/io"
require "./wasi/cli"
require "./wasi/filesystem"

module Awsm::WASI
  VERSION = "0.2.0" # WASI Preview 2

  # WASI context - provides all WASI functionality for a component instance
  class Context
    getter environment : CLI::Environment
    getter streams : CLI::StandardStreams
    getter exit : CLI::Exit
    getter filesystem : ResourceTable(Filesystem::FileDescriptor)
    getter preopens : Array(Filesystem::PreopenedDirectory)

    def initialize(args : Array(String)? = nil, env : Hash(String, String)? = nil, preopen_dirs : Array(String)? = nil)
      @environment = CLI::Environment.new(env)
      @streams = CLI::StandardStreams.new
      @exit = CLI::Exit.new
      @args = args
      @filesystem = ResourceTable(Filesystem::FileDescriptor).new
      @preopens = [] of Filesystem::PreopenedDirectory

      # Setup preopened directories
      if preopen_dirs
        preopen_dirs.each do |path|
          add_preopen(path)
        end
      end
    end

    # Get command-line arguments
    def get_arguments : Array(String)
      @environment.get_arguments(@args)
    end

    # Get environment variables
    def get_environment : Array(String)
      @environment.get_environment
    end

    # Get stdin handle
    def stdin : UInt32
      @streams.stdin_handle
    end

    # Get stdout handle
    def stdout : UInt32
      @streams.stdout_handle
    end

    # Get stderr handle
    def stderr : UInt32
      @streams.stderr_handle
    end

    # Read from an input stream
    def read(stream_handle : UInt32, max_bytes : UInt64) : Result(Bytes, StreamError)
      stream = @streams.stdin.get(stream_handle)
      return Result(Bytes, StreamError).err(StreamError::Closed) unless stream
      stream.read(max_bytes)
    end

    # Write to an output stream
    def write(stream_handle : UInt32, data : Bytes) : Result(UInt64, StreamError)
      # Try stdout first
      stream = @streams.stdout.get(stream_handle)
      # Try stderr if not in stdout
      stream ||= @streams.stderr.get(stream_handle)
      return Result(UInt64, StreamError).err(StreamError::Closed) unless stream
      stream.write(data)
    end

    # Flush an output stream
    def flush(stream_handle : UInt32) : Result(Nil, StreamError)
      stream = @streams.stdout.get(stream_handle)
      stream ||= @streams.stderr.get(stream_handle)
      return Result(Nil, StreamError).err(StreamError::Closed) unless stream
      stream.flush
    end

    # Exit the process
    def exit(code : UInt32)
      @exit.exit(code)
    end

    # Add a preopened directory
    def add_preopen(path : String) : Result(UInt32, Errno)
      begin
        # Verify the directory exists and is accessible
        unless Dir.exists?(path)
          return Result(UInt32, Errno).err(Errno::NoEnt)
        end

        # Create a directory descriptor
        dir = Dir.new(path)
        fd = Filesystem::FileDescriptor.new(dir, path, Filesystem::DescriptorFlags::Read)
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

        file = File.new(path, crystal_mode)
        fd = Filesystem::FileDescriptor.new(file, path, descriptor_flags)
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
        unless Dir.exists?(path)
          return Result(UInt32, Errno).err(Errno::NoEnt)
        end

        dir = Dir.new(path)
        fd = Filesystem::FileDescriptor.new(dir, path, Filesystem::DescriptorFlags::Read)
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
  end
end
