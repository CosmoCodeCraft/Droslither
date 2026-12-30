// Local fixture adapter. Compile with the user's separately installed engine.
#include "BrainBridge.c"
int main(void) {
    // source -> target -> target (signed feedback)
    uint32_t pre[]={0,1,2}, post[]={1,1}, ptr[]={0,0,2}, idx[]={0,1};
    for(int profile=0;profile<3;profile++) for(int scenario=0;scenario<7;scenario++){
        float strengths[]={1,-1,8,3,240,240,127};
        int32_t w[]={lround(.275*strengths[scenario]*16384),scenario==5?lround(150*.275*16384):0};
        float V[]={-52,-52},g[2]={},r[2]={},hz[]={1000,0},phase[2]={},rate[2]={};
        uint8_t a[2]={},b[2]={}; int32_t acc[2]={};
        FlySim sim={.N=2,.E=2,.indptr_pre=pre,.post_csr=post,.wfix_csr=w,.isyn_in=acc,
          .V=V,.Isyn=g,.refrac=r,.rate=rate,.clamp_hz=hz,.clamp_phase=phase,.spike=a,.spike_prev=b};
        if(profile) {
            sim.mtl=fly_metal_create(2,2,ptr,idx,w,pre,post,w);
            if(!sim.mtl)return 1;
            sim.gpu_active=1; dr_profile(&sim,profile-1,0);
        }
        flysim_set_eventdriven(&sim,1);
        droslither_reset(&sim);
        for(int t=0;t<50;t++){
            hz[0]=(t==0 || (scenario==6 && t<10 && t%2==0) || (scenario==3 && t%4==0) || (scenario==4 && t<12))?1000:0;
            flysim_step(&sim,.001f);
            printf("%d %d %d %.9g %.9g %.9g %d %.9g\n",profile,scenario,t,
                profile?dr_field(&sim,0)[1]:V[1],profile?dr_field(&sim,1)[1]:g[1],
                profile?dr_field(&sim,2)[1]:r[1],sim.spike_prev[1],rate[1]);
        }
        if(profile) {
            droslither_reset(&sim);
            hz[0]=1000;
            flysim_run(&sim,.001f,5);
            if(dr_counts(&sim)[0]!=5 || sim.last_spikes<5 || droslither_spikes_in_last_tick(&sim)>2)return 2;
            droslither_reset(&sim);
            flysim_run(&sim,.001f,6);
            if(sim.last_spikes || dr_field(&sim,1)[1]!=0 || dr_field(&sim,0)[1]!=-52)return 3;
            fly_metal_destroy(sim.mtl);
        }
    }
}
