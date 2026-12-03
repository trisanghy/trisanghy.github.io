#import "FrameOutput.h"
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdlib.h>
#import <string.h>
#import <math.h>

typedef void *(*FrameLock)(void *, void **);
typedef void (*FrameUnlock)(void *, void *, void *const *);
typedef void (*FrameDisplay)(void *, void *);
typedef unsigned (*FormatSetup)(void **, char *, unsigned *, unsigned *, unsigned *, unsigned *);
typedef void (*FormatCleanup)(void *);
typedef void (*SetCallbacks)(void *, FrameLock, FrameUnlock, FrameDisplay, void *);
typedef void (*SetFormatCallbacks)(void *, FormatSetup, FormatCleanup);
@interface OMPFrameView ()
@property(nonatomic, readwrite) NSUInteger frameCount;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL attached;
@property(nonatomic) BOOL pendingFrame;
@end
@interface OMPFrameBuffer : NSObject
@property(nonatomic, strong) OMPFrameView *view;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) unsigned width, height, pitch;
@property(nonatomic) void *pixels;
@end
@implementation OMPFrameBuffer
- (void)dealloc { free(_pixels); }
@end
static void *PlayerPointer(NSObject *player) {
    SEL selector=NSSelectorFromString(@"libVLCMediaPlayer");
    if (![player respondsToSelector:selector]) return NULL;
    return ((void *(*)(id, SEL))[player methodForSelector:selector])(player, selector);
}
static void *VLCFunction(const char *name) {
    void *symbol=dlsym(RTLD_DEFAULT,name);
    if (symbol) return symbol;
    NSString *path=[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"VLCKit.framework/Versions/A/VLCKit"];
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_LAZY|RTLD_NOLOAD);
    if (!handle) return NULL;
    symbol=dlsym(handle,name);
    dlclose(handle);
    return symbol;
}
static unsigned Setup(void **opaque,char *chroma,unsigned *width,unsigned *height,unsigned *pitch,unsigned *lines) {
    @autoreleasepool {
        OMPFrameView *view=(__bridge OMPFrameView *)*opaque;
        if (!view || !*width || !*height) return 0;
        double scale=fmin(1.0,fmin(1920.0/(*width),1080.0/(*height)));
        unsigned w=MAX(1,(unsigned)(*width*scale)),h=MAX(1,(unsigned)(*height*scale));
        unsigned row=(w*4+31)&~31u;
        OMPFrameBuffer *buffer=[OMPFrameBuffer new];
        buffer.view=view; buffer.width=w; buffer.height=h; buffer.pitch=row;
        @synchronized(view) { buffer.generation=view.generation; }
        void *memory=NULL;
        if (posix_memalign(&memory,32,(size_t)row*h)!=0) return 0;
        buffer.pixels=memory;
        memcpy(chroma,"RV32",4);
        *width=w; *height=h; *pitch=row; *lines=h;
        *opaque=(__bridge_retained void *)buffer;
        return 1;
    }
}
static void Cleanup(void *opaque) {
    @autoreleasepool { if (opaque) { OMPFrameBuffer *buffer=(__bridge_transfer OMPFrameBuffer *)opaque; (void)buffer; } }
}
static void *Lock(void *opaque,void **planes) {
    OMPFrameBuffer *buffer=(__bridge OMPFrameBuffer *)opaque;
    *planes=buffer.pixels;
    return buffer.pixels;
}
static void Display(void *opaque,void *picture) {
    @autoreleasepool {
        OMPFrameBuffer *buffer=(__bridge OMPFrameBuffer *)opaque;
        OMPFrameView *view=buffer.view;
        NSUInteger generation=buffer.generation;
        @synchronized(view) {
            if (!view.attached || view.generation!=generation || view.pendingFrame) return;
            view.pendingFrame=YES;
        }
        CFDataRef data=CFDataCreate(kCFAllocatorDefault,buffer.pixels,(CFIndex)buffer.pitch*buffer.height);
        CGDataProviderRef provider=data?CGDataProviderCreateWithCFData(data):NULL;
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGImageRef image=provider?CGImageCreate(buffer.width,buffer.height,8,32,buffer.pitch,space,
            kCGBitmapByteOrder32Little|kCGImageAlphaNoneSkipFirst,provider,NULL,false,kCGRenderingIntentDefault):NULL;
        if (space) CGColorSpaceRelease(space);
        if (provider) CGDataProviderRelease(provider);
        if (data) CFRelease(data);
        dispatch_async(dispatch_get_main_queue(), ^{
            @synchronized(view) {
                if (view.generation==generation) {
                    if (view.attached && image && view.window && !view.hidden) {
                        view.layer.contents=(__bridge id)image;
                        view.frameCount++;
                    }
                    view.pendingFrame=NO;
                }
            }
            if (image) CGImageRelease(image);
        });
    }
}
@implementation OMPFrameView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.wantsLayer=YES;
        self.layer.backgroundColor=NSColor.blackColor.CGColor;
        self.layer.contentsGravity=kCAGravityResizeAspect;
        self.layer.masksToBounds=YES;
    }
    return self;
}
- (void)applySizing:(NSString *)mode player:(NSObject *)player width:(double)width height:(double)height native:(BOOL)native {
    BOOL fill=[mode isEqualToString:@"fill"],stretch=[mode isEqualToString:@"stretch"];
    BOOL original=[mode isEqualToString:@"original"];
    self.layer.contentsGravity=original?kCAGravityCenter:fill?kCAGravityResizeAspectFill:stretch?kCAGravityResize:kCAGravityResizeAspect;
    if(!native || width<1 || height<1)return;
    void *mp=PlayerPointer(player);if(!mp)return;
    typedef void (*SetGeometry)(void *,const char *);
    SetGeometry aspect=(SetGeometry)VLCFunction("libvlc_video_set_aspect_ratio");
    SetGeometry crop=(SetGeometry)VLCFunction("libvlc_video_set_crop_geometry");
    NSString *ratio=[NSString stringWithFormat:@"%d:%d",(int)round(width),(int)round(height)];
    if(aspect)aspect(mp,stretch?ratio.UTF8String:NULL);
    if(crop)crop(mp,fill?ratio.UTF8String:NULL);
    typedef void (*SetScale)(void *,float);
    SetScale scale=(SetScale)VLCFunction("libvlc_video_set_scale");
    if(scale)scale(mp,original?1.0f:0.0f);
}
- (BOOL)attachPlayer:(NSObject *)player {
    void *mp=PlayerPointer(player);
    SetCallbacks callbacks=(SetCallbacks)VLCFunction("libvlc_video_set_callbacks");
    SetFormatCallbacks formats=(SetFormatCallbacks)VLCFunction("libvlc_video_set_format_callbacks");
    if (!mp || !callbacks || !formats) {
        NSLog(@"OMP frame renderer unavailable: player=%d callbacks=%d format=%d",mp!=NULL,callbacks!=NULL,formats!=NULL);
        return NO;
    }
    @synchronized(self) { self.generation++;self.attached=YES;self.frameCount=0;self.pendingFrame=NO; }
    self.layer.contents=nil;
    callbacks(mp,Lock,NULL,Display,(__bridge void *)self);
    formats(mp,Setup,Cleanup);
    NSLog(@"OMP VLC CPU frame renderer attached");
    return YES;
}
- (void)detachPlayer:(NSObject *)player {
    if (!self.attached) return;
    void *mp=PlayerPointer(player);
    SetCallbacks callbacks=(SetCallbacks)VLCFunction("libvlc_video_set_callbacks");
    SetFormatCallbacks formats=(SetFormatCallbacks)VLCFunction("libvlc_video_set_format_callbacks");
    @synchronized(self) { self.generation++;self.attached=NO;self.frameCount=0;self.pendingFrame=NO; }
    if (mp && callbacks && formats) { callbacks(mp,NULL,NULL,NULL,NULL);formats(mp,NULL,NULL); }
    self.layer.contents=nil;
}
@end
