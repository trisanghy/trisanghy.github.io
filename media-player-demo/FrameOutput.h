#import <AppKit/AppKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface OMPPlaybackEndObserver : NSObject
- (BOOL)observePlayer:(NSObject *)player completion:(void (^)(void))completion NS_SWIFT_NAME(observe(_:completion:));
- (void)invalidate;
+ (double)durationForPlayer:(NSObject *)player NS_SWIFT_NAME(duration(_:));
@end
@interface OMPFrameView : NSView
@property(nonatomic, readonly) NSUInteger frameCount;
- (void)applySizing:(NSString *)mode player:(NSObject *)player width:(double)width height:(double)height native:(BOOL)native NS_SWIFT_NAME(applySizing(_:player:width:height:native:));
- (BOOL)attachPlayer:(NSObject *)player NS_SWIFT_NAME(attach(_:));
- (void)detachPlayer:(NSObject *)player NS_SWIFT_NAME(detach(_:));
@end
NS_ASSUME_NONNULL_END
