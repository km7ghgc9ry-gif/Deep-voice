#include "VoiceMixerDSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#define RATE 48000.0
#define PI 3.14159265358979323846
#define N 48000
static void sine(int16_t *p,uint32_t n,double hz,double amp){for(uint32_t i=0;i<n;i++)p[i]=(int16_t)lrint(amp*sin(2*PI*hz*(double)i/RATE));}
static double rms(const int16_t *p,uint32_t n,uint32_t start){double sum=0;uint32_t count=n-start;for(uint32_t i=start;i<n;i++){double v=(double)p[i]/32768;sum+=v*v;}return count?sqrt(sum/(double)count):0;}
static uint64_t run(int16_t *p,uint32_t n,double in,double b,double m,double t,double c,double g,double out,double lim){DVA_MixerDSPState st={0};DVA_MixerDSPReset(&st);return DVA_MixerDSPProcess(p,n,RATE,in,b,m,t,c,g,out,lim,&st);}
int main(void){
 int16_t flat[1024],orig[1024];sine(flat,1024,440,3000);for(uint32_t i=0;i<1024;i++)orig[i]=flat[i];run(flat,1024,1,1,1,1,0,0,1,.8913);for(uint32_t i=0;i<1024;i++)assert(abs((int)flat[i]-(int)orig[i])<=1);
 int16_t amp[N];for(uint32_t i=0;i<N;i++)amp[i]=3000;run(amp,N,1.25,1,1,1,0,0,1,.8913);assert(rms(amp,N,N/2)>(3000.0/32768)*1.20);
 int16_t a[N],b[N],m0[N],m1[N],t0[N],t1[N];sine(a,N,80,5000);sine(b,N,80,5000);run(a,N,1,1,1,1,0,0,1,.8913);run(b,N,1,1.4125375,1,1,0,0,1,.8913);assert(rms(b,N,N/2)>rms(a,N,N/2)*1.30);
 sine(m0,N,1000,5000);sine(m1,N,1000,5000);run(m0,N,1,1,1,1,0,0,1,.8913);run(m1,N,1,1,1.4125375,1,0,0,1,.8913);assert(rms(m1,N,N/2)>rms(m0,N,N/2)*1.20);
 sine(t0,N,5000,5000);sine(t1,N,5000,5000);run(t0,N,1,1,1,1,0,0,1,.8913);run(t1,N,1,1,1,1.4125375,0,0,1,.8913);assert(rms(t1,N,N/2)>rms(t0,N,N/2)*1.15);
 int16_t c0[N],c1[N];for(uint32_t i=0;i<N;i++)c0[i]=c1[i]=22000;run(c0,N,1,1,1,1,0,0,1,.95);run(c1,N,1,1,1,1,1,0,1,.95);assert(rms(c1,N,N/2)<rms(c0,N,N/2)*.90);
 int16_t g[N];for(uint32_t i=0;i<N;i++)g[i]=50;run(g,N,1,1,1,1,0,1,1,.8913);assert(rms(g,N,N/2)<(50.0/32768)*.60);
 int16_t l[N];for(uint32_t i=0;i<N;i++)l[i]=30000;uint64_t count=run(l,N,2,1,1,1,0,0,1,.80);int peak=0;for(uint32_t i=0;i<N;i++){int v=abs((int)l[i]);if(v>peak)peak=v;}assert(count>0&&peak<32767);
 float f0[2048],fOriginal[2048];
 for(uint32_t i=0;i<2048;i++)f0[i]=fOriginal[i]=(float)(0.08*sin(2*PI*440*(double)i/RATE));
 DVA_MixerDSPState fs={0};DVA_MixerDSPReset(&fs);
 DVA_MixerDSPProcessFloat32(f0,2048,RATE,1,1,1,1,0,0,1,.95,&fs);
 for(uint32_t i=0;i<2048;i++)assert(fabsf(f0[i]-fOriginal[i])<0.00002f);
 float fg[2048];for(uint32_t i=0;i<2048;i++)fg[i]=0.05f;
 DVA_MixerDSPReset(&fs);
 DVA_MixerDSPProcessFloat32(fg,2048,RATE,1.25,1,1,1,0,0,1,.95,&fs);
 assert(fg[2047]>0.060f&&fg[2047]<0.065f);
 puts("PASS: PCM16 + Float32 unity, input gain, 3-band EQ, compressor, soft gate, soft limiter");return 0;
}
