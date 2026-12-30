"""Analyse repeated probes. Keep the two mirror directions separate."""
from statistics import mean
from lab_report import trials, mode
import sys

for filename in sys.argv[1:]:
    print(filename)
    print("scene mirror mode | peak mean(L,R) Hz | pulse: mean steering, pre/post filter onset (ms), silent samples")
    for summary, rows in trials(filename):
        c = summary['config']
        def peak(group):
            return max(mean(x["populationsHz"][group]) for x in rows)
        print(c['scene'],int(c['mirror']),mode(c).split('+snake')[0],end=' | ')
        for name in ("LPLC1","CB2102","CB2712","DNp09","DNp71","DNp03","DNa02"):
            print(name,round(peak(name),1),end=' ')
        size = c['pulseMs']//20 or len(rows)
        gap=c.get('gapMs',0)//20 or size
        for start in range(0,len(rows),size+gap):
            if not rows[start]['stimulusOn']: continue
            segment=rows[start:start+size]
            def onset(key):
                return next(((j+1)*20 for j,x in enumerate(segment) if abs(x[key])>=0.16),'-')
            silent=sum(max(x["turnHz"]+x["escapeHz"])<1 for x in segment)
            print('|',round(mean(x["steering"] for x in segment),3),onset("beforeMotorFilter"),onset("steering"),silent,end=' ')
        print()
