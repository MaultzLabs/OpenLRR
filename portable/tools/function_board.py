#!/usr/bin/env python3
"""Index original-address function annotations; never infer port/test completion."""
import argparse
import csv
import hashlib
import io
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
IMAGE_BASE = 0x00400000
TEXT_START, TEXT_END = 0x00401000, 0x0049E0B5
MARK = re.compile(r"<LegoRR\.exe\s+@(?:0x)?([0-9a-f]{8})>", re.I)
IDENT = r"[A-Za-z_]\w*(?:::[A-Za-z_]\w*)*"
CALL = re.compile(r"(" + IDENT + r")\s*\(")
MACRO = re.compile(r"#define\s+([A-Za-z_]\w*)\s+.*\(__\w+\s*\*")
NOINLINE = re.compile(r"(\b(?:[A-Za-z_]\w*::)*)noinline\(\s*(" + IDENT + r")\s*\)")
SKIP = {"__declspec", "static_assert", "assert_sizeof", "assert_offsetof", "alignas"}
PORT_FIELDS = ("portable_cpp", "windows_dependencies_removed", "portable_compile",
               "regression_tests", "arm64_compile", "engine_integration", "original_behavior")
FIELDS = ("address", "original_function", "aliases", "source_availability",
          "decompilation", *PORT_FIELDS, "evidence", "source_locations")


def scan(root):
    found = defaultdict(list)
    unresolved = []
    for path in sorted((root / "src/openlrr").rglob("*")):
        if path.suffix.lower() not in {".cpp", ".h", ".hpp", ".c"}:
            continue
        lines = path.read_text(encoding="utf-8-sig", errors="replace").splitlines()
        for i, line in enumerate(lines):
            address = MARK.search(line)
            if not address:
                continue
            loc = f"{path.relative_to(root).as_posix()}:{i + 1}"
            following = lines[i + 1:i + 5]
            if not following:
                continue
            decl = following[0].strip()
            if decl.startswith("//"):
                decl = decl[2:].lstrip()
            if not TEXT_START <= int(address[1], 16) < TEXT_END:
                unresolved.append((address[1].lower(), loc, decl))
                continue
            macro = MACRO.match(decl)
            if macro:
                found[address[1].lower()].append((macro[1], "address_binding", loc))
                continue
            code = NOINLINE.sub(r"\1\2", decl.split("//", 1)[0])
            # Discard data bindings, callback-valued declarations and macro-only lines.
            candidate = CALL.search(code)
            if (not candidate or code.startswith("#") or "=" in code[:candidate.start()]
                    or candidate[1] in SKIP):
                unresolved.append((address[1].lower(), loc, decl))
                continue
            name = candidate[1]
            actual_decl = not following[0].lstrip().startswith("//")
            tail = " ".join([code] + [item.strip().split("//", 1)[0] for item in following[1:]])
            # A fixed-address inline forwarding function has a body, but it is not
            # recovered implementation. Comments and fixed address bindings cannot qualify.
            first_brace, first_semi = tail.find("{"), tail.find(";")
            has_body = actual_decl and first_brace >= 0 and (first_semi < 0 or first_brace < first_semi)
            if has_body:
                body_excerpt = tail[first_brace:]
                direct_call = re.search(r"0x" + address[1] + r"\s*\)\s*\(", body_excerpt, re.I)
                status = "address_binding" if direct_call else "recovered_body"
            else:
                status = "signature_only"
            found[address[1].lower()].append((name, status, loc))
    return found, unresolved


def csv_text(columns, rows):
    stream = io.StringIO(newline="")
    w = csv.writer(stream, lineterminator="\n")
    w.writerow(columns)
    w.writerows(rows)
    return stream.getvalue()


def board(root):
    functions, unresolved = scan(root)
    evidence_path = root / "portable/function-evidence.csv"
    with evidence_path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if tuple(reader.fieldnames or ()) != ("address", *PORT_FIELDS, "evidence"):
            raise ValueError("Unexpected evidence columns")
        evidence = {}
        for row in reader:
            key = row["address"].lower().removeprefix("0x")
            if key not in functions or key in evidence or not row["evidence"].strip():
                raise ValueError(f"Unknown/duplicate address or missing evidence: {row['address']}")
            if any(row[field] not in {"unknown", "no", "partial", "yes", "not_applicable"}
                   for field in PORT_FIELDS):
                raise ValueError(f"Invalid verification field for {row['address']}")
            evidence[key] = row

    rows = []
    counts = Counter()
    rank = {"signature_only": 0, "address_binding": 1, "recovered_body": 2}
    for address, occurrences in sorted(functions.items()):
        name, availability, _ = max(occurrences, key=lambda o: (rank[o[1]], "::" in o[0], o[0]))
        counts[availability] += 1
        aliases = ";".join(sorted({o[0] for o in occurrences} - {name}))
        locations = ";".join(sorted({o[2] for o in occurrences}))
        recorded = evidence.get(address, {})
        rows.append(("0x" + address, name, aliases, availability,
                     "body_present" if availability == "recovered_body" else "not_established",
                     *(recorded.get(field, "unknown") for field in PORT_FIELDS),
                     recorded.get("evidence", ""), locations))
    print(f"{len(rows)} annotated function addresses: "
          + ", ".join(f"{counts[k]} {k}" for k in rank)
          + f"; {len(unresolved)} other annotations for audit; {len(evidence)} manual evidence rows.")
    return {
        "function-board.csv": csv_text(FIELDS, rows),
        "unclassified-annotations.csv": csv_text(
            ("address", "source_location", "following_line"),
            (("0x" + key, location, line) for key, location, line in unresolved)),
    }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    mode = p.add_mutually_exclusive_group(required=True)
    mode.add_argument("--output-dir", type=Path, help="write full generated CSVs here")
    mode.add_argument("--check", action="store_true", help="reject a stale inventory lock")
    mode.add_argument("--refresh-lock", action="store_true", help="re-pin after reviewing inventory changes")
    args = p.parse_args()
    generated = board(ROOT)
    lock = json.dumps({name: hashlib.sha256(data.encode("utf-8")).hexdigest()
                       for name, data in sorted(generated.items())}, indent=2) + "\n"
    lock_path = ROOT / "portable/function-board.lock"
    if args.check and (not lock_path.is_file() or lock_path.read_bytes() != lock.encode()):
        p.exit(1, "Inventory changed: inspect generated reports, then run --refresh-lock.\n")
    if args.refresh_lock:
        lock_path.write_bytes(lock.encode())
    if args.output_dir:
        args.output_dir.mkdir(parents=True, exist_ok=True)
        for name, data in generated.items():
            (args.output_dir / name).write_bytes(data.encode("utf-8"))


if __name__ == "__main__":
    main()
