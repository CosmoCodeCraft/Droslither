from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from lab_report import protocol
base=dict(config=dict(speed=4,durationMs=3200,distance=4,dynamics='exact',mirror=True),
          neuralConfig=dict(foodHz=104))
for key in base['config']:
    altered={**base,'config':{**base['config'],key:None}}
    assert protocol(base)!=protocol(altered)
    assert (protocol(base,True)==protocol(altered,True)) == (key=='dynamics')
assert protocol(base,True)!=protocol({**base,'neuralConfig':dict(foodHz=100)},True)
print('Protocol separation passed')
from matched import reference,REFERENCE
from outcomes import measure
def rejects(f,*args):
    try: f(*args)
    except ValueError: return
    raise AssertionError('Unexpected protocol acceptance')

ref=dict(body='snake',brake='none',decoder='bearing',input='periodic',
         delayMs=60,size=1,maxTurn=3.2,stimulusSpeed=3,perturb='none')
reference(ref,REFERENCE)
for k,v in dict(silence=True,shared=True,delayMs=0,input='random',size=1.4).items():
    rejects(reference,{**ref,k:v},REFERENCE)
rejects(reference,ref,dict(REFERENCE,turnGain=0))
r=dict(neuralConfig=REFERENCE,elapsedMs=40,collected=0,travelled=1,heading=0,metrics={})
x=dict(ms=20,position=[0,0],turnHz=[0,8],escapeHz=[0,20],beforeMotorFilter=0,
       state=dict(DNa12=[0]*12,DNp01=[0]*12))
y=dict(x,ms=40,state=dict(x['state'],DNp01=[1]+[0]*11))
result=measure(r,[x,y])
assert result['motor_spikes']==result['zero_spike_batches']==1 and result['near_cancellations']==2
rejects(measure,r,[x,x])
print('Reference protocol, trace continuity and spike/cancellation separation passed')
