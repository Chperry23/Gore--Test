import os
BASE = os.environ.get("RUNS_DIR")
if not BASE:
    raise SystemExit("tools/verify_docs.py: set RUNS_DIR to a retained run-evidence directory")
BASE = BASE.replace("\\", "/")
import re, sys, pathlib

doc_path = pathlib.Path("docs/12-visual-quality.md")
doc = doc_path.read_text(encoding="utf-8")
doc_flat = re.sub(r"\s+", " ", doc)
errors = []
checks = 0

def need(text, label, where="doc"):
    global checks
    checks += 1
    if text not in doc and text not in doc_flat:
        errors.append(f"MISSING {where}: {label!r}")

def need_in(start, end, text, label):
    global checks
    checks += 1
    i = doc.find(start) if start else 0
    j = doc.find(end, i) if end else len(doc)
    if i < 0 or j < 0:
        errors.append(f"MISSING SECTION {start!r}..{end!r}: {label!r}")
        return
    body = re.sub(r"\s+", " ", doc[i:j])
    if text not in body:
        errors.append(f"MISSING {start!r}..{end!r}: {label!r}")

def eq(actual, expected, label):
    global checks
    checks += 1
    if actual != expected:
        errors.append(f"MISMATCH {label}: got {actual!r}, expected {expected!r}")

render_re = re.compile(
    r"^(24x18|32x24|40x30) (\w+)\s+avg=([\d.]+) p50=([\d.]+) p95=([\d.]+) "
    r"p99=([\d.]+) max=([\d.]+) ms draws=(\d+) objects=(\d+) prims=(\d+) "
    r"vram=([\d.]+) MB \((\d+)/(\d+) enemies\)", re.M)
scale_re = re.compile(
    r"^(24x18|32x24|40x30): ([\d.]+) x ([\d.]+) m, build cold ([\d.]+) / "
    r"warm p50 ([\d.]+) p95 ([\d.]+) ms, pack p50 ([\d.]+) p95 ([\d.]+) ms, "
    r"candidates (\d+), placed (\d+), spacing ([\d.]+)", re.M)
full_re = re.compile(
    r"^(24x18|32x24|40x30): full build p50 ([\d.]+) p95 ([\d.]+) ms "
    r"\(10 warm samples, 7 enemies\)", re.M)
live_re = re.compile(
    r"^LIVE (24x18|40x30) High enemies=(\d+)/(\d+) avg_fps=([\d.]+) "
    r"min_fps=([\d.]+) p1_fps=([\d.]+) engine_fps=([\d.]+) "
    r"transition_build_ms=([\d.]+) transition_frame_ms=([\d.]+) "
    r"transition_frame2_ms=([\d.]+) samples=(\d+)", re.M)

def rows(path, regex, keygroups=2):
    text = pathlib.Path(path).read_text(encoding="utf-8", errors="replace")
    out = {}
    for m in regex.finditer(text):
        g = m.groups()
        key = " ".join(g[:keygroups]).strip()
        out[key] = g[keygroups:]
    return out

# --- deterministic draw/object/primitive rows, both runs
expected_draws = {
    "24x18 low": ("138", "276", "51155"),
    "24x18 medium": ("277", "419", "167341"),
    "24x18 high": ("527", "675", "354823"),
    "24x18 ultra": ("527", "675", "354823"),
    "32x24 high": ("403", "543", "208689"),
    "40x30 high": ("374", "510", "208879"),
}
for run in ("A", "B"):
    got = rows(f"{BASE}/{run}_render.log", render_re, 2)
    for key, expected in expected_draws.items():
        if key not in got:
            errors.append(f"MISSING LOG ROW {run} {key}")
            continue
        avg, p50, p95, p99, mx, draws, objs, prims, vram, alive, req = got[key]
        eq((draws, objs, prims), expected, f"{run} render {key} draws/objs/prims")
        eq(alive, req, f"{run} render {key} enemies")

