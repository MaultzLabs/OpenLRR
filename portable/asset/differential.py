#!/usr/bin/env python3
"""Exercise the asset test CLI against locally supplied ProPackED v1.8."""
import argparse
import random
import subprocess
import tempfile
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("asset_test", type=Path)
    parser.add_argument("propack", type=Path)
    args = parser.parse_args()
    asset_test, propack = args.asset_test.resolve(), args.propack.resolve()
    random_bytes = random.Random(57142)
    checks = 0
    with tempfile.TemporaryDirectory(prefix="openlrr-rnc-") as tmp:
        root = Path(tmp)
        source = root / "input.bin"
        encoded, oracle_output = root / "encoded.bin", root / "restored.bin"
        for size in (3072, 12287, 12288, 12289, 24579, 100000, 500000, 3133440, 3145728, 3145729):
            motif = bytes(random_bytes.randrange(20, 250) for _ in range(2333)) + b"ROCK"*23 + b"\x1c"*500
            expected = (motif * ((size + len(motif) - 1) // len(motif)))[:size]
            source.write_bytes(expected)
            for method in (1, 2):
                print(f'{size=}, {method=}', flush=True)
                for path in (encoded, oracle_output):
                    path.unlink(missing_ok=True)
                subprocess.run([propack, "p", source.name, encoded.name, f"-m={method}"], cwd=root, check=True,
                               stdout=subprocess.DEVNULL)
                subprocess.run([propack, "u", encoded.name, oracle_output.name], cwd=root, check=True,
                               stdout=subprocess.DEVNULL)
                if oracle_output.read_bytes() != expected:
                    raise ValueError(f"Oracle failed its own round trip: {size=}, {method=}")
                subprocess.run([asset_test, encoded, oracle_output], cwd=root, check=True)
                checks += 1
    print(f"Both decoders agreed on {checks} streams.")


if __name__ == "__main__":
    main()
