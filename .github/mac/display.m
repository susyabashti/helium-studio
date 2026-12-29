// Gives a virtual Mac a display like the one of a MacBook Pro, for as long as this runs. GitHub's Macs only have 1024 × 768 points.
//
// display <width> <height> [second]    in points, with two pixels to each. It becomes the main display, unless it is the second one.
//
// macOS has no public way to do this, so nothing but tests may use it.

#import <AppKit/AppKit.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property (nonatomic, retain) NSArray<CGVirtualDisplayMode *> *modes;
@property (nonatomic) uint32_t hiDPI;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property (nonatomic, retain) dispatch_queue_t queue;
@property (nonatomic, retain) NSString *name;
@property (nonatomic) uint32_t maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property (nonatomic) CGSize sizeInMillimeters;
@end

@interface CGVirtualDisplay : NSObject
@property (nonatomic, readonly) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

int main(int count, const char *arguments[]) {
    @autoreleasepool {
        if (count < 3) { fprintf(stderr, "display <width> <height> [second]\n"); return 2; }
        uint32_t width = atoi(arguments[1]), height = atoi(arguments[2]);
        BOOL isSecond = count > 3;
        CGVirtualDisplayDescriptor *descriptor = [CGVirtualDisplayDescriptor new];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = isSecond ? @"Projector" : @"Test Display";
        descriptor.maxPixelsWide = width * 2;
        descriptor.maxPixelsHigh = height * 2;
        descriptor.sizeInMillimeters = CGSizeMake(width * 0.2, height * 0.2);
        descriptor.vendorID = 0x4865;
        descriptor.productID = isSecond ? 2 : 1;
        descriptor.serialNum = isSecond ? 2 : 1;
        CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:descriptor];
        CGVirtualDisplaySettings *settings = [CGVirtualDisplaySettings new];
        settings.hiDPI = 1;
        settings.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:width height:height refreshRate:60]];
        if (!display || ![display applySettings:settings]) { fprintf(stderr, "No display.\n"); return 1; }
        [NSThread sleepForTimeInterval:2];

        CGDisplayConfigRef change;
        CGBeginDisplayConfiguration(&change);
        if (!isSecond) {
            // The old one only repeats it, so that the app sees one display.
            CGDirectDisplayID old = CGMainDisplayID();
            CGConfigureDisplayOrigin(change, display.displayID, 0, 0);
            CGConfigureDisplayMirrorOfDisplay(change, old, display.displayID);
        }
        CGError error = CGCompleteDisplayConfiguration(change, kCGConfigureForSession);
        for (NSScreen *screen in NSScreen.screens) {
            printf("%s: %.0f x %.0f points, %.0f pixels each, %ld Hz\n", screen.localizedName.UTF8String, screen.frame.size.width, screen.frame.size.height, screen.backingScaleFactor, screen.maximumFramesPerSecond);
        }
        printf("display %u, main %u, error %d\n", display.displayID, CGMainDisplayID(), error);
        fflush(stdout);
        [NSRunLoop.mainRunLoop run];
    }
}