# --- doc deterministic table cells
for cell in [
    "| 24×18 Low | 138 | 276 | 51,155 |",
    "| 24×18 Medium | 277 | 419 | 167,341 |",
    "| 24×18 High, 40 gibs absent | 521 | 629 | 348,793 |",
    "| 24×18 High, 40 gibs present | **527** | **675** | **354,823** |",
    "| 24×18 Ultra, 40 gibs present | 527 | 675 | 354,823 |",
    "| 32×24 High, 8 enemies, gibs | 403 | 543 | 208,689 |",
    "| 40×30 High, 16 enemies, gibs | 374 | 510 | 208,879 |",
]:
    need(cell, "deterministic draw row")

# --- delta special lines, both runs
for run in ("A", "B"):
    text = pathlib.Path(f"{BASE}/{run}_delta.log").read_text(encoding="utf-8", errors="replace")
    for frag in [
        "present draws=527 objects=675 prims=354823",
        "absent draws=521 objects=629 prims=348793",
        "gib_contribution draws=+6 objects=+46 prims=+6030",
        "decal_split merged=527 split=533 delta=+6 objects=+57",
        "TORCH_MERGE individual_draws=521 merged_draws=514 delta=-7 objects_delta=-9",
        "prop_shadows delta=+0 objects=+0 prims=+0",
        "decal_batch delta=+3 objects=+7 prims=+5678",
    ]:
        checks += 1
        if frag not in text:
            errors.append(f"MISSING {run} delta: {frag}")
    checks += 1
    if "prims=364619" not in text:
        errors.append(f"MISSING {run} torch merged primitives 364619")
    gore = "+20" if run == "A" else "+18"
    checks += 1
    if f"gore_shadows delta={gore}" not in text:
        errors.append(f"MISSING {run} gore shadow delta {gore}")

audit = pathlib.Path(f"{BASE}/audit_delta.log").read_text(encoding="utf-8", errors="replace")
for frag in ["gore_shadows delta=+17", "DRAW_DIST present median=527 p95=527 max=527", "DRAW_DIST absent median=521 p95=521 max=521"]:
    checks += 1
    if frag not in audit:
        errors.append(f"MISSING audit delta: {frag}")

for run, gore_delta in (("C1", "+18"), ("C2", "+17")):
    text = pathlib.Path(f"{BASE}/{run}_delta.log").read_text(encoding="utf-8", errors="replace")
    for frag in ["present draws=527 objects=675 prims=354823",
                 "absent draws=521 objects=629 prims=348793",
                 f"gore_shadows delta={gore_delta}"]:
        checks += 1
        if frag not in text:
            errors.append(f"MISSING {run} delta: {frag}")

pre = pathlib.Path(f"{BASE}/pre_delta.log").read_text(encoding="utf-8", errors="replace")
for frag in ["gore_shadows delta=+21", "draws=548 objects=748 prims=351117"]:
    checks += 1
    if frag not in pre:
        errors.append(f"MISSING pre-campaign delta: {frag}")

confirmation = pathlib.Path(f"{BASE}/D_delta.log").read_text(encoding="utf-8", errors="replace")
for frag in ["gore_shadows delta=+15", "draws=542 objects=739 prims=351009",
             "present draws=527 objects=675 prims=354823",
             "absent draws=521 objects=629 prims=348793",
             "gib_contribution draws=+6 objects=+46 prims=+6030",
             "decal_split merged=527 split=533 delta=+6 objects=+57",
             "TORCH_MERGE individual_draws=521 merged_draws=514 delta=-7 objects_delta=-9",
             "prop_shadows delta=+0 objects=+0 prims=+0"]:
    checks += 1
    if frag not in confirmation:
        errors.append(f"MISSING confirmation delta: {frag}")

for frag in ["+6 draws, +46 objects and +6,030", "533", "+6 draws, +57 objects",
             "514", "−7 draws, −9 objects", "+15,826", "−3 draws, −7 objects, −5,678"]:
    need(frag, "delta figure")
