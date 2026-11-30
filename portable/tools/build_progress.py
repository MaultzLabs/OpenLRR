#!/usr/bin/env python3
"""Generate the live game-system dashboard and address indexes."""
import argparse
import csv
import io
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from function_board import ROOT, board, csv_text
from compare_recovery import INDEX

PORT = ROOT / "portable"
DIR = PORT / "progress"
GROUPS = {
    "assets": ("Asset loading & formats", "WWAD/RNC, WAV and atlas BMP loading/caching tested on Linux; original archive parity and live rendering still need proof.",
               "Wad File Config BMP Bmp Image Compress RNC Rnc Lws Lwo Mesh Animation Flic Detail Loader LoadSaveLoad"),
    "terrain": ("Terrain, fog & resources", "Coordinate, height, wall, foundation, texture and water math tested; retail mesh and rendering not wired.",
                "Map3D Map3d Map Surface World Water Roof Erode Fallin RockFall DynamicPM CryOre Block Fog LightEffects"),
    "raiders": ("Raiders, simulation & jobs", "AI priorities and an isolated drill/collect/deposit loop tested. Autonomous scheduling and the retail map connection are not integrated.",
                 "AITask AIPriority AI Priorities LegoObject Object LiveObject LegoGameTeleporter Teleporter Route Routing Collision Bubble DamageFont"),
    "buildings": ("Buildings, power & upgrades", "Power-grid traversal tested; placement, build queues, upgrades and production not integrated.",
                   "Building Construction Resource Power Upgrade Dependencies Fence ElectricFence SelectPlace"),
    "vehicles": ("Vehicles, creatures & combat", "Vehicle pose and wheel math tested; vehicles, monsters and combat not integrated.",
                  "Vehicle Creature Spider SpiderWeb RockMonster Weapon Weapons Projectile SmallSpider Slug Flocks"),
    "missions": ("Levels, scripts & campaign", "PTL and standalone Level01 map loading tested on synthetic archives; retail startup, NERPs and saves are not connected.",
                 "PTL Ptl NERPs NERPS NERPsRuntime NERP Level Objective Objectives Mission Game GameState ObjectRecall Save SaveGame"),
    "interface": ("Menus, HUD, controls & radar", "Swift reference only for tested UI pieces. No standalone C++ player interface.",
                  "FrontEnd Interface Advisor Panel Radar RadarMap Reward Input Keys Keyboard Pointer Info HelpWindow TextMessage TextMessages Text ObjInfo Menu Dialog"),
    "presentation": ("Camera, graphics & audio", "PCM parsing tested; no standalone Apple Silicon renderer, mixer or interactive camera.",
                     "Camera LegoCamera Viewport Container DirectDraw Direct3D Draw Fonts Font Material Materials Movie Video Sound Sound3D SFX Sfx Effect Effects Smoke Graphics"),
    "core": ("Engine, platform & utilities", "Portable CMake, deterministic random and isolated test harnesses; Mac application boot not verified.",
             "Main Init Memory Maths Error Errors Util Random rand srand Time SoftwareRender FileIO ContainerList"),
    "unclassified": ("Other / not yet classified", "All remaining names stay visible. A missing mapping is not a completed feature.", ""),
}
CHECKS = [
    ("Original archives and level", "Boot the adopted native beta with owned retail resources and reach Driller Night without Wine."),
    ("Playable mission loop", "Display the level and HUD, accept controls, drill, collect, deposit and reach the real mission objective."),
    ("Victory, save and next mission", "Save to an isolated profile, restart, reload, and confirm actual unlock without scripted completion shortcuts."),
    ("Full campaign and game systems", "Verify every mission and supported game system on Apple Silicon, including menus, creatures, vehicles, construction, audio and saves."),
]
TRACK = ("portable_cpp", "portable_compile", "regression_tests", "arm64_compile", "engine_integration", "original_behavior")
SOURCE = {"recovered_body":"C++ body", "address_binding":"Windows binding", "signature_only":"Signature", "-":"No match"}
HEADERS = ("address", "original_symbol", "source_status", "cpp_operation", "linux_compile",
           "regression_test", "arm64_compile", "game_integration", "retail_behavior", "evidence")


def group_for(symbol, source):
    if symbol.startswith(("Lego_LoadMap", "Lego_LoadPreDug", "Lego_LoadTerrain", "Lego_LoadCryOre", "Lego_LoadPath", "Lego_LoadBlockPointers")):
        return "terrain"
    if symbol.startswith("Lego_LoadLevel"):
        return "missions"
    names = [symbol, source.get("original_function", "").rsplit("::", 1)[-1]]
    for loc in source.get("source_locations", "").split(";"):
        if loc:
            names.append(Path(loc.rsplit(":", 1)[0]).stem)
    for name in names:
        for k, (_, _, prefixes) in GROUPS.items():
            if any(name == p or name.startswith(p + "_") for p in prefixes.split()):
                return k
    paths = source.get("source_locations", "")
    for needle, k in (("/mission/", "missions"), ("/frontend/", "interface"), ("/interface/", "interface"),
                      ("/object/", "raiders"), ("/world/", "terrain"), ("/audio/", "presentation"),
                      ("/gfx/", "presentation"), ("/drawing/", "presentation"), ("/engine/", "core")):
        if needle in paths:
            return k
    return "unclassified"


