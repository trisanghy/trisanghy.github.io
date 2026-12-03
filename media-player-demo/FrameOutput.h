#import <AppKit/AppKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface OMPFrameView : NSView
@property(nonatomic, readonly) NSUInteger frameCount;
- (BOOL)attachPlayer:(NSObject *)player NS_SWIFT_NAME(attach(_:));
- (void)detachPlayer:(NSObject *)player NS_SWIFT_NAME(detach(_:));
@end
NS_ASSUME_NONNULL_END