need_in("", "## 0.", "Every campaign figure in section 0 comes from two complete", "header provenance scope")
need_in("", "## 0.", "every labeled extra sample against the retained log where one exists", "header extra provenance")
need_in("", "## 0.", "543 is carried from the earlier audit observation", "header 543 provenance")
need_in("", "## 0.", "every sample retained in this final-tree inventory", "header retained inventory scope")
need_in("", "## 0.", "labeled runs outside the campaign (audit, characterization, pre-campaign and confirmation)", "header gore provenance")
need_in("", "## 0.", "observed samples only", "header observed-samples guarantee")
need_in("", "## 0.", "never a bound", "header never-a-bound guarantee")
need_in("", "## 0.", "The retained samples are 542 (+15), 543 (+16), 544 (+17), 545 (+18), 547 (+20) and 548 (+21) draws", "header compact inventory")
need_in("", "## 0.", "non-deterministic", "header non-deterministic label")
need_in("", "## 0.", "not exhaustive", "header non-exhaustive label")
need_in("", "## 0.", "a further run may fall outside it", "header future-run guarantee")
need_in("### 0.5", "## 1.", "Non-deterministic; observed samples only, not exhaustive; never a bound: 542 (+15, confirmation run), 543 (+16, audit run 2), 544 (+17, audit run 1 and Run C2), 545 (+18, Run B and Run C1), 547 (+20, Run A), 548 (+21, pre-campaign); a further run may report a value outside this list", "0.5 gore inventory")
need_in("## 6.", "## 7.", "Outside A/B, the labeled runs added **543 (+16, audit run 2; carried, no separate retained log)**, **544 (+17, audit run 1 and Run C2)**, **545 (+18, Run C1)**, **548 (+21, pre-campaign)** and **542 (+15, confirmation run)**", "section 6 gore inventory")
need_in("### 0.3", "### The 510", "retained for this final-tree inventory", "0.3 retained inventory scope")
need_in("### 0.3", "### The 510", "542 (+15, confirmation run), 543 (+16, audit run 2), 544 (+17, audit run 1 and Run C2), 545 (+18, Run B and Run C1), 547 (+20, Run A), 548 (+21, pre-campaign)", "0.3 full inventory")
need_in("## 6.", "## 7.", "labeled extra run (audit, characterization, pre-campaign or confirmation)", "section 6 provenance")
need_in("## 7.", "", "The metric is non-deterministic", "section 7 non-deterministic label")
need_in("## 7.", "", "observed samples are 542 (+15), 543 (+16), 544 (+17), 545 (+18), 547 (+20) and 548 (+21) draws", "section 7 compact inventory")
need_in("## 7.", "", "These are observed samples only, never a bound", "section 7 observed-only guarantee")
need_in("## 7.", "", "the list is non-exhaustive, and a further independent run may report a value outside it", "section 7 non-exhaustive guarantee")

for banned in ["543–548", "+16 to +21", "Seven runs", "five distinct",
               "across seven runs", "five more gore-shadow", "current three-sample",
               "current four-sample", "three-sample"]:
    checks += 1
    if banned in doc:
        errors.append(f"BOUNDED OR COUNTED GORE WORDING: {banned}")
need("not exhaustive", "non-exhaustive gore statement")
need("Runs observed so far and retained for this final-tree inventory", "observed-so-far wording")
need("non-deterministic", "non-deterministic gore label")
need_in("### 0.3", "### The 510", "no single value has held across all runs", "0.3 never-repeated statement")
need("Any further independent run on this tree may report a value outside this list", "future sample statement")
need("never a bound", "never-a-bound gore statement")

# --- room scale deterministic fields and variable samples
expected_scale = {
    "24x18": ("711", "12", "2.00"),
    "32x24": ("1738", "12", "2.00"),
    "40x30": ("3158", "12", "2.00"),
}
scale_vals = {}
for run in ("A", "B"):
    got = rows(f"{BASE}/{run}_scale.log", scale_re, 1)
    for key, (cand, placed, spacing) in expected_scale.items():
        if key not in got:
            errors.append(f"MISSING {run} scale {key}")
            continue
        w, d, cold, w50, w95, p50, p95, c, pl, sp = got[key]
        eq((c, pl, sp), (cand, placed, spacing), f"{run} scale {key} deterministic")
        scale_vals[(run, key)] = (cold, w50, w95, p50, p95)
    full = rows(f"{BASE}/{run}_scale.log", full_re, 1)
    for key, vals in full.items():
        scale_vals[(run, key, "full")] = vals

