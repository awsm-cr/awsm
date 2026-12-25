# Lists public types and methods without documentation.
#
#     crystal docs --format=json --project-name=x --project-version=0 src/x.cr > docs.json
#     crystal run undocumented.cr < docs.json
#
# Plain getters and setters, constructors, operators and implementations of common
# interfaces are fine without, if their type has documentation.
require "json"

COMMON = %w(none? copy_with to_s inspect hash clone dup size each unsafe_fetch to_json from_json message pretty_print close to_unsafe)
# Bodies that return or assign an instance variable, or a constant.
TRIVIAL = /\A(@\w+\??|@(\w+) = \w+|\S*)\z/

def text?(value : JSON::Any?) : Bool
  !(value.try(&.as_s?) || "").empty?
end

def undocumented(type : JSON::Any, found : Array(String)) : Nil
  name = type["full_name"].as_s
  if type["locations"]?.try(&.as_a?.try(&.any?(&.["filename"].as_s.starts_with?("src/"))))
    # Namespaces that every shard shares are described by the first of them.
    found << name unless text?(type["doc"]?) || name.empty? || type["alias"]?.try(&.as_bool?)
    {"class_methods" => '.', "instance_methods" => '#', "macros" => '#'}.each do |group, separator|
      type[group]?.try &.as_a?.try &.each do |method|
        definition = method["def"]
        trivial = definition["body"].as_s.strip.matches?(TRIVIAL) && (definition["args"]?.try(&.as_a?) || [] of JSON::Any).size <= 1
        next if text?(method["doc"]?) || trivial || COMMON.includes?(method["name"].as_s) || !method["name"].as_s[0].letter?
        found << "#{name}#{separator}#{method["name"]}#{method["args_string"]?.try(&.as_s?)}"
      end
    end
  end
  type["types"]?.try &.as_a?.try &.each { |nested| undocumented(nested, found) }
end

types = JSON.parse(STDIN)["program"]["types"]?.try(&.as_a?) || [] of JSON::Any
abort "The documentation is empty. Does a file define the namespace `Awsm` itself?" if types.empty?
found = [] of String
types.each { |type| undocumented(type, found) }
puts found.empty? ? "Everything public is documented." : found.join('\n')
exit 1 unless found.empty?
