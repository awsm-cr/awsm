require "../spec_helper"

describe Awsm::ValueType do
  it "creates value types from bytes" do
    Awsm::ValueType.from_byte(0x7F).should eq(Awsm::ValueType::I32)
    Awsm::ValueType.from_byte(0x7E).should eq(Awsm::ValueType::I64)
    Awsm::ValueType.from_byte(0x7D).should eq(Awsm::ValueType::F32)
    Awsm::ValueType.from_byte(0x7C).should eq(Awsm::ValueType::F64)
    Awsm::ValueType.from_byte(0x70).should eq(Awsm::ValueType::FuncRef)
  end

  it "converts to string" do
    Awsm::ValueType::I32.to_s.should eq("i32")
    Awsm::ValueType::I64.to_s.should eq("i64")
    Awsm::ValueType::F32.to_s.should eq("f32")
    Awsm::ValueType::F64.to_s.should eq("f64")
  end
end

describe Awsm::FuncType do
  it "creates function types" do
    ft = Awsm::FuncType.new([Awsm::ValueType::I32, Awsm::ValueType::I32], [Awsm::ValueType::I32])
    ft.params.size.should eq(2)
    ft.results.size.should eq(1)
  end

  it "compares function types" do
    ft1 = Awsm::FuncType.new([Awsm::ValueType::I32], [Awsm::ValueType::I32])
    ft2 = Awsm::FuncType.new([Awsm::ValueType::I32], [Awsm::ValueType::I32])
    ft3 = Awsm::FuncType.new([Awsm::ValueType::I64], [Awsm::ValueType::I32])

    ft1.should eq(ft2)
    ft1.should_not eq(ft3)
  end
end

describe Awsm::Limits do
  it "creates limits with min only" do
    limits = Awsm::Limits.new(10_u32)
    limits.min.should eq(10_u32)
    limits.max.should be_nil
  end

  it "creates limits with min and max" do
    limits = Awsm::Limits.new(10_u32, 100_u32)
    limits.min.should eq(10_u32)
    limits.max.should eq(100_u32)
  end
end

describe Awsm::MemType do
  it "creates memory type" do
    mem_type = Awsm::MemType.new(Awsm::Limits.new(1_u32, 10_u32))
    mem_type.limits.min.should eq(1_u32)
    mem_type.limits.max.should eq(10_u32)
  end
end

describe Awsm::TableType do
  it "creates table type" do
    table_type = Awsm::TableType.new(
      Awsm::Limits.new(1_u32, 10_u32),
      Awsm::ValueType::FuncRef
    )
    table_type.limits.min.should eq(1_u32)
    table_type.elem_type.should eq(Awsm::ValueType::FuncRef)
  end
end

describe Awsm::GlobalType do
  it "creates immutable global type" do
    global_type = Awsm::GlobalType.new(Awsm::ValueType::I32, false)
    global_type.value_type.should eq(Awsm::ValueType::I32)
    global_type.mutable.should be_false
  end

  it "creates mutable global type" do
    global_type = Awsm::GlobalType.new(Awsm::ValueType::I64, true)
    global_type.value_type.should eq(Awsm::ValueType::I64)
    global_type.mutable.should be_true
  end
end
