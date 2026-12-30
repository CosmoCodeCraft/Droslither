"""Summarize matched flow and experimental boost trials with actual applied rates."""
import json
from pathlib import Path
from statistics import median, quantiles
import sys
from lab_report import protocol, trials

def results(root):
    pairs = {}
    conditions = {'baseline': (None,None), 'motion': (2,None), 'pulse': (2,True)}
    totals = {key:dict(trials=0, contacts=0, pickups=0, elapsedMs=0, flowActiveBatches=0,
                      sampledBatches=0, pulseBatches=0, boostExecutedBatches=0,
                      sceneContacts={}, scenePickups={}) for key in conditions}
    for path in sorted(root.glob('*-*.jsonl')):
        kind = path.stem.split('-')[0]
        if kind not in conditions:
            continue
        row = totals[kind]
        for summary, trace in trials(path):
            c = summary['config'].copy()
            observed = c.pop('motionOnset',None),c.pop('boostExperiment',None)
            if observed != conditions[kind] or not c['shared'] or c['dynamics']!='exact' or not trace:
                raise ValueError(f'Unexpected trial in {path.name}')
            key = protocol(dict(summary,config=c))
            existing = pairs.setdefault(key,set())
            if kind in existing:
                raise ValueError('Duplicate condition')
            existing.add(kind)
            scene = c['scene']
            hit = int('collision' in summary)
            row['sceneContacts'][scene] = row['sceneContacts'].get(scene,0) + hit
            row['scenePickups'][scene] = row['scenePickups'].get(scene,0) + summary['collected']
            row['trials'] += 1
            row['contacts'] += hit
            row['pickups'] += summary['collected']
            row['elapsedMs'] += summary['elapsedMs']
            row['sampledBatches'] += len(trace)
            row['flowActiveBatches'] += sum(max(t['appliedHz'][2])>0 for t in trace)
            row['pulseBatches'] += sum(t['experimentalBoost'] for t in trace)
            row['boostExecutedBatches'] += sum(t.get('executed',{}).get('speedFraction',1)>1 for t in trace)
            row.setdefault('_throughput',[]).append(summary['simulationPerWallSecond'])
            row.setdefault('_timing',[]).extend(t['metalMs'] for t in trace)
            if 'onsetMs' in summary['metrics']:
                row.setdefault('_onset',[]).append(summary['metrics']['onsetMs'])
    if len(pairs) != 36 or any(conditions.keys()!=pair for pair in pairs.values()):
        raise ValueError('Incomplete conditions')
    for row in totals.values():
        row['medianLabRealtimeRatio'] = round(median(row.pop('_throughput')),3)
        values = row.pop('_timing')
        row['medianMetalMs'] = round(median(values),3)
        row['p95MetalMs'] = round(quantiles(values,n=20)[18],3)
        row['medianResponseMs'] = median(row.pop('_onset'))
    repeated = {}
    for summary, trace in trials(root/'repeated.jsonl'):
        c = summary['config']
        if (c['openLoop'],c['motionOnset'],c['pulseMs'],c['gapMs'],c['durationMs']) != (True,2,300,240,1800):
            raise ValueError('Unexpected repeated-stimulus protocol')
        name = c['scene'] + ('-mirror' if c['mirror'] else '')
        if name in repeated or len(trace)!=90:
            raise ValueError('Incomplete repeated-stimulus trace')
        spikes = [sum(x['state']['DNp01'][::6]) for x in trace]
        repeated[name] = [sum(spikes[i:i+15]) for i in (0,27,54)]
    if len(repeated)!=6:
        raise ValueError('Missing repeated-stimulus trials')
    return dict(matched=totals, repeatedDNp01Spikes=repeated)

if __name__ == '__main__':
    print(json.dumps(results(Path(sys.argv[1])),indent=2))
