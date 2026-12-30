"""Pulse-wise state diagnostics. One row per group and presentation."""
import sys,csv
from statistics import mean
from itertools import groupby
from lab_report import trials
def records(summary,rows):
    for on,block in groupby(rows,key=lambda x:x['stimulusOn']):
        part=list(block)
        if not part or 'state' not in part[0]:
            raise ValueError('Needs 0.9 --trace')
        for group in sorted(part[0]['state'].keys()-{'network'}):
            cells=[r['state'][group] for r in part]
            rates=[r['populationsHz'][group] for r in part]
            at=part[0]['ms']-20
            delay=next((20*i+min(t for t in (x[2],x[8]) if t) for i,x in enumerate(cells) if x[2] or x[8]),'')
            yield [summary['trial'],at,int(on),group,sum(x[0]+x[6] for x in cells),
                sum(x[1]+x[7] for x in cells),delay,mean((l+r)/2 for l,r in rates),
                mean(r-l for l,r in rates),mean((x[3]+x[9])/2 for x in cells),
                mean((x[4]+x[10])/2 for x in cells),mean(x['steering'] for x in part),
                sum(x['state']['network'][0]-x['state']['network'][1] for x in part)]
if __name__=='__main__':
    writer=csv.writer(sys.stdout)
    writer.writerow('file trial start_ms on group spikes events first_ms common_Hz RminusL_Hz mean_mV mean_g_mV turn outside_driven_spikes'.split())
    for path in sys.argv[1:]:
        for s,rows in trials(path):
            for row in records(s,rows):
                writer.writerow([path]+[round(x,4) if isinstance(x,float) else x for x in row])
