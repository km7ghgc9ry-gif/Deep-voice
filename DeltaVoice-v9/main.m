#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach/mach.h>
#include <stdatomic.h>
#include "dsp.h"

static OSStatus (*orig)(AudioUnit,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32,AudioBufferList*);
static atomic_int mode;            /* 0 off, 1..3 */
static Voice voice; static AudioUnit unit; static AudioStreamBasicDescription fmt;

static OSStatus hooked(AudioUnit u,AudioUnitRenderActionFlags*f,const AudioTimeStamp*ts,UInt32 bus,UInt32 n,AudioBufferList*io){
    OSStatus r=orig(u,f,ts,bus,n,io);
    int md=atomic_load(&mode);
    if(r||bus!=1||!md||!io||!io->mNumberBuffers||n>4096||!io->mBuffers[0].mData) return r;
    if(u!=unit){ UInt32 s=sizeof fmt;
        if(AudioUnitGetProperty(u,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Output,1,&fmt,&s)) return r;
        unit=u; voice_init(&voice,fmt.mSampleRate);
        dispatch_async(dispatch_get_main_queue(),^{ UInt32 off=0;   /* keep iOS echo cancel on (VoiceProcessingIO only) */
            AudioUnitSetProperty(u,kAUVoiceIOProperty_BypassVoiceProcessing,kAudioUnitScope_Global,0,&off,sizeof off); });
    }
    if(fmt.mChannelsPerFrame!=1) return r;
    static float x[4096]; float ratio=md==1?0.92f:md==2?0.84f:0.76f;
    if(fmt.mBitsPerChannel==16){ SInt16*p=io->mBuffers[0].mData;
        for(UInt32 i=0;i<n;i++)x[i]=p[i]/32768.f;
        voice_process(&voice,x,n,ratio);
        for(UInt32 i=0;i<n;i++)p[i]=x[i]*32767;
    } else if(fmt.mFormatFlags&kAudioFormatFlagIsFloat) voice_process(&voice,io->mBuffers[0].mData,n,ratio);
    return r;
}

/* rewrite imported AudioUnitRender pointers in every loaded image */
static void rebind(const struct mach_header*h,intptr_t slide){
    const struct mach_header_64*mh=(const void*)h;
    const struct load_command*lc=(const void*)(mh+1);
    const struct segment_command_64*link=0,*segs[16];int ns=0;
    const struct symtab_command*st=0;const struct dysymtab_command*ds=0;
    for(uint32_t i=0;i<mh->ncmds;i++,lc=(const void*)((char*)lc+lc->cmdsize)){
        if(lc->cmd==LC_SEGMENT_64){const struct segment_command_64*s=(const void*)lc;
            if(!strcmp(s->segname,SEG_LINKEDIT))link=s; else if(!strncmp(s->segname,"__DATA",6)&&ns<16)segs[ns++]=s;}
        else if(lc->cmd==LC_SYMTAB)st=(const void*)lc; else if(lc->cmd==LC_DYSYMTAB)ds=(const void*)lc;
    }
    if(!link||!st||!ds)return;
    uintptr_t base=slide+link->vmaddr-link->fileoff;
    struct nlist_64*sym=(void*)(base+st->symoff);char*str=(char*)(base+st->stroff);
    uint32_t*ind=(void*)(base+ds->indirectsymoff);
    for(int k=0;k<ns;k++){const struct section_64*sc=(const void*)(segs[k]+1);
        for(uint32_t j=0;j<segs[k]->nsects;j++,sc++){
            uint32_t type=sc->flags&SECTION_TYPE;
            if(type!=S_LAZY_SYMBOL_POINTERS&&type!=S_NON_LAZY_SYMBOL_POINTERS)continue;
            void**ptr=(void**)(slide+sc->addr);
            for(uint32_t i=0;i<sc->size/8;i++){uint32_t x=ind[sc->reserved1+i];
                if(x&(INDIRECT_SYMBOL_ABS|INDIRECT_SYMBOL_LOCAL))continue;
                if(strcmp(str+sym[x].n_un.n_strx,"_AudioUnitRender"))continue;
                if(!vm_protect(mach_task_self(),(vm_address_t)&ptr[i],8,0,VM_PROT_READ|VM_PROT_WRITE|VM_PROT_COPY))
                    ptr[i]=(void*)hooked;
            }
        }
    }
}

@interface DVButton:UIButton @end
@implementation DVButton
-(void)tap{ int m=(atomic_load(&mode)+1)%4; atomic_store(&mode,m);
    [self setTitle:@[@"🎙 إيقاف",@"🎙 طبيعي",@"🎙 عميق",@"🎙 أعمق"][m] forState:UIControlStateNormal]; }
-(void)drag:(UIPanGestureRecognizer*)g{ CGPoint d=[g translationInView:self.superview];
    self.center=CGPointMake(self.center.x+d.x,self.center.y+d.y);[g setTranslation:CGPointZero inView:self.superview]; }
@end

static void addButton(void){
    UIWindow*w=nil;
    for(UIScene*s in UIApplication.sharedApplication.connectedScenes)
        if([s isKindOfClass:UIWindowScene.class]) for(UIWindow*x in ((UIWindowScene*)s).windows) if(x.isKeyWindow)w=x;
    if(!w){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{addButton();});return;}
    DVButton*b=[[DVButton alloc]initWithFrame:CGRectMake(20,90,120,40)];
    b.backgroundColor=[UIColor colorWithWhite:0 alpha:.7];b.layer.cornerRadius=20;
    [b setTitle:@"🎙 إيقاف" forState:UIControlStateNormal];
    [b addTarget:b action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    [b addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:b action:@selector(drag:)]];
    [w addSubview:b];
}

__attribute__((constructor)) static void start(void){
    orig=AudioUnitRender;
    _dyld_register_func_for_add_image(rebind);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{addButton();});
}
