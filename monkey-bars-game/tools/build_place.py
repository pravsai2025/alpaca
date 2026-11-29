#!/usr/bin/env python3
"""Builds MonkeyBars.rbxlx: a Roblox place file with every script already inside.

Open the result in Roblox Studio (double-click it, or File > Open from File).
This does the same job as `rojo build`, for people without Rojo installed.

Usage (from the monkey-bars-game folder):  python3 tools/build_place.py
"""
import json
import os
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_ref = 0


def ref():
    global _ref
    _ref += 1
    return f"RBX{_ref:08X}"


def item(cls, name, children="", source=None):
    props = f'<string name="Name">{escape(name)}</string>'
    if source is not None:
        props += f'<ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>'
    return f'<Item class="{cls}" referent="{ref()}"><Properties>{props}</Properties>{children}</Item>'


def script_item(path):
    filename = os.path.basename(path)
    base = filename[: -len(".luau")]
    if base.endswith(".server"):
        cls, name = "Script", base[: -len(".server")]
    elif base.endswith(".client"):
        cls, name = "LocalScript", base[: -len(".client")]
    else:
        cls, name = "ModuleScript", base
    with open(path, encoding="utf-8") as f:
        source = f.read()
    assert "]]>" not in source, f"{path} contains ]]>"
    return item(cls, name, source=source)


def folder_item(name, path):
    full = os.path.join(ROOT, path)
    children = "".join(
        script_item(os.path.join(full, f)) for f in sorted(os.listdir(full)) if f.endswith(".luau")
    )
    return item("Folder", name, children)


def node(cls, name, spec):
    children = ""
    for key, value in spec.items():
        if key.startswith("$"):
            continue
        if "$path" in value:
            children += folder_item(key, value["$path"])
        else:
            children += node(value.get("$className", key), key, value)
    return item(cls, name, children)


def main():
    with open(os.path.join(ROOT, "default.project.json"), encoding="utf-8") as f:
        tree = json.load(f)["tree"]
    services = "".join(
        node(spec.get("$className", key), key, spec) for key, spec in tree.items() if not key.startswith("$")
    )
    xml = (
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
        f"{services}</roblox>\n"
    )
    out = os.path.join(ROOT, "MonkeyBars.rbxlx")
    with open(out, "w", encoding="utf-8") as f:
        f.write(xml)
    print("Wrote", out)


if __name__ == "__main__":
    main()
