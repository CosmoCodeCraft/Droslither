"""Summarise lab JSONL streams without mixing experimental conditions."""
from collections import defaultdict
import json
from statistics import mean, median
import sys

def trials(filename):
    samples = []
    with open(filename) as file:
        for line in file:
            row = json.loads(line)
            if "config" in row:
                if samples:
                    if len(samples)!=row["metrics"]["samples"] or any(x["trial"]!=row["trial"] for x in samples):
                        raise ValueError("Mismatched trace or trial length")
                yield row, samples
                samples = []
            else:
                samples.append(row)
    if samples:
        raise ValueError(f"{filename}: incomplete final trial")

def mode(c):
    return "+".join(x for x in (c.get("dynamics","legacy"),c.get("input","periodic"),"edges" if c.get("coherent") else "", "visual" if c["visual"] else ("shared" if c.get("shared") else "reference"),
        "spread" if c["spread"] else "", "retina" if c.get("retina") else "",
        c.get("body","snake"),c.get("decoder","bearing"),c.get("brake","none"),
        "removed" if c.get("silence") else "", "isolated" if c.get("isolated") else "") if x)

def protocol(r, pair=False):
    """Include future fields by default. Only dynamics differs within a pair."""
    c = dict(r["config"])
    if pair:
        c.pop("dynamics", None)
    if not r.get("neuralConfig"):
        raise ValueError("Missing neural settings")
    return json.dumps([r.get("schema",8),c,r["neuralConfig"]], sort_keys=True, separators=(",",":"))

def report(files):
    groups = defaultdict(list)
    for file in files:
        for r, _ in trials(file):
            groups[protocol(r)].append(r)
    for key,rows in groups.items():
        r=rows[0]
        ms=sum(x["elapsedMs"] for x in rows)
        n=sum(x["metrics"]["samples"] for x in rows)
        print(json.dumps(dict(protocol=json.loads(key),runs=len(rows),
            contacts=sum("collision" in x for x in rows),mean_ms=ms/len(rows),
            pickups_per_s=1000*sum(x["collected"] for x in rows)/ms,
            silent_fraction=sum(x["metrics"]["silent"] for x in rows)/n,
            median_compute_ratio=median(x["simulationPerWallSecond"] for x in rows))))
if __name__ == "__main__":
    report(sys.argv[1:])
