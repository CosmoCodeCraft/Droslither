"""Use the Shiu linear equations on imposed presynaptic trains, including feedback."""
import brian2 as b
import numpy as np
import sys
b.prefs.codegen.target='numpy'
ms,mV=b.ms,b.mV
def simulate(dt):
    b.start_scope()
    b.defaultclock.dt=dt*ms
    trains=[[0],[0],[0],list(range(0,50,4)),list(range(12)),[0],[0,2,4,6,8]]
    weights=[1,-1,8,3,240,240,127]
    for w in (30,70,100,127,160,210):
        for interval in (2,5,10,20):
            trains.append(list(range(0,45,interval)))
            weights.append(w)
    n=len(trains)
    src=b.SpikeGeneratorGroup(n,[i for i,x in enumerate(trains) for _ in x],
        [t for x in trains for t in x]*ms)
    cells=b.NeuronGroup(n,'''dv/dt = (-52*mV-v+g)/(20*ms) : volt (unless refractory)
        dg/dt = -g/(5*ms) : volt (unless refractory)''',threshold='v>-45*mV',
        reset='v=-52*mV; g=0*mV',method='linear',refractory=2.2*ms)
    cells.v=-52*mV
    def syn(pre,i,w):
        s=b.Synapses(pre,cells,'w:volt',on_pre='g+=w',delay=1.8*ms)
        s.connect(i=i,j=i)
        s.w=np.rint(np.array(w)*.275*16384)/16384*mV
        return s
    ext=syn(src,np.arange(n),weights)
    rec=syn(cells,[5],[150])
    spikes=b.SpikeMonitor(cells)
    monitor=b.StateMonitor(cells,['v','g'],record=True,when='end')
    b.Network(src,cells,ext,rec,spikes,monitor).run(50*ms,namespace={})
    if dt==1:
        x=np.loadtxt(sys.argv[1])
        x=x[x[:,0]==2].reshape(7,50,-1)
        for key,field in [('v',3),('g',4)]:
            diff=np.max(abs(getattr(monitor,key)[:7]/mV-x[:,:,field]))
            print(key,diff)
            assert diff<.0002
        for i in range(7):
            np.testing.assert_allclose(spikes.spike_trains()[i]/ms,np.flatnonzero(x[i,:,6]))
    print(dt,spikes.spike_trains()[6]/ms)
    return np.array(spikes.count[7:])
a=simulate(1)
bsmall=simulate(.1)
print('packet sweep',sum(a!=bsmall),'of',len(a), 'spikes',sum(a),sum(bsmall))