def generate():
    raw = board(ROOT)["function-board.csv"]
    local = {r["address"]:r for r in csv.DictReader(io.StringIO(raw))}
    original = list(csv.DictReader(io.StringIO(INDEX.read_text(encoding="utf-8"))))
    bins = defaultdict(list)
    for symbol in original:
        address, name = symbol["address"], symbol["original_symbol"]
        source = local.get(address, {})
        row = (address, name, SOURCE[source.get("source_availability", "-")],
               *(source.get(f, "unknown") for f in TRACK), source.get("evidence", ""))
        bins[group_for(name, source)].append(row)
    total = len(original)
    agg = Counter()
    markdown = ["# OpenLRR: Game-to-C++ progress", "",
        "One row per documented original executable address. Use a system link to inspect its functions and evidence.",
        "Missing evidence means **unverified**, not necessarily that no prototype exists.", "",
        "The active native base is now [lrr-portable beta3](../../UPSTREAM-ADOPTION.md). The counts below are for OpenLRR’s earlier independent C++ work; upstream evidence uses a different original executable and is tracked separately.", "",
        "## Current coverage", "",
        "| Game system / function list | Indexed | Recovered bodies | C++ implemented | C++ partial | Linux compiled | ARM64 verified | In C++ game | Retail verified |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    artifacts = {}
    for slug, (label, _, _) in GROUPS.items():
        rows = bins[slug]
        c = [len(rows), sum(r[2]=="C++ body" for r in rows), sum(r[3]=="yes" for r in rows),
             sum(r[3]=="partial" for r in rows), sum(r[4]=="yes" for r in rows),
             sum(r[6]=="yes" for r in rows), sum(r[7]=="yes" for r in rows), sum(r[8]=="yes" for r in rows)]
        agg.update(dict(enumerate(c)))
        markdown.append(f"| [{label}](functions/{slug}.csv) | " + " | ".join(map(str,c)) + " |")
        artifacts[f"functions/{slug}.csv"] = csv_text(HEADERS, rows)
    assert agg[0] == total
    markdown.extend(["| **Total** | " + " | ".join(str(agg[k]) for k in range(8)) + " |", "",
      f"**Source recovery:** {agg[1]:,}/{total:,} ({agg[1]/total:.1%}). **Standalone operation coverage:** {agg[2]:,}/{total:,} implemented ({agg[2]/total:.1%}), plus {agg[3]} partial.",
      "Neither number represents how much of the game is playable. Only tested whole-game milestones count below.", "",
      "## What the C++ build can do", ""])
    for label, description, _ in GROUPS.values():
        markdown.append(f"- **{label}:** {description}")
    markdown += ["", "## Playable milestones", "", "All four still require owned-data acceptance on Apple Silicon. The beta’s Linux fixture tests and the separate Swift playtest are reference evidence only.", ""]
    markdown += [f"- [ ] **{title}:** {description}" for title, description in CHECKS]
    days = json.loads((DIR / "daily.json").read_text(encoding="utf-8"))
    if not days or [d["date"] for d in days] != sorted({d["date"] for d in days},reverse=True):
        raise ValueError("Daily entries must have unique dates in descending New York date order")
    markdown += ["", "## Daily ledger (New York time)", ""]
    for x in days:
        markdown += [f"### {x['date']}", "", *[f"- {item}" for item in x["items"]], ""]
    markdown += ["## Sources and history", "",
       "- [Published original index](../original-functions.csv) and [per-function C++ evidence](../function-evidence.csv).",
       "- [October-to-now history](../HISTORY.md) and [pull request register](../history-prs.csv).",
       "- [Reproduce the complete comparison](../README.md#master-function-board) and [active integration draft](https://github.com/MaultzLabs/OpenLRR/pull/111).",
       "",
       "System assignment uses original names and recovered source locations. The published upstream Masterpiece index is a fixed documented baseline, not proof that every executable entry point was discovered.", ""]
    artifacts["README.md"] = "\n".join(markdown)
    return artifacts


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true", help="Fail if committed views are not regenerated.")
    args = ap.parse_args()
    stale = []
    for name, content in generate().items():
        path = DIR / name
        encoded = content.encode("utf-8")
        if args.check:
            if not path.is_file() or path.read_bytes() != encoded:
                stale.append(name)
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(encoded)
    if stale:
        ap.exit(1, "Stale dashboard: " + ", ".join(stale) + "\nRun python3 portable/tools/build_progress.py and commit the result.\n")


if __name__ == "__main__":
    main()
