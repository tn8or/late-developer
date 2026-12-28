// Gives a Mac without a Retina screen one that nobody sees, so the pictures of the window are sharp.
// It is there for as long as this runs. Uses a part of macOS that Apple hasn't documented, so it is only for CI.
//
//   clang -fobjc-arc -framework Cocoa retina.m -o retina && ./retina &
#import <Cocoa/Cocoa.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property (strong) dispatch_queue_t queue;
@property (strong) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property (strong) NSArray<CGVirtualDisplayMode *> *modes;
@property unsigned int hiDPI;
@end
@interface CGVirtualDisplay : NSObject
@property (readonly) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static id make(NSString *name) { return [NSClassFromString(name) alloc]; }

/// Twice as many pixels as points, and tall enough for the whole window.
static BOOL useSharpMode(CGDirectDisplayID display) {
    NSDictionary *all = @{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES};
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(display, (__bridge CFDictionaryRef)all));
    for (id each in modes) {
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)each;
        if (CGDisplayModeGetPixelWidth(mode) != 2 * CGDisplayModeGetWidth(mode) || CGDisplayModeGetHeight(mode) < 1000) continue;
        return CGDisplaySetDisplayMode(display, mode, NULL) == kCGErrorSuccess;
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        CGVirtualDisplayDescriptor *descriptor = [make(@"CGVirtualDisplayDescriptor") init];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = @"Screenshots";
        descriptor.maxPixelsWide = 3840;
        descriptor.maxPixelsHigh = 2400;
        descriptor.sizeInMillimeters = CGSizeMake(600, 375);
        descriptor.productID = descriptor.vendorID = descriptor.serialNum = 1;
        CGVirtualDisplay *display = [make(@"CGVirtualDisplay") initWithDescriptor:descriptor];
        CGVirtualDisplaySettings *settings = [make(@"CGVirtualDisplaySettings") init];
        settings.hiDPI = 1;
        settings.modes = @[
            [make(@"CGVirtualDisplayMode") initWithWidth:3840 height:2400 refreshRate:60],
            [make(@"CGVirtualDisplayMode") initWithWidth:1920 height:1200 refreshRate:60],
        ];
        if (!display || ![display applySettings:settings]) { puts("No extra screen"); return 1; }
        [NSThread sleepForTimeInterval:2];
        BOOL isSharp = useSharpMode(display.displayID);
        [NSThread sleepForTimeInterval:2];
        CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display.displayID);
        printf("Extra screen: %zu by %zu points, %zu pixels wide, %s\n", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode),
               CGDisplayModeGetPixelWidth(mode), isSharp ? "sharp" : "not sharp");
        fflush(stdout);
        dispatch_main();
    }
}