# every scale sample printed in the doc
for k, vals in scale_vals.items():
    if len(k) == 2:
        run, key = k
        for v in vals:
            need(v, f"scale {run} {key} sample")
    else:
        run, key, _ = k
        for v in vals:
            need(v, f"full build {run} {key} sample")

# --- live samples
live_expected = {}
for run in ("A", "B"):
    got = rows(f"{BASE}/{run}_live1.log", live_re, 1)
    got.update(rows(f"{BASE}/{run}_live2.log", live_re, 1))
    got.update(rows(f"{BASE}/{run}_live3.log", live_re, 1))
    # rows() keyed only by arena collapses duplicates; parse again with index
    allrows = []
    for i in (1, 2, 3):
        t = pathlib.Path(f"{BASE}/{run}_live{i}.log").read_text(encoding="utf-8", errors="replace")
        allrows += live_re.findall(t)
    live_expected[run] = allrows
    eq(len(allrows), 6, f"{run} live sample count")
    for r in allrows:
        arena, alive, req, avg, mn, p1, eng, build, f1, f2, samples = r
        eq(alive, req, f"{run} live {arena} enemies")
        eq(samples, "720", f"{run} live {arena} samples")
        for v in (avg, p1.split(".")[0], mn.split(".")[0], build, f1, f2):
            need(v, f"live {run} {arena} sample")

# gate verdicts
for run in ("A", "B"):
    for i in (1, 2, 3):
        text = pathlib.Path(f"{BASE}/{run}_live{i}.log").read_text(encoding="utf-8", errors="replace")
        checks += 1
        if "=== LIVE GAMEPLAY GATE: PASS ===" not in text:
            errors.append(f"{run} live run {i} did not pass")
        checks += 1
        if text.count("LIVE_GATE 24x18 High avg>=140=true transition<50ms=true enemies=true") != 1:
            errors.append(f"{run} live run {i} 24x18 gate line missing/false")
        checks += 1
        if text.count("LIVE_GATE 40x30 High avg>=140=true transition<50ms=true enemies=true") != 1:
            errors.append(f"{run} live run {i} 40x30 gate line missing/false")

# --- RMSE samples
def fmt_rmse(v):
    return f"{v:,.2f}"
for run in ("A", "B"):
    tsv = pathlib.Path(f"{BASE}/{run}_rmse.tsv").read_text().splitlines()
    for line in tsv:
        name, rest = line.split("\t")
        abs_v = float(rest.split()[0])
        norm_v = float(rest.split("(")[1].split(")")[0]) * 100.0
        if name in ("01_start_room", "08b_boss_crypt", "04_firing", "00_menu", "00b_settings", "07_end_screen", "07b_ascension"):
            if abs_v == 0:
                need("| 0 |", f"RMSE {run} {name} zero")
            else:
                need(fmt_rmse(abs_v), f"RMSE {run} {name} absolute")
                need(f"{norm_v:.3f}%", f"RMSE {run} {name} normalised")

# AA summaries, counted from the TSVs rather than a hard-coded label
for run in ("A", "B"):
    vals = []
    for line in pathlib.Path(f"{BASE}/{run}_rmse_aa.tsv").read_text().splitlines():
        rest = line.split("	")[1]
        vals.append(float(rest.split()[0]))
    nonzero = sum(1 for v in vals if v > 0)
    zero = sum(1 for v in vals if v == 0)
    mx = max(vals)
    pct = mx / 65535.0 * 100.0
    if run == "A":
        need(f"{zero} captures at 0; {nonzero} at {mx:.2f} ({pct:.3f}%)", "Run A AA summary")
        need(f"AA {pct:.3f}% on {nonzero} of {len(vals)}", "Run A AA in section 6")
    else:
        need(f"all {len(vals)} at 0", "Run B AA summary")

