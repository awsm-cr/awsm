module Awsm::Component
  # AST structures for binary component format
  # This is separate from WIT::AST which represents the text format
  module ComponentAST
    # Top-level component structure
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

    # Core instance (instantiation of a core module)
    class CoreInstance
      property module_index : UInt32
      property args : Array(InstantiationArg)

      def initialize(@module_index : UInt32, @args : Array(InstantiationArg) = [] of InstantiationArg)
      end
    end

    # Instantiation argument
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

    # Instance (component instantiation)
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

    # Alias (reference to outer scope or instance export)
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

    # Alias kind (what type of item is being aliased)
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

    # Function type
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

    # Resource type (new resource declaration)
    class ResourceType
      property rep : Binary::ComponentValType?
      property dtor : UInt32?

      def initialize(@rep : Binary::ComponentValType? = nil, @dtor : UInt32? = nil)
      end
    end

    # Canonical ABI adapter
    class Canonical
      property definition : CanonicalDefinition

      def initialize(@definition : CanonicalDefinition)
      end
    end

    # Canonical function definitions
    alias CanonicalDefinition = CanonicalLift | CanonicalLower | CanonicalResourceNew | CanonicalResourceDrop | CanonicalResourceRep

    # Canonical lift (core func -> component func)
    class CanonicalLift
      property core_func_index : UInt32
      property options : Array(CanonicalOption)
      property type_index : UInt32

      def initialize(@core_func_index : UInt32, @options : Array(CanonicalOption), @type_index : UInt32)
      end
    end

    # Canonical lower (component func -> core func)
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

    # Import
    class Import
      property name : String
      property descriptor : ImportDescriptor

      def initialize(@name : String, @descriptor : ImportDescriptor)
      end
    end

    # Import descriptor (what is being imported)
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

    # Export
    class Export
      property name : String
      property descriptor : ExportDescriptor

      def initialize(@name : String, @descriptor : ExportDescriptor)
      end
    end

    # Export descriptor (what is being exported)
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
