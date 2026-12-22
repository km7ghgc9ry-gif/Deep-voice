#include <math.h>
#include <string.h>
#define N 8192
#define M(i) ((i)&(N-1))
typedef struct{float b0,b1,b2,a1,a2,z1,z2;}Bq;
typedef struct{float in[N],out[N],w[N];long n,m,nx;int T,Tmax,Tmin,hop;float sr,env,gate;Bq eq[3];}Voice;
static float bq(Bq*f,float x){float y=f->b0*x+f->z1;f->z1=f->b1*x-f->a1*y+f->z2;f->z2=f->b2*x-f->a2*y;return y;}
static void peak(Bq*f,float sr,float hz,float db){float A=powf(10,db/40),w=6.2831853f*hz/sr,al=sinf(w)/2,c=cosf(w),a0=1+al/A;
 *f=(Bq){(1+al*A)/a0,-2*c/a0,(1-al*A)/a0,-2*c/a0,(1-al/A)/a0,0,0};}
static void hp(Bq*f,float sr,float hz){float w=6.2831853f*hz/sr,al=sinf(w)*0.707f,c=cosf(w),a0=1+al;
 *f=(Bq){(1+c)/2/a0,-(1+c)/a0,(1+c)/2/a0,-2*c/a0,(1-al)/a0,0,0};}
static void voice_init(Voice*v,float sr){memset(v,0,sizeof*v);if(sr<8000||sr>48000)sr=48000;v->sr=sr;
 v->Tmax=sr/80;v->Tmin=sr/400;v->T=v->hop=sr/200;v->n=v->m=v->nx=N;v->gate=1;
 hp(&v->eq[0],sr,80);peak(&v->eq[1],sr,300,-2.5f);peak(&v->eq[2],sr,3200,3.5f);}
static void detect(Voice*v){static float r[700];int L=v->Tmax*2;float best=0;
 for(int k=v->Tmin;k<=v->Tmax;k+=2){float s=0,a=1e-9f,b=1e-9f;
  for(long i=v->n-L+k;i<v->n;i+=2){float x=v->in[M(i)],y=v->in[M(i-k)];s+=x*y;a+=x*x;b+=y*y;}
  r[k]=s/sqrtf(a*b);if(r[k]>best)best=r[k];}
 if(best<0.45f){v->T=v->sr/200;return;}
 for(int k=v->Tmin;k<=v->Tmax;k+=2)if(r[k]>=0.9f*best){while(k+2<=v->Tmax&&r[k+2]>r[k])k+=2;v->T=k;return;}}
/* ratio: 1 = no change, lower = deeper. TD-PSOLA keeps formants. */
static void voice_process(Voice*v,float*buf,int count,float ratio){
 int D=v->Tmax*9/4+64;
 for(int i=0;i<count;i++){
  v->in[M(v->n)]=bq(&v->eq[0],buf[i]);v->n++;
  if(v->n%(long)(v->sr/100)==0)detect(v);
  while(v->n>=v->nx+v->T*5/4){
   int T=v->T,h=T/4;
   while(v->m+T<=v->nx){long c=v->m+T,p=c;for(long j=c-h;j<=c+h;j++)if(v->in[M(j)]>v->in[M(p)])p=j;v->m=p;}
   for(int j=-T;j<T;j++){float g=0.5f+0.5f*cosf(3.14159265f*j/T);
    v->out[M(v->nx+j)]+=g*v->in[M(v->m+j)];v->w[M(v->nx+j)]+=g;}
   v->nx+=(long)(T/ratio);
  }
  long t=v->n-D;float y=v->out[M(t)]/(v->w[M(t)]>0.3f?v->w[M(t)]:1);v->out[M(t)]=v->w[M(t)]=0;
  y=bq(&v->eq[2],bq(&v->eq[1],y));
  float a=fabsf(y);v->env+=(a-v->env)*(a>v->env?0.01f:0.0005f);
  float target=v->env<0.006f?0.3f:1;v->gate+=(target-v->gate)*0.002f;
  float comp=v->env>0.12f?powf(0.12f/v->env,0.5f):1;
  y*=v->gate*comp*1.35f;
  buf[i]=y/(1+0.15f*fabsf(y)*fabsf(y)*fabsf(y)); 
  if(buf[i]>0.97f)buf[i]=0.97f; if(buf[i]<-0.97f)buf[i]=-0.97f;
 }}
