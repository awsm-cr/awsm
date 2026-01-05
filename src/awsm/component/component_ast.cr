module Awsm::Component
  # Abstract Syntax Tree structures for the WebAssembly Component Model binary format.
  #
  # This module defines data structures that represent the parsed binary component format.
  # This is separate from `WIT::AST` which represents the textual WIT format.
  #
  # ## Binary Component Structure
  #
  # A component binary consists of multiple sections:
  # - **Core Modules**: Embedded WebAssembly core modules
  # - **Core Instances**: Instantiated core modules
  # - **Core Types**: Type definitions for core modules
  # - **Components**: Nested components
  # - **Instances**: Instantiated components
  # - **Aliases**: References to outer scopes or instance exports
  # - **Types**: Component type definitions (functions, records, resources, etc.)
  # - **Canonicals**: Canonical ABI adapters (lift/lower functions)
  # - **Start**: Start function to execute on instantiation
  # - **Imports**: Component imports
  # - **Exports**: Component exports
  # - **Values**: Constant data values (gated feature)
  #
  # ## Index Spaces
  #
  # Components maintain separate index spaces for each kind of item.
  # For example, type index 0 refers to the first type definition, regardless
  # of whether there are functions or instances before it.
  module ComponentAST
    # Top-level component structure representing a complete WebAssembly component.
    #
    # A component is composed of multiple sections, each containing different kinds
    # of definitions. The order of sections in the binary format matters, as later
    # sections can reference items defined in earlier sections.
    #
    # ## Example
    #
    # ```
    # component = ComponentAST::Component.new
    # component.imports << Import.new("logger", ImportFunc.new(0_u32))
    # component.exports << Export.new("run", ExportFunc.new(0_u32))
    # ```
    class Component
      property core_modules : Array(Bytes)
      property core_instances : Array(CoreInstance)
      property core_types : Array(CoreType)
      property components : Array(Component)
      property instances : Array(Instance)
      property aliases : Array(Alias)
      property types : Array(Type)
      property canonicals : Array(Canonical)
      property start : Start?
      property imports : Array(Import)
      property exports : Array(Export)
      property values : Array(Value)

      def initialize
        @core_modules = [] of Bytes
        @core_instances = [] of CoreInstance
        @core_types = [] of CoreType
        @components = [] of Component
        @instances = [] of Instance
        @aliases = [] of Alias
        @types = [] of Type
        @canonicals = [] of Canonical
        @start = nil
        @imports = [] of Import
        @exports = [] of Export
        @values = [] of Value
      end
    end

    # Core instance representing an instantiated WebAssembly core module.
    #
    # A core instance is created by instantiating a core module with specific arguments
    # that satisfy the module's imports. The arguments map import names to indices in
    # the component's index spaces.
    class CoreInstance
      property module_index : UInt32
      property args : Array(InstantiationArg)

      def initialize(@module_index : UInt32, @args : Array(InstantiationArg) = [] of InstantiationArg)
      end
    end

    # Argument used when instantiating a module or component.
    #
    # Maps an import name to a specific item (function, memory, table, etc.)
    # identified by kind and index.
    class InstantiationArg
      property name : String
      property kind : UInt8
      property index : UInt32

      def initialize(@name : String, @kind : UInt8, @index : UInt32)
      end
    end

    # Core type
    class CoreType
      # Placeholder for core module types
      property data : Bytes

      def initialize(@data : Bytes)
      end
    end

    # Component instance representing an instantiated component.
    #
    # Instances can be created in two ways:
    # - **Component Instantiation**: Instantiating a component with arguments
    # - **Export Instantiation**: Creating an inline instance from specific exports
    class Instance
      property instantiation : InstanceInstantiation

      def initialize(@instantiation : InstanceInstantiation)
      end
    end

    # Instance instantiation methods
    alias InstanceInstantiation = ComponentInstantiation | ExportInstantiation

    # Component instantiation (instantiate a component with arguments)
    class ComponentInstantiation
      property component_index : UInt32
      property args : Array(InstantiationArg)

      def initialize(@component_index : UInt32, @args : Array(InstantiationArg) = [] of InstantiationArg)
      end
    end

    # Export instantiation (inline instance from exports)
    class ExportInstantiation
      property exports : Array(InlineExport)

      def initialize(@exports : Array(InlineExport))
      end
    end

    # Inline export (for export instantiation)
    class InlineExport
      property name : String
      property kind : UInt8
      property index : UInt32

      def initialize(@name : String, @kind : UInt8, @index : UInt32)
      end
    end

    # Alias to an item from an outer scope or instance export.
    #
    # Aliases allow referencing items from:
    # - **Outer scopes**: Parent components in nested component hierarchies
    # - **Instance exports**: Exported items from component instances
    #
    # This enables sharing types and functions across component boundaries.
    class Alias
      property target : AliasTarget

      def initialize(@target : AliasTarget)
      end
    end

    # Alias target (what is being aliased)
    alias AliasTarget = OuterAlias | InstanceExportAlias

    # Outer alias (references outer component scope)
    class OuterAlias
      property outer_count : UInt32
      property kind : AliasKind
      property index : UInt32

      def initialize(@outer_count : UInt32, @kind : AliasKind, @index : UInt32)
      end
    end

    # Instance export alias (references instance export)
    class InstanceExportAlias
      property instance_index : UInt32
      property kind : AliasKind
      property name : String

      def initialize(@instance_index : UInt32, @kind : AliasKind, @name : String)
      end
    end

    # Specifies the kind of item being aliased.
    #
    # Each kind corresponds to a different index space in the component model.
    enum AliasKind
      CoreModule
      CoreType
      Type
      Func
      Value
      Component
      Instance
    end

    # Component type definition
    class Type
      property definition : TypeDefinition

      def initialize(@definition : TypeDefinition)
      end
    end

    # Type definition variants
    alias TypeDefinition = DefinedType | FunctionType | ComponentType | InstanceType | ResourceType

    # Defined type (wraps a component value type)
    class DefinedType
      property value_type : Binary::ComponentType

      def initialize(@value_type : Binary::ComponentType)
      end
    end

    # Component function type definition.
    #
    # Defines the signature of a component function with named parameters
    # and result types. Unlike core WebAssembly functions, component functions
    # support rich types (strings, records, etc.) and named parameters.
    #
    # ## Example
    #
    # ```
    # # Represents: func(name: string, age: u32) -> string
    # func_type = FunctionType.new(
    #   params: [
    #     FunctionParam.new("name", PrimitiveType::String),
    #     FunctionParam.new("age", PrimitiveType::U32),
    #   ],
    #   results: [PrimitiveType::String]
    # )
    # ```
    class FunctionType
      property params : Array(FunctionParam)
      property results : Array(Binary::ComponentType)

      def initialize(@params : Array(FunctionParam), @results : Array(Binary::ComponentType))
      end
    end

    # Function parameter
    class FunctionParam
      property name : String
      property type : Binary::ComponentType

      def initialize(@name : String, @type : Binary::ComponentType)
      end
    end

    # Component type (for component-level types)
    class ComponentType
      # Placeholder for now
    end

    # Instance type
    class InstanceType
      # Placeholder for now
    end

    # Resource type definition.
    #
    # Resources represent opaque handles to external state. They enable components
    # to manage stateful objects across the component boundary.
    #
    # A resource can optionally specify:
    # - **rep**: The internal representation type (how it's stored in linear memory)
    # - **dtor**: A destructor function index to call when the resource is dropped
    class ResourceType
      property rep : Binary::ComponentValType?
      property dtor : UInt32?

      def initialize(@rep : Binary::ComponentValType? = nil, @dtor : UInt32? = nil)
      end
    end

    # Canonical ABI adapter for converting between component and core representations.
    #
    # Canonical functions enable the Canonical ABI by providing adapters that:
    # - **Lift**: Convert core function calls to component function calls
    # - **Lower**: Convert component function calls to core function calls
    # - **Resource operations**: Create, drop, or get representation of resources
    #
    # These adapters handle the translation between flat core values (i32, i64, f32, f64)
    # and rich component values (strings, lists, records, etc.).
    class Canonical
      property definition : CanonicalDefinition

      def initialize(@definition : CanonicalDefinition)
      end
    end

    # Canonical function definitions
    alias CanonicalDefinition = CanonicalLift | CanonicalLower | CanonicalResourceNew | CanonicalResourceDrop | CanonicalResourceRep

    # Lifts a core function to a component function.
    #
    # Lifting creates a component function from a core function, handling the conversion
    # of flat core values to rich component values according to the Canonical ABI.
    #
    # The options specify memory, encoding, and callback functions for the conversion.
    class CanonicalLift
      property core_func_index : UInt32
      property options : Array(CanonicalOption)
      property type_index : UInt32

      def initialize(@core_func_index : UInt32, @options : Array(CanonicalOption), @type_index : UInt32)
      end
    end

    # Lowers a component function to a core function.
    #
    # Lowering creates a core function from a component function, handling the conversion
    # of rich component values to flat core values according to the Canonical ABI.
    #
    # The options specify memory, encoding, and callback functions for the conversion.
    class CanonicalLower
      property func_index : UInt32
      property options : Array(CanonicalOption)

      def initialize(@func_index : UInt32, @options : Array(CanonicalOption))
      end
    end

    # Canonical resource.new
    class CanonicalResourceNew
      property resource_index : UInt32

      def initialize(@resource_index : UInt32)
      end
    end

    # Canonical resource.drop
    class CanonicalResourceDrop
      property resource_index : UInt32

      def initialize(@resource_index : UInt32)
      end
    end

    # Canonical resource.rep
    class CanonicalResourceRep
      property resource_index : UInt32

      def initialize(@resource_index : UInt32)
      end
    end

    # Canonical options (for lift/lower)
    enum CanonicalOption
      UTF8
      UTF16
      CompactUTF16
      Memory     # Followed by memory index
      Realloc    # Followed by function index
      PostReturn # Followed by function index
    end

    # Start function
    class Start
      property func_index : UInt32
      property args : Array(UInt32)

      def initialize(@func_index : UInt32, @args : Array(UInt32) = [] of UInt32)
      end
    end

    # Component import declaration.
    #
    # Imports specify external dependencies that must be satisfied when
    # instantiating a component. Each import has a name and describes
    # the type of item being imported.
    #
    # ## Example
    #
    # ```
    # # Import a function named "log"
    # import = Import.new("log", ImportFunc.new(type_index: 0))
    # ```
    class Import
      property name : String
      property descriptor : ImportDescriptor

      def initialize(@name : String, @descriptor : ImportDescriptor)
      end
    end

    # Import descriptor specifying what kind of item is being imported.
    #
    # Components can import:
    # - Functions (with specific type signatures)
    # - Values (constant data)
    # - Types (for type equality checks)
    # - Core modules
    # - Components
    # - Instances
    alias ImportDescriptor = ImportFunc | ImportValue | ImportType | ImportComponent | ImportInstance | ImportCoreModule

    # Import kinds
    class ImportFunc
      property type_index : UInt32

      def initialize(@type_index : UInt32)
      end
    end

    class ImportValue
      property type_index : UInt32

      def initialize(@type_index : UInt32)
      end
    end

    class ImportType
      property bounds : TypeBounds

      def initialize(@bounds : TypeBounds)
      end
    end

    class ImportComponent
      property type_index : UInt32

      def initialize(@type_index : UInt32)
      end
    end

    class ImportInstance
      property type_index : UInt32

      def initialize(@type_index : UInt32)
      end
    end

    class ImportCoreModule
      property type_index : UInt32

      def initialize(@type_index : UInt32)
      end
    end

    # Type bounds (for type imports)
    enum TypeBounds
      Eq # Must be exactly equal to the type
    end

    # Component export declaration.
    #
    # Exports specify items that are made available to users of the component.
    # Each export has a name and describes the type of item being exported.
    #
    # ## Example
    #
    # ```
    # # Export a function named "run"
    # export = Export.new("run", ExportFunc.new(index: 0))
    # ```
    class Export
      property name : String
      property descriptor : ExportDescriptor

      def initialize(@name : String, @descriptor : ExportDescriptor)
      end
    end

    # Export descriptor specifying what kind of item is being exported.
    #
    # Components can export:
    # - Functions
    # - Values (constant data)
    # - Types
    # - Core modules
    # - Components
    # - Instances
    alias ExportDescriptor = ExportFunc | ExportValue | ExportType | ExportComponent | ExportInstance | ExportCoreModule

    # Export kinds
    class ExportFunc
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    class ExportValue
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    class ExportType
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    class ExportComponent
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    class ExportInstance
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    class ExportCoreModule
      property index : UInt32

      def initialize(@index : UInt32)
      end
    end

    # Value (gated feature)
    class Value
      property type_index : UInt32
      property data : Bytes

      def initialize(@type_index : UInt32, @data : Bytes)
      end
    end
  end
end
