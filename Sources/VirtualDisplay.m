#import "VirtualDisplay.h"
#import <CoreGraphics/CoreGraphics.h>
#import <AppKit/AppKit.h>

// --- Private (undocumented) CoreGraphics virtual-display interfaces ---
// Приватные интерфейсы CoreGraphics (не документированы Apple, но работают —
// на них же построены BetterDisplay / Luna / Duet).
@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, copy) NSString *name;
@property(nonatomic, assign) uint32_t maxPixelsWide;
@property(nonatomic, assign) uint32_t maxPixelsHigh;
@property(nonatomic, assign) CGSize sizeInMillimeters;
@property(nonatomic, assign) uint32_t serialNum;
@property(nonatomic, assign) uint32_t productID;
@property(nonatomic, assign) uint32_t vendorID;
@property(nonatomic, copy) void (^terminationHandler)(id, id);
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic, strong) NSArray *modes;
@property(nonatomic, assign) uint32_t hiDPI;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(nonatomic, readonly) uint32_t displayID;
@end

// Keep the display object alive for the whole app lifetime.
// Держим объект дисплея живым всё время работы приложения.
static id gDisplay = nil;

uint32_t MMCreateVirtualDisplay(uint32_t width, uint32_t height, int hidpi) {
    @autoreleasepool {
        @try {
            // Look up the private classes by name (avoids linking private symbols).
            // Находим приватные классы по имени (чтобы не линковать закрытые символы).
            Class descCls = NSClassFromString(@"CGVirtualDisplayDescriptor");
            Class dispCls = NSClassFromString(@"CGVirtualDisplay");
            Class setCls  = NSClassFromString(@"CGVirtualDisplaySettings");
            Class modeCls = NSClassFromString(@"CGVirtualDisplayMode");
            if (!descCls || !dispCls || !setCls || !modeCls) return 0;

            CGVirtualDisplayDescriptor *desc = [[descCls alloc] init];
            desc.queue = dispatch_get_main_queue();
            desc.name = @"MacMonitor Display";
            desc.maxPixelsWide = width;
            desc.maxPixelsHigh = height;
            desc.sizeInMillimeters = CGSizeMake(600, 340);   // ~27" panel · «панель» ~27"
            desc.productID = 0x1234; desc.vendorID = 0x3456; desc.serialNum = 1;
            desc.terminationHandler = ^(id a, id b) {};

            CGVirtualDisplay *disp = [[dispCls alloc] initWithDescriptor:desc];
            CGVirtualDisplaySettings *settings = [[setCls alloc] init];
            settings.hiDPI = hidpi ? 1 : 0;
            CGVirtualDisplayMode *mode = [[modeCls alloc] initWithWidth:width height:height refreshRate:60.0];
            settings.modes = @[mode];

            if (![disp applySettings:settings]) return 0;
            gDisplay = disp;                                 // retain it · держим ссылку
            return disp.displayID;
        } @catch (NSException *e) {
            return 0;
        }
    }
}

void MMDestroyVirtualDisplay(void) { gDisplay = nil; }
