"""Build a passive, local readout index. Never rewrite the simulator's packed labels."""
import csv
import hashlib
import json
import mmap
from pathlib import Path
import struct
import sys

model, table, destination = map(Path, sys.argv[1:4])
expected = json.loads(model.with_suffix(".json").read_text())["input_sha256"]["annotations-783.tsv"]
if hashlib.sha256(table.read_bytes()).hexdigest() != expected:
    raise SystemExit("Annotation digest differs from the model manifest")
names = "LPLC1 CB2102 CB2712 DNp09 DNp71 LC10a LC4 LPLC2 DNa12 DNa01 DNa02 DNg13 DNp01 DNp02 DNp11 DNp03 T4a T4b T4c T4d T5a T5b T5c T5d".split()
groups = {name: [[], []] for name in names}
with model.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as packed:
    _, _, n, e, *offsets = struct.unpack_from("<4I19Q", packed)
    if (n,e) != (139255,19773733):
        raise SystemExit("Unexpected packed model")
    roots = {struct.unpack_from("<Q", packed, offsets[8]+8*i)[0]:i for i in range(n)}
    if len(roots) != n:
        raise SystemExit("Duplicate packed root ID")
    seen = set()
    audit = []
    with table.open(newline="") as rows:
        for r in csv.DictReader(rows, delimiter="\t"):
            name = r["cell_type"] or r["hemibrain_type"]
            if name not in groups:
                continue
            index = roots[int(r["root_id"])]
            side = ("left","right").index(r["side"])
            if packed[offsets[7]+index] != side or index in seen:
                raise SystemExit("Duplicate or inconsistent passive readout")
            seen.add(index)
            groups[name][side].append(index)
            audit.append([name, r["side"], r["root_id"], index, r["cell_type"], r["hemibrain_type"]])
for name, pair in groups.items():
    if not all(pair) or (name.startswith("DN") and list(map(len,pair)) != [1,1]):
        raise SystemExit(f"Incomplete bilateral group {name}")
if "--audit" in sys.argv[4:]:
    output = csv.writer(sys.stdout)
    output.writerow(["group","side","rootID","row","cell_type","hemibrain_type"])
    output.writerows(sorted(audit))
destination.write_text(json.dumps(groups, sort_keys=True))
