"""Short offline matched perturbations. No settings writes in the installed bundle or project."""
from pathlib import Path
import json, shutil, subprocess, sys, tempfile
from lab_report import trials

def run(source, output):
    output.mkdir(parents=True,exist_ok=False)
    settings=json.loads((source.parent/'config.json').read_text())
    if settings['turnType']!='DNa12' or settings['escapeType']!='DNp01':
        raise ValueError('Use the reference config')
    factors=[
        ('base',{},[]),
        *[(name,dict(turnType=name),[]) for name in ('DNa01','DNa02','DNg13')],
        ('noEscapeTurn',dict(escapeGain=0),[]),
        ('noPursuitTurn',dict(turnGain=0),[]),
        ('walk',{},['--body','walk']),
        ('random',{},['--input','random']),
        ('additive',{},['--input','additive']),
    ]
    with tempfile.TemporaryDirectory() as folder:
        tmp=Path(folder)
        contents=tmp/'offline'/'Contents'
        shutil.copytree(source/'Contents',contents,symlinks=True)
        for label,change,options in factors:
            cfg={**settings,**change}
            (tmp/'config.json').write_text(json.dumps(cfg))
            path=output/(label+'.jsonl')
            cmd=[contents/'MacOS'/'Droslither','--lab-batch','--dynamics','exact','--modes','shared',
                 '--scenes','target,flank,crossing,conflict','--pairs','--seed','93','--duration','1800','--trace']
            with path.open('x') as file:
                subprocess.run(cmd+options,stdout=file,check=True)
            runs=list(trials(path))
            if len(runs)!=8 or any(r['neuralConfig']!=cfg or not r['config']['shared'] for r,_ in runs):
                raise ValueError('Unexpected protocol')
            print(label,sum('collision' in r for r,_ in runs),sum(r['collected'] for r,_ in runs),flush=True)

if __name__=='__main__':
    run(*(Path(p).resolve() for p in sys.argv[1:]))
