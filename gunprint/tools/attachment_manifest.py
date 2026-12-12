#!/usr/bin/env python3
"""Catalogue the Blender attachment exports.

Reads every ``blender/attachments/*.glb`` plus its ``data/parts/<id>.tres`` and
writes ``blender/attachments/manifest.csv``: one row per part, so a file found in
Blender can be traced back to the part it belongs to without opening the game.

Run it after ``tools/export_attachments.tscn`` so the catalogue matches the
files:

    python tools/attachment_manifest.py           # write
    python tools/attachment_manifest.py --check   # verify, write nothing

The catalogue is written only when every export reads cleanly and every
``data/parts`` entry has a file; a broken or partial package leaves the previous
manifest.csv in place instead of quietly dropping a row. ``--check`` exits
nonzero when the committed catalogue no longer describes the files on disk.

Only the standard library is used, so this is not a runtime dependency.
"""

from __future__ import annotations

import csv
import io
import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GLB_DIR = ROOT / "blender" / "attachments"
PART_DIR = ROOT / "data" / "parts"
OUT = GLB_DIR / "manifest.csv"

COLUMNS = [
    "file",
    "part_id",
    "display_name",
    "cell",
    "footprint",
    "mass_kg",
    "mounts",
    "triangles",
    "vertices",
    "bytes",
]


def read_glb_mesh(path: Path) -> tuple[int, int]:
    """Return (triangles, vertices) summed over every primitive in the file."""
    data = path.read_bytes()
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError(f"{path.name}: not a binary glTF file")

    length = struct.unpack_from("<I", data, 8)[0]
    if length != len(data):
        raise ValueError(f"{path.name}: header says {length} bytes, file has {len(data)}")

    offset = 12
    gltf = None
    while offset + 8 <= len(data):
        chunk_len, chunk_type = struct.unpack_from("<I4s", data, offset)
        body = data[offset + 8 : offset + 8 + chunk_len]
        if chunk_type == b"JSON":
            gltf = json.loads(body)
            break
        offset += 8 + chunk_len + (-chunk_len % 4)

    if gltf is None:
        raise ValueError(f"{path.name}: no JSON chunk")

    accessors = gltf.get("accessors", [])
    triangles = 0
    vertices = 0
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            position = prim.get("attributes", {}).get("POSITION")
            if position is None:
                continue
            vertices += int(accessors[position]["count"])
            indices = prim.get("indices")
            if indices is None:
                triangles += int(accessors[position]["count"]) // 3
            else:
                triangles += int(accessors[indices]["count"]) // 3

    return triangles, vertices


def mount_names(text: str) -> list[str]:
    """Map each referenced mount sub-resource to its friendly id (rear, top...)."""
    friendly = {}
    for name, body in re.findall(
        r'\[sub_resource type="Resource" id="(Mount_\w+)"\](.*?)(?=\n\[|\Z)',
        text,
        re.DOTALL,
    ):
        match = re.search(r'^id = &"([^"]+)"', body, re.MULTILINE)
        if match:
            friendly[name] = match.group(1)

    referenced = re.findall(r'SubResource\("(Mount_\w+)"\)', text)
    return [friendly.get(name, name) for name in referenced]


def field(text: str, name: str) -> str:
    match = re.search(rf"^{name} = (.+)$", text, re.MULTILINE)
    return match.group(1).strip() if match else ""


def unquote(value: str) -> str:
    return value.strip().strip('&"')


def read_part(part_id: str) -> dict[str, str]:
    """Effective values for a part, using PartDef's own fallbacks.

    ``resource_defs/part_def.gd`` defaults an absent footprint to 1x1 and its
    ``shot_label()`` shows the display name when no cell label is authored, so
    the catalogue reports those same values instead of a blank.
    """
    path = PART_DIR / f"{part_id}.tres"
    text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""

    display_name = unquote(field(text, "display_name"))
    footprint = field(text, "footprint")
    size = re.search(r"Vector2i\((\d+),\s*(\d+)\)", footprint)

    return {
        "display_name": display_name,
        "cell": unquote(field(text, "cell_label")) or display_name,
        "footprint": f"{size.group(1)}x{size.group(2)}" if size else "1x1",
        "mass_kg": field(text, "mass_kg"),
        "mounts": " ".join(mount_names(text)),
    }


def render(rows: list[dict[str, str]]) -> bytes:
    """The exact catalogue bytes; the stdlib writer owns the escaping."""
    buffer = io.StringIO()
    writer = csv.writer(buffer, lineterminator="\n")
    writer.writerow(COLUMNS)
    for row in rows:
        writer.writerow([row[column] for column in COLUMNS])
    return buffer.getvalue().encode("utf-8")


def main() -> int:
    check_only = "--check" in sys.argv[1:]

    files = sorted(GLB_DIR.glob("*.glb"))
    if not files:
        print(f"no .glb files in {GLB_DIR}", file=sys.stderr)
        return 1

    rows: list[dict[str, str]] = []
    problems = 0
    for path in files:
        part_id = path.stem
        try:
            triangles, vertices = read_glb_mesh(path)
        except (ValueError, struct.error, json.JSONDecodeError) as error:
            print(f"skip {error}", file=sys.stderr)
            problems += 1
            continue

        part = read_part(part_id)
        if not part["display_name"]:
            print(f"warn {part_id}: no usable data/parts/{part_id}.tres", file=sys.stderr)
            problems += 1

        rows.append(
            {
                "file": path.name,
                "part_id": part_id,
                "display_name": part["display_name"],
                "cell": part["cell"],
                "footprint": part["footprint"],
                "mass_kg": part["mass_kg"],
                "mounts": part["mounts"],
                "triangles": str(triangles),
                "vertices": str(vertices),
                "bytes": str(path.stat().st_size),
            }
        )

    # The package claims one file per shipped part, so an authored part with no
    # export has to fail here rather than quietly vanish from the catalogue.
    exported = {row["part_id"] for row in rows}
    for part_path in sorted(PART_DIR.glob("*.tres")):
        if part_path.stem not in exported:
            print(
                f"missing {part_path.stem}: data/parts/{part_path.name} has no exported .glb",
                file=sys.stderr,
            )
            problems += 1

    if problems:
        print(f"keeping existing {OUT.name}: {problems} problem(s) above", file=sys.stderr)
        return 1

    payload = render(rows)
    summary = f"{len(rows)} parts, {sum(int(row['triangles']) for row in rows)} triangles"

    if check_only:
        if OUT.is_file() and OUT.read_bytes() == payload:
            print(f"{OUT.name}: up to date, {summary}")
            return 0
        print(f"{OUT.name}: STALE - re-run without --check", file=sys.stderr)
        return 1

    # Write beside it and swap, so an interrupted run cannot leave a stub.
    scratch = OUT.with_name(OUT.name + ".tmp")
    scratch.write_bytes(payload)
    scratch.replace(OUT)

    print(f"{OUT.relative_to(ROOT).as_posix()}: {summary}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
