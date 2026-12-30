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