# --- gate counts both runs
for run in ("A", "B"):
    for path, frag in [
        (f"{BASE}/{run}_validate.log", "=== 55 checks, 0 failures ==="),
        (f"{BASE}/{run}_smoke.log", "=== 346 checks, 0 failures ==="),
        (f"{BASE}/{run}_play.log", "=== 56 checks, 0 failures ==="),
    ]:
        text = pathlib.Path(path).read_text(encoding="utf-8", errors="replace")
        checks += 1
        if frag not in text:
            errors.append(f"MISSING gate {run}: {frag}")
    checks += 1
    if re.search(r"SCRIPT ERROR|Parse Error|^ERROR:", pathlib.Path(f"{BASE}/{run}_import.log").read_text(encoding="utf-8", errors="replace"), re.M):
        errors.append(f"{run} import log has errors")
    for cap in ("cap48", "cap48aa", "cap58", "cap58aa"):
        text = pathlib.Path(f"{BASE}/{run}_{cap}.log").read_text(encoding="utf-8", errors="replace")
        checks += 1
        if "capture failures=0" not in text:
            errors.append(f"{run} {cap} capture failures")

# capture counts
for run in ("A", "B"):
    eq(len(list(pathlib.Path(f"{BASE}/{run}/58").glob("*.png"))), 21, f"{run} normal PNGs")
    eq(len(list(pathlib.Path(f"{BASE}/{run}/aa58").glob("*.png"))), 15, f"{run} AA PNGs")
    eq(len(list(pathlib.Path(f"{BASE}/{run}/48").glob("*.png"))), 21, f"{run} 48m PNGs")
    eq(len(list(pathlib.Path(f"{BASE}/{run}/aa48").glob("*.png"))), 15, f"{run} 48m AA PNGs")

# --- retired figures before section 7
head, sep, tail = doc.partition("## 7. Superseded baselines")
if not sep:
    errors.append("MISSING section 7")
retired = [
    r"\b503\b", r"\b504\b", r"\b615\b", r"292,731", r"\b34\.5 ms\b",
    r"\b3\.449\b", r"\b3\.865\b", r"\b30\.07\b", r"\b14\.04\b", r"\b18\.69\b",
    r"\b25\.07\b", r"135\.09", r"1,241\.16", r"333\.32", r"1,196\.42",
    r"1\.894", r"0\.509", r"\b151/152\b", r"\b46/48\b",
]
for pat in retired:
    checks += 1
    if re.search(pat, head):
        errors.append(f"RETIRED FIGURE before section 7: {pat}")

# trusted markers
for frag in ["58.0", "SHIPPED_RANGE", "env_dungeon.tres", "527", "521", "408", "119", "106"]:
    need(frag, "reconciliation marker")

ladder = [
    "| Reference: pre-change 24×18 High, 8 enemies, 40 gibs, 64 decals | — | **510** |",
    "| All-enemies-visible pinned workload | **+11 (non-causal residual)** | **521** |",
    "| Add the 40-gib stress content | **+6 (measured)** | **527** |",
    "| −20% target (510 × 0.8) | — | **408** |",
    "| Gap from shipped to target | — | **−119** | 527 − 408 |",
    "| Hypothetical: remove the 40-gib stress | **−6 (measured)** | **521** |",
    "| Hypothetical: also merge torch posts | **−7 (measured)** | **514** |",
    "| Remaining gap after both hypothetical cuts | — | **−106** | 514 − 408 |",
]
for line in ladder:
    need(line, "510 ladder row")
need("explicitly non-causal", "non-causal residual label")

print(f"checks={checks} errors={len(errors)}")
for e in errors:
    print("FAIL:", e)
if errors:
    sys.exit(1)
print("A/B CAMPAIGN FIGURES AND RETAINED EXTRA LOGS VERIFIED (543 CARRIED FROM THE EARLIER AUDIT OBSERVATION; NO SEPARATE RETAINED LOG)")
