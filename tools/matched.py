"""Compare only the fixed paired 0.9 evaluation battery."""
import sys,json
from collections import defaultdict
from lab_report import trials,protocol

REFERENCE=dict(foodType='LC10a',threatType='LPLC2',flowType='T4a',turnType='DNa12',escapeType='DNp01',
               foodHz=104,threatHz=125,flowHz=35,turnGain=0.07,escapeGain=0.04,boostOnHz=18,boostOffHz=9,
               mouseInset=15,headSearchRadius=0.2)

def reference(c, neural):
    if neural!=REFERENCE:
        raise ValueError("Non-reference neural settings")
    for key,value in dict(body="snake",brake="none",decoder="bearing",input="periodic",
                          delayMs=60,size=1,maxTurn=3.2,stimulusSpeed=3,perturb="none").items():
        if c.get(key)!=value:
            raise ValueError("Modified "+key)
    if any(c.get(k) for k in ("silence","shared","openLoop","pulseMs","gapMs","isolated",
                              "visual","alternate","retina","coherent","spread","straight")):
        raise ValueError("Modified experimental protocol")

def matched(files):
    runs=defaultdict(dict)
    battery=set()
    cells=set()
    layout={110:(4,1,4),127:(6,2,5),144:(5.3,1.6,3.5),161:(7,2.4,5.5)}
    for f in files:
        for row,_ in trials(f):
            c=row["config"]
            reference(c,row["neuralConfig"])
            profile=c["dynamics"]
            if c["openLoop"] or profile not in ("legacy","exact"):
                raise ValueError("Expected closed-loop legacy/exact pairs")
            if layout.get(c["seed"]) != (c["distance"],c["offset"],c["speed"]):
                raise ValueError("Unexpected distance, eccentricity or speed")
            if c["durationMs"]!=3200 or c["exposureMs"]!=3200:
                raise ValueError("Wrong evaluation interval")
            fixed={k:v for k,v in c.items() if k not in ("seed","distance","offset","speed","mirror","scene","dynamics")}
            battery.add(json.dumps([row.get("schema",8),fixed,row["neuralConfig"]], sort_keys=True))
            cells.add((c["scene"],c["seed"],c["mirror"]))
            key=protocol(row,True)
            if profile in runs[key] or (c["scene"]=="frontal" and c["mirror"]):
                raise ValueError("Repeated trial or duplicate frontal mirror")
            runs[key][profile]=row
    for pair in runs.values():
        if len(pair)!=2:
            raise ValueError("Unpaired conditions")
    expected={(scene,s,m) for scene in ("frontal","trail","flank","crossing","wall")
              for s in layout for m in (False,True) if not (scene=="frontal" and m)}
    if len(battery)!=1 or cells!=expected:
        raise ValueError("Incomplete or mixed battery")
    return runs

def evaluate(files):
    pairs=matched(files)
    out=[]
    for scene in ("trail","frontal","flank","crossing","wall"):
        group=[x for x in pairs.values() if x["legacy"]["config"]["scene"]==scene]
        if not group: continue
        summary={"scene":scene,"n":len(group)}
        for profile in ("legacy","exact"):
            rows=[x[profile] for x in group]
            elapsed=sum(x["elapsedMs"] for x in rows)
            item=dict(mean_ms=round(elapsed/len(rows),1),distance=round(sum(x["travelled"] for x in rows)/len(rows),2),
                      silent_pct=round(100*sum(x["metrics"]["silent"] for x in rows)/sum(x["metrics"]["samples"] for x in rows),2))
            if scene=="trail":
                item.update(pickups=sum(x["collected"] for x in rows),per_second=round(1000*sum(x["collected"] for x in rows)/elapsed,3))
            else:
                item.update(contacts=sum("collision" in x for x in rows))
            summary[profile]=item
        if scene!="trail":
            for p in ("legacy","exact"):
                summary[p+"_only_hits"]=sum("collision" in x[p] and sum("collision" in r for r in x.values())==1 for x in group)
        out.append(summary)
    return out

if __name__=="__main__":
    print(json.dumps(evaluate(sys.argv[1:]),indent=2))
