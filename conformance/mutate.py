"""Changes modules, components and text a little, in ways that get past the first check
of a parser: sizes that surround a change are corrected most of the time.

Everything is derived from the `random.Random` that is passed in.
"""
import re

EDGES = [0, 1, 2, 3, 4, 7, 8, 15, 16, 63, 64, 100, 127, 128, 255, 256, 1000, 4096, 65535, 65536, 10**6, 2**27, 2**28, 2**31 - 1, 2**31,
         2**32 - 1, 2**32, 2**33 - 1, 2**48, 2**63 - 1, 2**63, 2**64 - 1]
BYTES = [0x00, 0x01, 0x02, 0x0b, 0x1f, 0x40, 0x41, 0x4e, 0x50, 0x5e, 0x5f, 0x60, 0x63, 0x64, 0x69, 0x6e, 0x70, 0x73, 0x7f, 0x80, 0xfb, 0xfc,
         0xfd, 0xfe, 0xff]
# What nests in the binary formats: sections with code, modules and components.
CODE, CORE_MODULE, COMPONENT = 10, 1, 4


def leb(value):
    out = bytearray()
    while True:
        value, low = value >> 7, value & 127
        out.append(low | (128 if value else 0))
        if not value:
            return bytes(out)


def read_leb(data, at):
    value = shift = 0
    while at < len(data):
        byte = data[at]
        at += 1
        value |= (byte & 127) << shift
        shift += 7
        if byte < 128:
            return value, at
        if shift > 63:
            break
    return None, at


def sections(data):
    """The sections of a module or component as (id, contents), or None."""
    found, at = [], 8
    while at < len(data):
        size, start = read_leb(data, at + 1)
        if size is None or start + size > len(data):
            return None
        found.append((data[at], data[start:start + size]))
        at = start + size
    return found


def join(header, parts):
    return header + b"".join(bytes([kind]) + leb(len(contents)) + contents for kind, contents in parts)


def mutate_bytes(pick, data, other):
    """One change to a string of bytes, ignoring its structure."""
    data = bytearray(data)
    at = pick.randrange(len(data) + 1)
    end = min(len(data), at + pick.choice([1, 1, 2, 4, 8, 32, 200]))
    kind = pick.randrange(9)
    if kind == 0 and at < len(data):
        data[at] ^= 1 << pick.randrange(8)
    elif kind == 1 and at < len(data):
        data[at] = pick.choice(BYTES)
    elif kind == 2 and at < len(data):
        data[at] = (data[at] + pick.choice([-2, -1, 1, 2])) & 255
    elif kind == 3:
        del data[at:end]
    elif kind == 4:
        data[at:at] = data[at:end] * pick.choice([1, 1, 2, 50])
    elif kind == 5:
        data[at:at] = bytes(pick.choice(BYTES) for _ in range(pick.choice([1, 2, 3])))
    elif kind == 6 and at < len(data):
        # Replace a whole number, whatever it means.
        _, after = read_leb(data, at)
        data[at:after] = leb(pick.choice(EDGES))
    elif kind == 7 and other:
        start = pick.randrange(len(other))
        data[at:end] = other[start:start + pick.choice([1, 2, 4, 16, 64])]
    else:
        start = pick.randrange(len(data) + 1)
        data[at:at] = data[start:start + pick.choice([1, 2, 5, 20])]
    return bytes(data)


def mutate_code(pick, contents, other):
    """Changes one function body and corrects its size."""
    count, at = read_leb(contents, 0)
    if not count:
        return mutate_bytes(pick, contents, other)
    bodies = []
    for _ in range(count):
        size, start = read_leb(contents, at)
        if size is None or start + size > len(contents):
            return mutate_bytes(pick, contents, other)
        bodies.append(contents[start:start + size])
        at = start + size
    index = pick.randrange(len(bodies))
    for _ in range(pick.choice([1, 1, 1, 2, 4])):
        bodies[index] = mutate_bytes(pick, bodies[index], other)
    return leb(len(bodies)) + b"".join(leb(len(body)) + body for body in bodies)


