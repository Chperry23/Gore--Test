"""Extract the dungeon kit's OBJ/MTL sources into assets/dungeon/kit.

.blend and .fbx are deliberately skipped: Godot can only import .blend when a
Blender binary is configured, and this machine has none. OBJ imports natively.
"""

import pathlib
import shutil
import sys
import zipfile

ZIP = pathlib.Path(r"D:\Downloads\Updated Modular Dungeon - May 2019.zip")
DEST = pathlib.Path("assets/dungeon/kit")


def main() -> int:
    if not ZIP.exists():
        print(f"MISSING: {ZIP}")
        return 1
    DEST.mkdir(parents=True, exist_ok=True)
    kept = 0
    with zipfile.ZipFile(ZIP) as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            name = info.filename
            lower = name.lower()
            if not (lower.endswith(".obj") or lower.endswith(".mtl") or lower.endswith("license.txt")):
                continue
            base = pathlib.Path(name).name
            if not base or base.startswith("."):
                continue
            with archive.open(info) as src, open(DEST / base, "wb") as out:
                shutil.copyfileobj(src, out)
            kept += 1
    objs = sorted(p.name for p in DEST.glob("*.obj"))
    print(f"extracted {kept} files into {DEST}")
    print(f"{len(objs)} models:")
    for name in objs:
        print("  " + name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
