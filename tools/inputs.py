"""Summarize signed one-hop weights in the local v783 model, by target and side."""
from collections import defaultdict
import csv
import mmap
import struct
import sys

def inspect(packed, groups):
    _, _, n, edges, *offsets = struct.unpack_from("<4I19Q", packed)
    if (n, edges) != (139255, 19773733):
        raise ValueError("Requires the complete v783 model")
    def view(index, fmt, count):
        start = offsets[index]
        return memoryview(packed)[start:start + count * struct.calcsize(fmt)].cast(fmt)
    row = view(0, "I", n+1)
    source = view(1, "I", edges)
    weight = view(2, "f", edges)
    root = view(8, "Q", n)
    side = view(7, "B", n)
    labels = {}
    for record in csv.DictReader(groups):
        i = int(record["row"])
        if i in labels or root[i] != int(record["rootID"]) or ("left", "right")[side[i]] != record["side"]:
            raise ValueError("Audit does not match model")
        labels[i] = (record["group"], record["side"])
    out = csv.writer(sys.stdout)
    out.writerow(["target","side","targetRow","source","sourceSide","edges","positive","negative"])
    for target, label in labels.items():
        if not label[0].startswith(("DN", "CB")):
            continue
        counts = defaultdict(lambda:[0,0.0,0.0])
        for j in range(row[target], row[target+1]):
            for key in (("all","both"), labels.get(source[j])):
                if key is None:
                    continue
                item = counts[key]
                item[0] += 1
                item[1 if weight[j] >= 0 else 2] += weight[j]
        for name, (count, pos, neg) in sorted(counts.items()):
            out.writerow([*label,target,*name,count,round(pos,4),round(neg,4)])

if __name__ == "__main__":
    with open(sys.argv[1], "rb") as data, open(sys.argv[2], newline="") as groups:
        with mmap.mmap(data.fileno(), 0, access=mmap.ACCESS_READ) as packed:
            inspect(packed, groups)
