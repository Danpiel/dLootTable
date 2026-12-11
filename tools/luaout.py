# Writing Lua tables for the generated data files: one record per line, keys sorted, so a
# rebuild's diff shows only what changed.
import os
import re

IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
LUA_KEYWORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
                "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"}


def string(s):
    s = str(s)
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def number(n):
    if isinstance(n, bool):
        return "true" if n else "false"
    if isinstance(n, int) or (isinstance(n, float) and n.is_integer() and abs(n) < 1e15):
        return str(int(n))
    text = ("%.4f" % n).rstrip("0").rstrip(".")
    return text if text not in ("", "-") else "0"


def key(k):
    if isinstance(k, str) and IDENT.match(k) and k not in LUA_KEYWORDS:
        return k
    if isinstance(k, str):
        return "[" + string(k) + "]"
    return "[" + number(k) + "]"


def value(v):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return number(v)
    if isinstance(v, str):
        return string(v)
    if isinstance(v, (list, tuple)):
        if not v:
            return "{}"
        return "{ " + ", ".join(value(x) for x in v) + " }"
    if isinstance(v, dict):
        if not v:
            return "{}"
        keys = sorted(v, key=lambda k: (isinstance(k, str), k))
        return "{ " + ", ".join(key(k) + " = " + value(v[k]) for k in keys if v[k] is not None) + " }"
    raise TypeError("can't write %r" % (v,))


def write(path, header, body_lines):
    """header: comment lines (without "-- "); body_lines: the Lua after `local _, ns = ...`"""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = ["-- " + h if h else "--" for h in header]
    out += ["", "local _, ns = ...", ""]
    out += body_lines
    text = "\n".join(out).rstrip("\n") + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def records(name, rows, comments=None):
    """`name = { [k] = v, ... }` one record per line; rows: dict (sorted by key) or list"""
    lines = [name + " = {"]
    if isinstance(rows, dict):
        for k in sorted(rows, key=lambda k: (isinstance(k, str), k)):
            note = comments.get(k) if comments else None
            lines.append("\t" + key(k) + " = " + value(rows[k]) + "," + (" -- " + note if note else ""))
    else:
        for i, r in enumerate(rows):
            note = comments.get(i) if comments else None
            lines.append("\t" + value(r) + "," + (" -- " + note if note else ""))
    lines.append("}")
    return lines