def mutate_binary(pick, data, other):
    parts = sections(data)
    if not parts or pick.random() < .05:
        return mutate_bytes(pick, data, other)
    component = data[4:8] != b"\1\0\0\0"
    index = pick.randrange(len(parts))
    kind, contents = parts[index]
    choice = pick.random()
    if choice < .04:
        del parts[index]
    elif choice < .08:
        parts.insert(pick.randrange(len(parts) + 1), parts[index])
    elif choice < .12:
        swap = pick.randrange(len(parts))
        parts[index], parts[swap] = parts[swap], parts[index]
    elif choice < .16 and other and (theirs := sections(other)):
        parts.insert(pick.randrange(len(parts) + 1), pick.choice(theirs))
    elif component and kind in (CORE_MODULE, COMPONENT) and len(contents) > 8:
        parts[index] = kind, mutate_binary(pick, contents, other)
    elif not component and kind == CODE:
        parts[index] = kind, mutate_code(pick, contents, other)
    else:
        parts[index] = kind, mutate_bytes(pick, contents, other)
    return join(data[:8], parts)


TOKEN = re.compile(r'"(?:[^"\\]|\\.)*"|\(;.*?;\)|;;[^\n]*|//[^\n]*|/\*.*?\*/|[()]|[{}<>,;:=@.*/]|[^\s(){}<>,;:=@"./*]+|\s+', re.S)
WAT_TOKEN = re.compile(r'"(?:[^"\\]|\\.)*"|\(;.*?;\)|;;[^\n]*|[()]|[^\s()";]+|\s+|.', re.S)
# A type that is repeated inline after its index, which has to agree with it.
REPEATED = re.compile(r"\(type \$?\w+\) (?=\((param|result))")
NUMBERS = [str(edge) for edge in EDGES] + ["-1", "0x1p-1074", "nan", "nan:0x7fffff", "inf", "-0", "1e999999999", "0x" + "f" * 40, "1_000", "1__0", "0x"]
WORDS = ["", "(", ")", "((", "))", '"', '"\\ff"', '"\\u{110000}"', "\0", "\u202e", "é", "{", "}", "<", ">", "->", "$", "%", "%type", "(;", ";;", "/*", "//"]


def closing(tokens, start):
    """Index of the parenthesis that closes the one at *start*, or None."""
    depth = 0
    for at in range(start, len(tokens)):
        depth += {"(": 1, ")": -1}.get(tokens[at], 0)
        if not depth:
            return at


def expression(pick, tokens, longest=60):
    """The range of a random parenthesized expression, or None."""
    starts = [i for i, token in enumerate(tokens) if token == "("]
    for start in pick.sample(starts, min(5, len(starts))):
        end = closing(tokens, start)
        if end and end - start < longest:
            return start, end + 1


# Words that may be used in the same places.
TYPES = "i32 i64 f32 f64 v128 funcref externref anyref eqref i31ref structref arrayref exnref nullref i8 i16".split()
HEAPS = "func extern any eq i31 struct array exn none nofunc noextern noexn".split()
# What differs between instructions that take almost the same operands.
VARIANTS = [("get", "set"), ("set", "tee"), ("load", "store"), ("_s", "_u"), ("new", "new_default"), ("8", "16"), ("i32", "i64"), ("f32", "f64"),
            ("copy", "init"), ("br", "br_if"), ("get_s", "get"), ("get", "get_u"), ("table", "elem"), ("memory", "data"), ("fill", "copy")]


def similar(pick, tokens):
    """Replaces a type, name, index or instruction by one like it."""
    groups = {"type": [], "heap": [], "name": [], "index": [], "word": []}
    for i, token in enumerate(tokens):
        if token in TYPES:
            groups["type"].append(i)
        elif token in HEAPS and i > 1 and tokens[i - 2] in ("ref", "null"):
            groups["heap"].append(i)
        elif token[0] == "$":
            groups["name"].append(i)
        elif token.isdigit():
            groups["index"].append(i)
        elif token[0].isalpha() and re.search("[._]", token):
            groups["word"].append(i)
    kind = pick.choice([kind for kind, found in groups.items() if found] or [None])
    if not kind:
        return
    at = pick.choice(groups[kind])
    word = tokens[at]
    if kind == "index":
        others = [str(max(0, int(word[:9]) + step)) for step in (-1, 1, 1, 2)] + ["0"]
    elif kind == "word":
        others = [word.replace(*pair, 1) for pair in VARIANTS] + [word.replace(new, old, 1) for old, new in VARIANTS]
        others = [other for other in others if other != word] or [word]
        others += [tokens[pick.choice(groups["word"])] for _ in range(3)]
    else:
        others = {"type": TYPES, "heap": HEAPS, "name": [tokens[i] for i in groups["name"]]}[kind]
    tokens[at] = pick.choice(others)


