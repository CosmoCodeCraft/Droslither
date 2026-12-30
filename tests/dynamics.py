"""Independent impulse superposition reference, ms and mV."""
import sys, math
data={}
for line in open(sys.argv[1]):
    p,c,t,*values=line.split()
    data[int(p),int(c),int(t)]=list(map(float,values))
assert len(data)==1050
def q(n):
    return round(n*.275*16384)/16384
def ref(c):
    pending=[0.]*52
    impulses=[]
    last=-10
    rate=0
    for t in range(50):
        if t==0 or (c==6 and t<10 and t%2==0) or (c==3 and t%4==0) or (c==4 and t<12):
            pending[t+2]+=q([1,-1,8,3,240,240,127][c])
        v=-52+sum(w*(math.exp(-(t-a)/20)-math.exp(-(t-a)/5))/3 for a,w in impulses)
        fire=v>-45
        if fire:
            last=t
            impulses.clear()
            v=-52
            if c==5: pending[t+2]+=q(150)
        elif t-last>=2: impulses.append((t,pending[t]))
        g=sum(w*math.exp(-(t-a)/5) for a,w in impulses)
        rate=.98*rate+20*fire
        yield v,g,.001*fire,fire,rate
for p in (1,2):
    errors=[0]*5
    for c in range(7):
        for t,reference in enumerate(ref(c)):
            if p==1: reference=data[0,c,t]
            for i,(a,b) in enumerate(zip(reference,data[p,c,t])):
                errors[i]=max(errors[i],abs(a-b))
    print(p,'max errors V g refractory spikes Hz',errors)
    assert all(x<=lim for x,lim in zip(errors,[.0002,.0002,1e-7,0,.001]))
peaks=[max(data[p,0,t][0]+52 for t in range(50)) for p in (1,2)]
print('peaks',peaks,'ratio',peaks[0]/peaks[1])
assert abs(peaks[1]-.04331)<.00002
assert any(data[1,2,t][3] for t in range(50)) and not any(data[2,2,t][3] for t in range(50))
