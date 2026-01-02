require "../spec_helper"

describe Awsm::LEB128 do
  describe ".read_unsigned / .write_unsigned" do
    it "encodes and decodes small unsigned values" do
      io = IO::Memory.new
      Awsm::LEB128.write_unsigned(io, 0_u64)
      io.rewind
      Awsm::LEB128.read_unsigned(io).should eq(0_u64)

      io = IO::Memory.new
      Awsm::LEB128.write_unsigned(io, 127_u64)
      io.rewind
      Awsm::LEB128.read_unsigned(io).should eq(127_u64)
    end

    it "encodes and decodes large unsigned values" do
      io = IO::Memory.new
      Awsm::LEB128.write_unsigned(io, 128_u64)
      io.rewind
      Awsm::LEB128.read_unsigned(io).should eq(128_u64)

      io = IO::Memory.new
      Awsm::LEB128.write_unsigned(io, 16384_u64)
      io.rewind
      Awsm::LEB128.read_unsigned(io).should eq(16384_u64)

      io = IO::Memory.new
      Awsm::LEB128.write_unsigned(io, UInt64::MAX)
      io.rewind
      Awsm::LEB128.read_unsigned(io).should eq(UInt64::MAX)
    end
  end

  describe ".read_signed / .write_signed" do
    it "encodes and decodes positive signed values" do
      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, 0_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(0_i64)

      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, 63_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(63_i64)

      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, 127_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(127_i64)
    end

    it "encodes and decodes negative signed values" do
      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, -1_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(-1_i64)

      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, -128_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(-128_i64)

      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, -256_i64)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(-256_i64)
    end

    it "encodes and decodes large signed values" do
      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, Int64::MAX)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(Int64::MAX)

      io = IO::Memory.new
      Awsm::LEB128.write_signed(io, Int64::MIN)
      io.rewind
      Awsm::LEB128.read_signed(io).should eq(Int64::MIN)
    end
  end

  describe ".read_u32 / .write_u32" do
    it "encodes and decodes UInt32 values" do
      io = IO::Memory.new
      Awsm::LEB128.write_u32(io, 0_u32)
      io.rewind
      Awsm::LEB128.read_u32(io).should eq(0_u32)

      io = IO::Memory.new
      Awsm::LEB128.write_u32(io, 624485_u32)
      io.rewind
      Awsm::LEB128.read_u32(io).should eq(624485_u32)

      io = IO::Memory.new
      Awsm::LEB128.write_u32(io, UInt32::MAX)
      io.rewind
      Awsm::LEB128.read_u32(io).should eq(UInt32::MAX)
    end
  end

  describe ".read_i32 / .write_i32" do
    it "encodes and decodes Int32 values" do
      io = IO::Memory.new
      Awsm::LEB128.write_i32(io, 0_i32)
      io.rewind
      Awsm::LEB128.read_i32(io).should eq(0_i32)

      io = IO::Memory.new
      Awsm::LEB128.write_i32(io, 624485_i32)
      io.rewind
      Awsm::LEB128.read_i32(io).should eq(624485_i32)

      io = IO::Memory.new
      Awsm::LEB128.write_i32(io, -123456_i32)
      io.rewind
      Awsm::LEB128.read_i32(io).should eq(-123456_i32)

      io = IO::Memory.new
      Awsm::LEB128.write_i32(io, Int32::MAX)
      io.rewind
      Awsm::LEB128.read_i32(io).should eq(Int32::MAX)

      io = IO::Memory.new
      Awsm::LEB128.write_i32(io, Int32::MIN)
      io.rewind
      Awsm::LEB128.read_i32(io).should eq(Int32::MIN)
    end
  end

  describe "known WASM spec values" do
    it "decodes unsigned 624485 correctly" do
      # 624485 in LEB128 unsigned is: 0xE5 0x8E 0x26
      io = IO::Memory.new(Bytes[0xE5, 0x8E, 0x26])
      Awsm::LEB128.read_unsigned(io).should eq(624485_u64)
    end

    it "decodes signed -624485 correctly" do
      # -624485 in LEB128 signed is: 0x9B 0xF1 0x59
      io = IO::Memory.new(Bytes[0x9B, 0xF1, 0x59])
      Awsm::LEB128.read_signed(io).should eq(-624485_i64)
    end
  end
end
