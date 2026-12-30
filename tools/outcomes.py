"""One line per matched pair. Protocol changes other than shared transduction fail."""
import json, sys
from math import hypot, floor, pi
from lab_report import trials, protocol

def measure(r,t):
    if not t or len(t)*20 != r['elapsedMs'] or any(x['ms']!=20*(i+1) for i,x in enumerate(t)):
        raise ValueError('Incomplete 20 ms trace')
    cfg=r['neuralConfig']
    if (cfg['turnType'],cfg['escapeType'])!=('DNa12','DNp01'):
        raise ValueError('Expected baseline descending readout')
    def cancellation(x):
        # Before tanh, with the same DNp01 deadband as the production decoder.
        l,r=x['turnHz']
        left,right=x['escapeHz']
        a=(r-l)*cfg['turnGain']
        b=(left-right-max(-6,min(6,left-right)))*cfg['escapeGain']
        return a*b<0 and abs(a+b)<0.25*(abs(a)+abs(b))
    def descending(x):
        return sum(sum(x['state'][k][::6]) for k in ('DNa12','DNp01'))
    spiking=[x for x in t if descending(x)]
    return dict(hit='collision' in r,ms=r['elapsedMs'],food=r['collected'],
        rate=round(1000*r['collected']/r['elapsedMs'],3),
        clearance=r.get('clearance'),path=r['travelled'],
        progress=round(hypot(*t[-1]['position']),3),
        rotations=round(r['heading']/(2*pi),3),
        cells=len({tuple(map(floor,x['position'])) for x in t}),
        onset=r['metrics'].get('onsetMs'),motor_spikes=sum(map(descending,t)),
        near_cancellations=sum(map(cancellation,t)),
        zero_spike_batches=len(t)-len(spiking),
        small_decode_while_spiking=sum(abs(x['beforeMotorFilter'])<0.025 for x in spiking))

def comparisons(files):
    groups={}
    for path in files:
        for r,t in trials(path):
            c=r['config'].copy()
            mode='shared' if c.pop('shared') else 'reference'
            if c['openLoop'] or c['exposureMs']!=c['durationMs'] or c['visual'] or c['silence']:
                raise ValueError('Wrong task')
            key=protocol(dict(r,config=c))
            entry=groups.setdefault(key,{})
            if mode in entry: raise ValueError('Repeated condition')
            entry[mode]=measure(r,t)
    if not groups or any(len(x)!=2 for x in groups.values()): raise ValueError('Missing pair')
    for key,pair in groups.items():
        yield dict(protocol=json.loads(key),**pair)

if __name__=='__main__':
    for row in comparisons(sys.argv[1:]): print(json.dumps(row))