def toggle_word(pick, tokens):
    """Adds or removes one of the words that change what is allowed."""
    found = [i for i, token in enumerate(tokens) if token in ("mut", "null", "final", "sub", "shared", "declare", "i64")]
    if found and pick.random() < .7:
        at = pick.choice(found)
        if tokens[at] == "mut" and tokens[at - 1] == "(" and (end := closing(tokens, at - 1)):
            tokens[at - 1:end + 1] = tokens[at + 1:end]
        else:
            tokens[at] = " "
        return
    refs = [i for i, token in enumerate(tokens) if token == "ref" and tokens[i - 1] == "("]
    if refs:
        tokens[pick.choice(refs)] = "ref null"


def mutate_expressions(pick, tokens, theirs):
    """Changes that keep parentheses balanced, and often the file valid."""
    found = expression(pick, tokens)
    if not found:
        return
    start, end = found
    kind = pick.randrange(6)
    if kind == 0:
        del tokens[start:end]
    elif kind == 1:
        tokens[start:start] = tokens[start:end] + [" "]
    elif kind == 2 and end - start > 3:
        # `(mut i32)` to `i32`, or an instruction to its operands.
        words = [i for i in range(start + 1, end - 1) if not tokens[i].isspace()]
        tokens[start:end] = tokens[words[0] + 1:end - 1] if words else []
    elif kind == 3:
        source = pick.choice([tokens, theirs])
        if other := expression(pick, source):
            tokens[start:end] = source[slice(*other)]
    elif kind == 4:
        # Swap two of the operands.
        inner = [i for i in range(start + 1, end - 1) if tokens[i] == "("]
        if len(inner) > 1:
            first, second = sorted(pick.sample(inner, 2))
            first_end, second_end = closing(tokens, first) + 1, closing(tokens, second) + 1
            if first_end <= second:
                tokens[first:second_end] = tokens[second:second_end] + tokens[first_end:second] + tokens[first:first_end]
    else:
        tokens[start:start] = [pick.choice(["(unreachable) ", "(drop) ", "(i32.const 0) ", "(ref.null any) ", "(return) "])]


def mutate_text(pick, text, other, wat):
    if wat and pick.random() < .7:
        text = REPEATED.sub("", text)
    split = (WAT_TOKEN if wat else TOKEN).findall
    tokens = split(text)
    theirs = split(other) if other else tokens
    if wat and pick.random() < .8:
        # Something that parses, but may be invalid.
        for _ in range(pick.choice([1, 1, 1, 2, 3])):
            pick.choice([similar, similar, similar, toggle_word, lambda pick, tokens: mutate_expressions(pick, tokens, theirs)])(pick, tokens)
        return "".join(tokens)
    for _ in range(pick.choice([1, 1, 1, 2, 3])):
        at = pick.randrange(len(tokens) + 1)
        end = min(len(tokens), at + pick.choice([1, 1, 1, 3, 10, 40]))
        kind = pick.randrange(8)
        if kind == 0:
            del tokens[at:end]
        elif kind == 1:
            tokens[at:at] = tokens[at:end] * pick.choice([1, 1, 2, 100])
        elif kind == 2:
            numbers = [i for i, token in enumerate(tokens) if token[0] in "0123456789+-"]
            if numbers:
                tokens[pick.choice(numbers)] = pick.choice(NUMBERS)
        elif kind == 3:
            tokens.insert(at, pick.choice(WORDS))
        elif kind == 4 and theirs:
            start = pick.randrange(len(theirs))
            tokens[at:end] = theirs[start:start + pick.choice([1, 2, 5, 20])]
        elif kind == 5 and theirs:
            words = [token for token in theirs if token[0].isalpha()]
            if words and at < len(tokens):
                tokens[at] = pick.choice(words)
        elif kind == 6 and at < len(tokens):
            token = tokens[at]
            cut = pick.randrange(len(token) + 1)
            tokens[at] = token[:cut] + pick.choice(["", "\\", "x", "0", "-", "_", "\n"]) + token[cut + pick.randrange(2):]
        else:
            swap = pick.randrange(len(tokens) + 1)
            if at < len(tokens) and swap < len(tokens):
                tokens[at], tokens[swap] = tokens[swap], tokens[at]
        tokens = [token for token in tokens if token] or ["("]
    return "".join(tokens)
