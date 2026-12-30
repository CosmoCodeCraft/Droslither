"""Fixed 0.10 designs only. One summary per scenario, keep layouts and controls paired."""
from pathlib import Path
from statistics import mean, median
from collections import defaultdict
import sys,json
from lab_report import trials
from matched import REFERENCE, reference

SCENES=('barrier','sweeping','crossing','conflict','remains','parallelFood','arc','forage')
SINGLE={'parallelFood','arc','forage'}
LAYOUT={222:(4.8,.65,4),857:(6,1.45,5)}
DRIVES={0:'straight',-.5:'left',.5:'right'}
def require(ok):
    if not ok: raise ValueError('Incomplete, duplicate or incompatible protocol')

def aggregate(rows):
    ms=sum(r['ms'] for r in rows)
    food=sum(r['food'] for r in rows)
    path=sum(r['path'] for r in rows)
    result=dict(contacts=sum(r['hit'] for r in rows),food=food,seconds=round(ms/1000,2),
                perSecond=round(food*1000/ms,3),progressRatio=round(sum(r['progress'] for r in rows)/path,3),
                cells=round(mean(r['cells'] for r in rows),2),
                meanAbsNetRevolutions=round(mean(abs(r['rotations']) for r in rows),3))
    gaps=[r['clearance'] for r in rows if r.get('clearance') is not None]
    if gaps: result['minClearance']=round(min(gaps),3)
    if 'motor_spikes' in rows[0]:
        for k in ['motor_spikes','zero_spike_batches','near_cancellations']:
            result[k]=sum(r[k] for r in rows)
        starts=[r['onset'] for r in rows if r['onset'] is not None]
        result.update(responses=len(starts),medianOnsetMs=median(starts) if starts else None)
    return result

def paired(folder):
    table=defaultdict(dict)
    for r in map(json.loads,(folder/'null.jsonl').read_text().splitlines()):
        entry=table[r['scene'],r['seed'],r['mirror']]
        name=DRIVES[r['drive']]
        require(name not in entry)
        entry[name]=r
    for pair in map(json.loads,(folder/'out.jsonl').read_text().splitlines()):
        schema,c,settings=pair['protocol']
        scene,seed,mirror=c['scene'],c['seed'],c['mirror']
        require(schema==10 and c['dynamics']=='exact' and c['offset']==1.1)
        require((c['distance'],c['size'],c['speed'])==LAYOUT[seed])
        require(c['durationMs']==c['exposureMs']==(10000 if scene in ('arc','forage') else 3000))
        reference(dict(c,size=1),settings)
        entry=table[scene,seed,mirror]
        require(set(entry)==set(DRIVES.values()))
        entry.update(reference=pair['reference'],shared=pair['shared'])
    keys={(scene,seed,mirror) for scene in SCENES for seed in LAYOUT for mirror in (False,True)
          if not mirror or scene not in SINGLE}
    require(set(table)==keys and all(len(v)==5 for v in table.values()))
    result={}
    for scene in SCENES:
        entries=[table[k] for k in sorted(keys) if k[0]==scene]
        result[scene]=dict(n=len(entries),**{k:aggregate([e[k] for e in entries]) for k in entries[0]})
        result[scene]['sharedMinusReferenceFood']=[e['shared']['food']-e['reference']['food'] for e in entries]
        result[scene]['sharedMinusReferenceHit']=[int(e['shared']['hit'])-int(e['reference']['hit']) for e in entries]
    return result

