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
                    assert all(x["trial"] == row["trial"] for x in samples)
                    assert len(samples) == row["metrics"]["samples"]
                yield row, samples
                samples = []
            else:
                samples.append(row)
    if samples:
        raise ValueError(f"{filename}: incomplete final trial")

def mode(c):
    return "+".join(x for x in ("visual" if c["visual"] else "reference",
        "spread" if c["spread"] else "", "retina" if c.get("retina") else "",
        c.get("body","snake"),c.get("decoder","bearing"),c.get("brake","none"),
        "isolated" if c.get("isolated") else "") if x)

def report(files):
    groups = defaultdict(list)
    for file in files:
        for r, _ in trials(file):
            c = r["config"]
            groups[(c["seed"],c["openLoop"],mode(c),c["delayMs"])].append(r)
    print("seed open mode delay n collisions mean_ms collected silent_pct active_small_pct correct/eligible onset_ms median_x collisions_by_scene")
    for k,rows in groups.items():
        m = [r["metrics"] for r in rows]
        total = sum(t["samples"] for t in m)
        small = sum(t["cancellations"] for t in m)
        silent = sum(t["silent"] for t in m)
        correct = sum(t.get("firstSide") == t["expectedSide"] for t in m if "expectedSide" in t)
        eligible = sum("expectedSide" in t for t in m)
        latencies = [t["correctOnsetMs"] for t in m if "correctOnsetMs" in t]
        hits = [r["config"]["scene"]+("-" if r["config"]["mirror"] else "+") for r in rows if "collision" in r]
        print(*k, len(rows),len(hits),round(mean(r["elapsedMs"] for r in rows)),
              sum(r["collected"] for r in rows),round(100*silent/total,1),round(100*small/total,1),
              f"{correct}/{eligible}",median(latencies) if latencies else "-",round(median(r["simulationPerWallSecond"] for r in rows),2),",".join(hits))
if __name__ == "__main__":
    report(sys.argv[1:])
