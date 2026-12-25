#!/usr/bin/env python3
"""Lists public types and methods without documentation.

    crystal docs --format=json --project-name=x --project-version=0 src/x.cr | undocumented.py

Plain getters and setters, constructors, operators and implementations of common
interfaces are fine without, if their type has documentation.
"""
import json, re, sys

COMMON = {"none?", "copy_with", "to_s", "inspect", "hash", "clone", "dup", "size", "each", "unsafe_fetch", "to_json", "from_json", "message", "pretty_print", "close", "to_unsafe"}


def undocumented(type_):
    name = type_["full_name"]
    if any(location["filename"].startswith("src/") for location in type_.get("locations") or []):
        # Namespaces that every shard shares are described by the first of them.
        if not type_.get("doc") and not type_.get("alias") and name:
            yield name
        for group in ("class_methods", "instance_methods", "macros"):
            for method in type_.get(group) or []:
                definition = method["def"]
                trivial = re.fullmatch(r"@\w+\??|@(\w+) = \w+|\S*", definition["body"].strip()) and len(definition.get("args") or []) <= 1
                if method.get("doc") or method["name"] in COMMON or not method["name"][0].isalpha() or trivial:
                    continue
                yield f"{name}{'.' if group == 'class_methods' else '#'}{method['name']}{method.get('args_string') or ''}"
    for nested in type_.get("types") or []:
        yield from undocumented(nested)


program = json.load(sys.stdin)["program"]
if not program.get("types"):
    sys.exit("The documentation is empty. Does a file define the namespace `Awsm` itself?")
found = [name for type_ in program["types"] for name in undocumented(type_)]
print("\n".join(found) if found else "Everything public is documented.")
sys.exit(1 if found else 0)