def readouts(folder):
    result={}
    expected={(s,m) for s in ('target','flank','crossing','conflict') for m in (False,True)}
    for name in ('base','DNa01','DNa02','DNg13','noEscapeTurn','noPursuitTurn','random','additive','walk'):
        runs=list(trials(folder/'readouts'/(name+'.jsonl')))
        require(len(runs)==8 and {(r['config']['scene'],r['config']['mirror']) for r,t in runs}==expected)
        cfg=REFERENCE.copy()
        if name.startswith('DN'): cfg['turnType']=name
        if name=='noEscapeTurn': cfg['escapeGain']=0
        if name=='noPursuitTurn': cfg['turnGain']=0
        correct=responses=0
        latencies=[]
        for r,t in runs:
            c=r['config']
            require(r['schema']==10 and c['dynamics']=='exact' and c['shared'] and c['seed']==93 and r['neuralConfig']==cfg)
            require(c['durationMs']==c['exposureMs']==1800 and len(t)*20==r['elapsedMs'])
            require(c['input']==(name if name in ('random','additive') else 'periodic'))
            require((c['body'],c['brake'])==(('walk','dnp09') if name=='walk' else ('snake','none')))
            reference(dict(c,shared=False,input='periodic',body='snake',brake='none'),REFERENCE)
            require((c['speed'],c['offset'],c['distance'])==(4.25,1.1,4.5))
            m=r['metrics']
            if 'expectedSide' in m and 'firstSide' in m:
                responses+=1
                correct+=m['firstSide']==m['expectedSide']
                latencies.append(m['onsetMs'])
        result[name]=dict(contacts=sum('collision' in r for r,t in runs),food=sum(r['collected'] for r,t in runs),
            pickupsByScene={s:sum(r['collected'] for r,t in runs if r['config']['scene']==s) for s in ('target','conflict')},
            travel=round(sum(r['travelled'] for r,t in runs),2),stoppedMs=sum(r['stoppedMs'] for r,t in runs),
            directionCorrectOfFour=correct,responsesOfFour=responses,medianOnsetMs=median(latencies) if latencies else None)
    return result

def passive(folder):
    results={}
    names='LPLC2 LC4 LPLC1 T4a T4b T4c T4d T5a T5b T5c T5d'.split()
    for r,t in trials(folder/'passive.jsonl'):
        c=r['config']
        require(c['openLoop'] and not c['straight'] and c['durationMs']==c['exposureMs']==1000 and len(t)==50)
        require(c['seed']==93 and c['dynamics']=='exact' and r['neuralConfig']==REFERENCE)
        mode='shared' if c['shared'] else 'retina-edges'
        require(c['shared'] or (c['coherent'] and c['retina']))
        row=results.setdefault(c['scene'],{})
        require(mode not in row)
        row[mode]={k:round(max(max(x['populationsHz'][k]) for x in t),3) for k in names}
    require(len(results)==5 and all(len(v)==2 for v in results.values()))
    return results

def interventions(folder):
    fixed={}
    for pair in map(json.loads,(folder/'out.jsonl').read_text().splitlines()):
        _,c,_=pair['protocol']
        if c['scene'] in ('conflict','arc'):
            fixed[c['seed'],c['scene'],c['mirror']]=dict(c,shared=True)
    require(len(fixed)==6)
    out={}
    for factor,modified in [('delay',dict(delayMs=0)),('turn',dict(maxTurn=6.4))]:
        rows={}
        for seed in LAYOUT:
            for r,_ in trials(folder/'limits'/f'{seed}-{factor}.jsonl'):
                c=r['config']
                key=(seed,c['scene'],c['mirror'])
                require(key not in rows and c==dict(fixed[key],**modified) and r['neuralConfig']==REFERENCE)
                rows[key]=[r['elapsedMs'],'collision' in r,r['collected']]
        require(rows.keys()==fixed.keys())
        out[factor]={f'{k[0]}-{k[1]}-{int(k[2])}':v for k,v in sorted(rows.items())}
    return out

if __name__=='__main__':
    folder=Path(sys.argv[1])
    blank=list(trials(folder/'blank.jsonl'))
    require(len(blank)==4 and all(r['config']['silence'] and t and all(x['steering']==0 and x['state']['network'][0]==0 for x in t) for r,t in blank))
    print(json.dumps(dict(screen=paired(folder),readouts=readouts(folder),passivePeakHz=passive(folder),closedLoop=interventions(folder),silentControls=len(blank)),indent=1))
