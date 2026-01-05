require "../../spec_helper"

describe Awsm::Validation::Validator do
  describe ".validate" do
    it "validates a simple add function" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x01, 0x00, 0x00, 0x00, # Version

        # Type section
        0x01,             # Section ID
        0x07,             # Size
        0x01,             # 1 type
        0x60,             # func
        0x02, 0x7F, 0x7F, # 2 params: i32, i32
        0x01, 0x7F,       # 1 result: i32

        # Function section
        0x03, 0x02, 0x01, 0x00, # 1 function, type 0

        # Code section
        0x0A,       # Section ID
        0x09,       # Size
        0x01,       # 1 function
        0x07,       # body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x20, 0x01, # local.get 1
        0x6A,       # i32.add
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      Awsm::Validation::Validator.validate(mod)
      # Should not raise
    end

    it "rejects type mismatch in add" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x05, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code: try to add i32 + i64 (invalid!)
        0x0A,       # Section ID
        0x09,       # Size
        0x01,       # 1 function
        0x07,       # body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0 (i32)
        0x42, 0x01, # i64.const 1 (i64)
        0x6A,       # i32.add (expects i32, i32)
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      expect_raises(Awsm::Error::TypeMismatch) do
        Awsm::Validation::Validator.validate(mod)
      end
    end

    it "validates local variables" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code with local variable
        0x0A,       # Section ID
        0x0A,       # Size
        0x01,       # 1 function
        0x08,       # body size
        0x01,       # 1 local declaration
        0x01, 0x7F, # 1 local of type i32
        0x41, 0x2A, # i32.const 42
        0x21, 0x00, # local.set 0
        0x20, 0x00, # local.get 0
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      Awsm::Validation::Validator.validate(mod)
      # Should not raise
    end

    it "rejects invalid local index" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code
        0x0A,       # Section ID
        0x06,       # Size
        0x01,       # 1 function
        0x04,       # body size
        0x00,       # 0 locals
        0x20, 0x0A, # local.get 10 (doesn't exist!)
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      expect_raises(Awsm::Error::InvalidLocalIndex) do
        Awsm::Validation::Validator.validate(mod)
      end
    end

    it "validates control flow" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code with if/else
        0x0A,       # Section ID
        0x0F,       # Size
        0x01,       # 1 function
        0x0D,       # body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x04, 0x7F, # if (result i32)
        0x41, 0x01, # i32.const 1
        0x05,       # else
        0x41, 0x02, # i32.const 2
        0x0B,       # end
        0x0B,       # end function
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      Awsm::Validation::Validator.validate(mod)
      # Should not raise
    end

    it "validates block return types" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code with typed block
        0x0A,       # Section ID
        0x09,       # Size
        0x01,       # 1 function
        0x07,       # body size
        0x00,       # 0 locals
        0x02, 0x7F, # block (result i32)
        0x41, 0x2A, # i32.const 42
        0x0B,       # end block
        0x0B,       # end function
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      Awsm::Validation::Validator.validate(mod)
      # Should not raise
    end

    it "validates branch instructions" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code with br_if
        0x0A,       # Section ID
        0x0D,       # Size
        0x01,       # 1 function
        0x0B,       # body size
        0x00,       # 0 locals
        0x02, 0x7F, # block (result i32)
        0x41, 0x2A, # i32.const 42
        0x20, 0x00, # local.get 0
        0x0D, 0x00, # br_if 0
        0x1A,       # drop
        0x41, 0x00, # i32.const 0
        0x0B,       # end block
        0x0B,       # end function
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      Awsm::Validation::Validator.validate(mod)
      # Should not raise
    end

    it "rejects stack underflow" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code: try to add without pushing values
        0x0A, # Section ID
        0x05, # Size
        0x01, # 1 function
        0x03, # body size
        0x00, # 0 locals
        0x6A, # i32.add (needs 2 i32s!)
        0x0B, # end
      ]

      mod = Awsm::Binary::Parser.parse(bytes)
      expect_raises(Awsm::Error::ValidationError) do
        Awsm::Validation::Validator.validate(mod)
      end
    end
  end
end
