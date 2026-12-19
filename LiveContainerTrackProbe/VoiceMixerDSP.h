#ifndef DVA_VOICE_MIXER_DSP_H
#define DVA_VOICE_MIXER_DSP_H
#include <math.h>
#include <stdint.h>
typedef struct { double lowBass,lowMid,envelope,gateGain,inputGain,bassGain,midGain,trebleGain,outputGain; int initialized; } DVA_MixerDSPState;
static inline double DVA_MixClamp(double x,double lo,double hi){return isfinite(x)?fmin(hi,fmax(lo,x)):lo;}
static inline void DVA_MixerDSPReset(DVA_MixerDSPState *s){
 if(!s)return;s->lowBass=0;s->lowMid=0;s->envelope=0;s->gateGain=1;
 s->inputGain=1;s->bassGain=1;s->midGain=1;s->trebleGain=1;s->outputGain=1;s->initialized=1;
}
/* Fixed-state mono PCM16 processing: no allocations, locks, I/O, or ObjC calls. */
static inline uint64_t DVA_MixerDSPProcess(int16_t *p,uint32_t n,double sr,
 double in,double bass,double mid,double treble,double comp,double gate,double out,double ceiling,DVA_MixerDSPState *s){
 if(!p||!n||!s||!isfinite(sr)||sr<8000||sr>192000)return 0;
 in=DVA_MixClamp(in,.5,1.25);bass=DVA_MixClamp(bass,.707946,1.412538);mid=DVA_MixClamp(mid,.707946,1.412538);treble=DVA_MixClamp(treble,.707946,1.412538);
 comp=DVA_MixClamp(comp,0,1);gate=DVA_MixClamp(gate,0,1);out=DVA_MixClamp(out,.25,2);ceiling=DVA_MixClamp(ceiling,.25,.95);
 if(!s->initialized)DVA_MixerDSPReset(s);
 const double pi=3.14159265358979323846,ab=1-exp(-2*pi*180/sr),am=1-exp(-2*pi*2600/sr);
 const double slew=1-exp(-1/(.012*sr)),ea=1-exp(-1/(.008*sr)),er=1-exp(-1/(.120*sr));
 const double go=1-exp(-1/(.010*sr)),gc=1-exp(-1/(.110*sr)),threshold=.50,ratio=1+9*comp,gthreshold=.003+.020*gate;
 double lb=s->lowBass,lm=s->lowMid,env=s->envelope,gg=s->gateGain,gi=s->inputGain,gb=s->bassGain,gm=s->midGain,gt=s->trebleGain,og=s->outputGain;
 uint64_t limited=0;
 for(uint32_t i=0;i<n;i++){
  gi+=slew*(in-gi);gb+=slew*(bass-gb);gm+=slew*(mid-gm);gt+=slew*(treble-gt);og+=slew*(out-og);
  const double x=((double)p[i]/32768.0)*gi;lb+=ab*(x-lb);lm+=am*(x-lm);
  double y=lb*gb+(lm-lb)*gm+(x-lm)*gt;const double mag=fabs(y);env+=(mag>env?ea:er)*(mag-env);
  if(comp>.0001&&env>threshold){const double c=threshold+(env-threshold)/ratio;y*=c/(env+1e-12);}
  if(gate>.0001){double target=1;if(env<gthreshold){double a=DVA_MixClamp(env/gthreshold,0,1);target=1-gate*(1-(.28+.72*a));}gg+=(target>gg?go:gc)*(target-gg);y*=gg;}else gg+=go*(1-gg);
  y*=og;const double ay=fabs(y);
  if(ay>ceiling){double ex=ay-ceiling,head=1-ceiling,shaped=ceiling+(ex*head)/(ex+head+1e-12);y=copysign(fmin(shaped,.999969),y);limited++;}
  if(!isfinite(y))y=0;y=DVA_MixClamp(y,-.999969,.999969);long q=lrint(y*32768);if(q>32767)q=32767;if(q< -32768)q=-32768;p[i]=(int16_t)q;
 }
 s->lowBass=lb;s->lowMid=lm;s->envelope=env;s->gateGain=gg;s->inputGain=gi;s->bassGain=gb;s->midGain=gm;s->trebleGain=gt;s->outputGain=og;
 return limited;
}
/* Float32 mono variant for Core Audio input formats that use packed float PCM. */
static inline uint64_t DVA_MixerDSPProcessFloat32(float *p,uint32_t n,double sr,
 double in,double bass,double mid,double treble,double comp,double gate,double out,double ceiling,DVA_MixerDSPState *s){
 if(!p||!n||!s||!isfinite(sr)||sr<8000||sr>192000)return 0;
 in=DVA_MixClamp(in,.5,1.25);bass=DVA_MixClamp(bass,.707946,1.412538);mid=DVA_MixClamp(mid,.707946,1.412538);treble=DVA_MixClamp(treble,.707946,1.412538);
 comp=DVA_MixClamp(comp,0,1);gate=DVA_MixClamp(gate,0,1);out=DVA_MixClamp(out,.25,2);ceiling=DVA_MixClamp(ceiling,.25,.95);
 if(!s->initialized)DVA_MixerDSPReset(s);
 const double pi=3.14159265358979323846,ab=1-exp(-2*pi*180/sr),am=1-exp(-2*pi*2600/sr);
 const double slew=1-exp(-1/(.012*sr)),ea=1-exp(-1/(.008*sr)),er=1-exp(-1/(.120*sr));
 const double go=1-exp(-1/(.010*sr)),gc=1-exp(-1/(.110*sr)),threshold=.50,ratio=1+9*comp,gthreshold=.003+.020*gate;
 double lb=s->lowBass,lm=s->lowMid,env=s->envelope,gg=s->gateGain,gi=s->inputGain,gb=s->bassGain,gm=s->midGain,gt=s->trebleGain,og=s->outputGain;
 uint64_t limited=0;
 for(uint32_t i=0;i<n;i++){
  gi+=slew*(in-gi);gb+=slew*(bass-gb);gm+=slew*(mid-gm);gt+=slew*(treble-gt);og+=slew*(out-og);
  const double raw=isfinite(p[i])?(double)p[i]:0.0;const double x=raw*gi;
  lb+=ab*(x-lb);lm+=am*(x-lm);
  double y=lb*gb+(lm-lb)*gm+(x-lm)*gt;const double mag=fabs(y);env+=(mag>env?ea:er)*(mag-env);
  if(comp>.0001&&env>threshold){const double c=threshold+(env-threshold)/ratio;y*=c/(env+1e-12);}
  if(gate>.0001){double target=1;if(env<gthreshold){double a=DVA_MixClamp(env/gthreshold,0,1);target=1-gate*(1-(.28+.72*a));}gg+=(target>gg?go:gc)*(target-gg);y*=gg;}else gg+=go*(1-gg);
  y*=og;const double ay=fabs(y);
  if(ay>ceiling){double ex=ay-ceiling,head=1-ceiling,shaped=ceiling+(ex*head)/(ex+head+1e-12);y=copysign(fmin(shaped,.999969),y);limited++;}
  if(!isfinite(y))y=0;p[i]=(float)DVA_MixClamp(y,-.999969,.999969);
 }
 s->lowBass=lb;s->lowMid=lm;s->envelope=env;s->gateGain=gg;s->inputGain=gi;s->bassGain=gb;s->midGain=gm;s->trebleGain=gt;s->outputGain=og;
 return limited;
}
#endif
