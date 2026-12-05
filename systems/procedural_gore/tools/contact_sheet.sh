#!/usr/bin/env bash
# Build the review contact sheet from the sheet's own manifest.json. The
# manifest owns the row order, labels and file names, so an extra or renamed
# still cannot silently change what the montage shows.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
dir="${1:-}"
if [[ -z "$dir" ]]; then
  dir="$(ls -td "$root"/.backups/ragdoll-captures/sheet_* 2>/dev/null | head -1 || true)"
fi
if [[ -z "$dir" || ! -f "$dir/manifest.json" ]]; then
  echo "contact_sheet: no sheet with manifest.json found (pass the sheet folder)" >&2
  exit 1
fi

python - "$dir" <<'PY'
import json
import os
import shutil
import subprocess
import sys

sheet = os.path.abspath(sys.argv[1])
with open(os.path.join(sheet, "manifest.json"), encoding="utf-8") as handle:
    manifest = json.load(handle)
rows = manifest.get("rows", [])
args = []
files = []
for row in rows:
    path = os.path.join(sheet, row["file"])
    if not os.path.isfile(path):
        print(f"contact_sheet: missing {row['file']}", file=sys.stderr)
        continue
    label = "%s %s  h=%d g=%d" % (
        row.get("event", "?"),
        row.get("view", "?"),
        int(round(float(row.get("health", 0)))),
        int(row.get("gibs", 0)),
    )
    args.extend(["-label", label, path])
    files.append(path)
if not files:
    raise SystemExit("contact_sheet: manifest lists no existing stills")
count = len(files)
cols = next((c for c in (6, 5, 4, 3, 2) if count % c == 0), 1)
rows = count // cols

magick = os.environ.get("MAGICK") or shutil.which("magick")
if not magick:
    known = r"C:\Program Files\ImageMagick-7.1.2-Q16-HDRI\magick.exe"
    if os.path.isfile(known):
        magick = known
if not magick:
    raise SystemExit("contact_sheet: ImageMagick (magick) not found")

out = os.path.join(sheet, "contact_sheet.png")
subprocess.run(
    [
        magick,
        "montage",
        *args,
        "-tile",
        f"{cols}x{rows}",
        "-geometry",
        "320x180+4+10",
        "-background",
        "#0d0d0f",
        "-fill",
        "#f0f0f0",
        "-pointsize",
        "13",
        out,
    ],
    check=True,
)
print(f"contact_sheet: wrote {out} from {len(files)} manifest rows")
PY
