module Awsm::Component::WIT
  module AST
    # Top-level WIT document
    class Document
      property package : Package?
      property items : Array(TopLevelItem)

      def initialize(@package = nil, @items = [] of TopLevelItem)
      end
    end

    # Package declaration: package namespace:name@version
    class Package
      property namespace : String
      property name : String
      property version : String?

      def initialize(@namespace : String, @name : String, @version : String? = nil)
      end
    end

    # Top-level items (interface, world, use)
    alias TopLevelItem = Interface | World | UseStatement

    # Use statement: use namespace:name/interface.{type1, type2}
    class UseStatement
      property path : String
      property items : Array(String)

      def initialize(@path : String, @items : Array(String) = [] of String)
      end
    end

    # Interface definition
    class Interface
      property name : String
      property items : Array(InterfaceItem)
      property doc : String?

      def initialize(@name : String, @items : Array(InterfaceItem) = [] of InterfaceItem, @doc : String? = nil)
      end
    end

    # World definition
    class World
      property name : String
      property items : Array(WorldItem)
      property doc : String?

      def initialize(@name : String, @items : Array(WorldItem) = [] of WorldItem, @doc : String? = nil)
      end
    end

    # Items that can appear in an interface
    alias InterfaceItem = TypeDef | Function | UseStatement

    # Items that can appear in a world
    alias WorldItem = Import | Export | TypeDef | UseStatement

    # Import in a world
    class Import
      property name : String
      property type : WorldItemType

      def initialize(@name : String, @type : WorldItemType)
      end
    end

    # Export in a world
    class Export
      property name : String
      property type : WorldItemType

      def initialize(@name : String, @type : WorldItemType)
      end
    end

    # Type of world item (interface reference or inline function)
    alias WorldItemType = InterfaceRef | Function

    # Reference to an interface
    class InterfaceRef
      property name : String

      def initialize(@name : String)
      end
    end

    # Type definition
    class TypeDef
      property name : String
      property type : Type
      property doc : String?

      def initialize(@name : String, @type : Type, @doc : String? = nil)
      end
    end

    # Types in WIT
    alias Type = PrimitiveType | ListType | OptionType | ResultType | TupleType | RecordType | VariantType | EnumType | FlagsType | ResourceType | TypeRef

    # Primitive types
    enum PrimitiveType
      Bool
      U8
      U16
      U32
      U64
      S8
      S16
      S32
      S64
      F32
      F64
      Char
      String
    end

    # Type reference (named type)
    class TypeRef
      property name : String

      def initialize(@name : String)
      end
    end

    # List type: list<T>
    class ListType
      property element_type : Type

      def initialize(@element_type : Type)
      end
    end

    # Option type: option<T>
    class OptionType
      property some_type : Type

      def initialize(@some_type : Type)
      end
    end

    # Result type: result<T, E> or result<_, E> or result<T>
    class ResultType
      property ok_type : Type?
      property err_type : Type?

      def initialize(@ok_type : Type? = nil, @err_type : Type? = nil)
      end
    end

    # Tuple type: tuple<T1, T2, ...>
    class TupleType
      property types : Array(Type)

      def initialize(@types : Array(Type))
      end
    end

    # Record type
    class RecordType
      property fields : Array(Field)

      def initialize(@fields : Array(Field) = [] of Field)
      end
    end

    # Record field
    class Field
      property name : String
      property type : Type
      property doc : String?

      def initialize(@name : String, @type : Type, @doc : String? = nil)
      end
    end

    # Variant type
    class VariantType
      property cases : Array(Case)

      def initialize(@cases : Array(Case) = [] of Case)
      end
    end

    # Variant case
    class Case
      property name : String
      property type : Type?
      property doc : String?

      def initialize(@name : String, @type : Type? = nil, @doc : String? = nil)
      end
    end

    # Enum type
    class EnumType
      property cases : Array(String)

      def initialize(@cases : Array(String) = [] of String)
      end
    end

    # Flags type
    class FlagsType
      property flags : Array(String)

      def initialize(@flags : Array(String) = [] of String)
      end
    end

    # Resource type
    class ResourceType
      property methods : Array(ResourceMethod)

      def initialize(@methods : Array(ResourceMethod) = [] of ResourceMethod)
      end
    end

    # Resource method (constructor, instance method, or static method)
    class ResourceMethod
      enum Kind
        Constructor
        Method
        Static
      end

      property kind : Kind
      property name : String
      property params : Array(Param)
      property results : Array(Type)
      property doc : String?

      def initialize(@kind : Kind, @name : String, @params : Array(Param) = [] of Param, @results : Array(Type) = [] of Type, @doc : String? = nil)
      end
    end

    # Function definition
    class Function
      property name : String
      property params : Array(Param)
      property results : Array(Type)
      property doc : String?

      def initialize(@name : String, @params : Array(Param) = [] of Param, @results : Array(Type) = [] of Type, @doc : String? = nil)
      end
    end

    # Function parameter
    class Param
      property name : String
      property type : Type

      def initialize(@name : String, @type : Type)
      end
    end
  end
end
