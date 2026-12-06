"""Join marked FlyWire positions to the simulator by root ID."""
import csv
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

import numpy as np
import pyarrow.feather as feather

cache = Path(sys.argv[1])
with (cache / "flywire.bin").open("rb") as model:
    magic, version, neurons, edges, *offsets = struct.unpack("<4I19Q", model.read(168))
    if magic != 0x53594C46 or version != 1:
        raise ValueError("Invalid FlySim file")
    model.seek(offsets[2])
    weights = np.fromfile(model, dtype="<f4", count=edges)
    model.seek(offsets[8])
    ids = np.fromfile(model, dtype="<u8", count=neurons)

positions = {}
with gzip.open(cache / "coordinates.csv.gz", "rt") as source:
    for record in csv.DictReader(source):
        position = tuple(map(int, re.findall(r"-?\d+", record["position"])))
        if len(position) == 3:
            # Keep one real annotated location for each root, without averaging.
            positions.setdefault(int(record["root_id"]), position)
rows = np.array([i for i, root in enumerate(ids) if int(root) in positions], dtype="<u4")
xyz = np.array([positions[int(ids[i])] for i in rows], dtype=np.float32)
if neurons != 139_255 or len(xyz) != neurons:
    raise ValueError(f"Unexpected anatomical coverage: {len(xyz)}")
xyz = (xyz - (xyz.min(axis=0) + xyz.max(axis=0)) / 2) / 1e5
xyz[:, 1] *= -1
cloud = np.empty(len(rows), dtype=[("row", "<u4"), ("xyz", "<f4", (3,))])
cloud["row"], cloud["xyz"] = rows, xyz
cloud.tofile(cache / "points.bin.part")
(cache / "points.bin.part").replace(cache / "points.bin")

table = feather.read_table(cache / "connections.feather", columns=["syn_count"])
counts = table.column("syn_count").to_numpy()
if len(counts) != edges:
    raise ValueError("Packed model edge count differs from the input table")
inputs = ("connections.csv.gz", "annotations-783.tsv", "coordinates.csv.gz")
hashes = {}
for name in inputs:
    with (cache / name).open("rb") as source:
        hashes[name] = hashlib.file_digest(source, "sha256").hexdigest()
stats = {"release": "FlyWire FAFB v783", "neurons": neurons, "edges": edges,
         "synapses": int(counts.sum(dtype=np.int64)), "mapped_points": len(rows),
         "zero_weight_pairs": int(np.count_nonzero(weights == 0)),
         "input_sha256": hashes}
(cache / "flywire.json").write_text(json.dumps(stats, indent=2) + "\n")
print(json.dumps(stats, ensure_ascii=False))
