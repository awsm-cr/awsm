require "./types"
require "./resource_table"
require "./io"

module Awsm::WASI
  # WASI filesystem interface (Preview2)
  module Filesystem
    # File descriptor type
    alias Descriptor = UInt32

    # File type
    enum DescriptorType : UInt8
      Unknown      = 0
      BlockDevice  = 1
      CharDevice   = 2
      Directory    = 3
      RegularFile  = 4
      SocketDgram  = 5
      SocketStream = 6
      SymbolicLink = 7
    end

    # File descriptor flags
    @[Flags]
    enum DescriptorFlags : UInt16
      Read     = 0x0001
      Write    = 0x0002
      Append   = 0x0004
      DSynch   = 0x0008
      NonBlock = 0x0010
      Sync     = 0x0020
      RSync    = 0x0040
    end

    # File open flags
    @[Flags]
    enum OpenFlags : UInt16
      Create    = 0x0001
      Directory = 0x0002
      Exclusive = 0x0004
      Truncate  = 0x0008
    end

    # File permissions
    @[Flags]
    enum Permissions : UInt16
      Read    = 0x0004
      Write   = 0x0002
      Execute = 0x0001
    end

    # File metadata/stats
    struct FileStat
      property dev : UInt64
      property ino : UInt64
      property file_type : DescriptorType
      property nlink : UInt64
      property size : FileSize
      property atim : Timestamp
      property mtim : Timestamp
      property ctim : Timestamp

      def initialize(
        @dev = 0_u64,
        @ino = 0_u64,
        @file_type = DescriptorType::Unknown,
        @nlink = 0_u64,
        @size = 0_u64,
        @atim = 0_u64,
        @mtim = 0_u64,
        @ctim = 0_u64,
      )
      end
    end

    # Directory entry
    struct DirectoryEntry
      property name : String
      property file_type : DescriptorType

      def initialize(@name : String, @file_type : DescriptorType = DescriptorType::Unknown)
      end
    end

    # File descriptor resource
    class FileDescriptor
      getter path : String
      getter file : File?
      getter dir : Dir?
      getter descriptor_type : DescriptorType
      getter flags : DescriptorFlags

      def initialize(@path : String, @descriptor_type : DescriptorType, @flags : DescriptorFlags)
        @file = nil
        @dir = nil
      end

      def initialize(@file : File, @path : String, @flags : DescriptorFlags)
        @descriptor_type = DescriptorType::RegularFile
        @dir = nil
      end

      def initialize(@dir : Dir, @path : String, @flags : DescriptorFlags)
        @descriptor_type = DescriptorType::Directory
        @file = nil
      end

      # Get file stat
      def stat : Result(FileStat, Errno)
        begin
          info = File.info(@path)
          stat = FileStat.new(
            size: info.size.to_u64,
            atim: info.modification_time.to_unix_ns.to_u64,
            mtim: info.modification_time.to_unix_ns.to_u64,
            ctim: info.modification_time.to_unix_ns.to_u64,
            file_type: crystal_file_type_to_wasi(info.type),
            nlink: 1_u64,
            dev: 0_u64,
            ino: 0_u64
          )
          Result(FileStat, Errno).ok(stat)
        rescue ex : File::NotFoundError
          Result(FileStat, Errno).err(Errno::NoEnt)
        rescue ex : File::AccessDeniedError
          Result(FileStat, Errno).err(Errno::Access)
        rescue ex
          Result(FileStat, Errno).err(Errno::Io)
        end
      end

      # Read from file
      def read(max_bytes : UInt64) : Result(Bytes, Errno)
        return Result(Bytes, Errno).err(Errno::BadF) unless @file

        begin
          buffer = Bytes.new(max_bytes)
          bytes_read = @file.not_nil!.read(buffer)
          Result(Bytes, Errno).ok(buffer[0, bytes_read])
        rescue ex : ::IO::Error
          Result(Bytes, Errno).err(Errno::Io)
        rescue ex
          Result(Bytes, Errno).err(Errno::Io)
        end
      end

      # Write to file
      def write(data : Bytes) : Result(UInt64, Errno)
        return Result(UInt64, Errno).err(Errno::BadF) unless @file

        begin
          @file.not_nil!.write(data)
          Result(UInt64, Errno).ok(data.size.to_u64)
        rescue ex : ::IO::Error
          Result(UInt64, Errno).err(Errno::Io)
        rescue ex
          Result(UInt64, Errno).err(Errno::Io)
        end
      end

      # Read directory entries
      def read_dir : Result(Array(DirectoryEntry), Errno)
        return Result(Array(DirectoryEntry), Errno).err(Errno::NotDir) unless @dir

        begin
          entries = [] of DirectoryEntry
          @dir.not_nil!.each_child do |name|
            child_path = File.join(@path, name)
            file_type = begin
              info = File.info(child_path)
              crystal_file_type_to_wasi(info.type)
            rescue
              DescriptorType::Unknown
            end
            entries << DirectoryEntry.new(name, file_type)
          end
          Result(Array(DirectoryEntry), Errno).ok(entries)
        rescue ex : File::NotFoundError
          Result(Array(DirectoryEntry), Errno).err(Errno::NoEnt)
        rescue ex : File::AccessDeniedError
          Result(Array(DirectoryEntry), Errno).err(Errno::Access)
        rescue ex
          Result(Array(DirectoryEntry), Errno).err(Errno::Io)
        end
      end

      # Close the descriptor
      def close
        @file.try &.close
        @dir.try &.close
      end

      # Convert Crystal File::Type to WASI DescriptorType
      private def crystal_file_type_to_wasi(type : File::Type) : DescriptorType
        case type
        when File::Type::File
          DescriptorType::RegularFile
        when File::Type::Directory
          DescriptorType::Directory
        when File::Type::Symlink
          DescriptorType::SymbolicLink
        when File::Type::CharacterDevice
          DescriptorType::CharDevice
        when File::Type::BlockDevice
          DescriptorType::BlockDevice
        when File::Type::Socket
          DescriptorType::SocketStream
        else
          DescriptorType::Unknown
        end
      end
    end

    # Preopened directory
    class PreopenedDirectory
      getter path : String
      getter descriptor : UInt32

      def initialize(@path : String, @descriptor : UInt32)
      end
    end
  end
end
