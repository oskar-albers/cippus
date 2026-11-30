#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <poll.h>
#import <signal.h>
#import <unistd.h>

@interface ProviderButton : NSButton
@end

@implementation ProviderButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
@end

static NSPasteboardType const ProviderDragType = @"local.oskar.notchlimits.provider";

@interface ProviderLogoButton : ProviderButton <NSDraggingSource>
@property (copy) void (^dragStateChanged)(BOOL dragging);
@end

@implementation ProviderLogoButton

- (NSImage *)tileDragImage {
    NSView *tile = self.superview;
    [tile layoutSubtreeIfNeeded];
    NSRect bounds = tile.bounds;
    NSBitmapImageRep *bitmap = [tile bitmapImageRepForCachingDisplayInRect:bounds];
    if (!bitmap) return nil;
    [tile cacheDisplayInRect:bounds toBitmapImageRep:bitmap];
    NSImage *content = [[NSImage alloc] initWithSize:bounds.size];
    [content addRepresentation:bitmap];
    NSSize size = NSMakeSize(NSWidth(bounds) + 8, NSHeight(bounds) + 4);
    return [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:7 yRadius:7] fill];
        [content drawInRect:NSInsetRect(rect, 4, 2)];
        return YES;
    }];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint start = event.locationInWindow;
    for (;;) {
        NSEvent *next = [self.window nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged];
        if (!next) return;
        NSPoint point = next.locationInWindow;
        if (next.type == NSEventTypeLeftMouseUp) {
            NSView *group = self.superview;
            if (NSPointInRect([group convertPoint:point fromView:nil], group.bounds)) [self performClick:nil];
            return;
        }
        if (hypot(point.x - start.x, point.y - start.y) < 4) continue;

        NSPasteboardItem *payload = [NSPasteboardItem new];
        [payload setString:self.identifier forType:ProviderDragType];
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:payload];
        NSView *tile = self.superview;
        NSImage *image = [self tileDragImage];
        NSPoint cursor = [self convertPoint:point fromView:nil];
        NSRect frame = NSMakeRect(cursor.x - 9, cursor.y - 9, 18, 18);
        if (image) {
            NSPoint grab = [self convertPoint:start fromView:nil];
            frame = NSInsetRect([self convertRect:tile.bounds fromView:tile], -4, -2);
            frame = NSOffsetRect(frame, cursor.x - grab.x, cursor.y - grab.y);
        }
        [item setDraggingFrame:frame contents:image ?: self.image];
        self.dragStateChanged(YES);
        tile.alphaValue = 0.40;
        NSDraggingSession *session = [self beginDraggingSessionWithItems:@[item] event:next source:self];
        session.animatesToStartingPositionsOnCancelOrFail = YES;
        return;
    }
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point operation:(NSDragOperation)operation {
    self.superview.alphaValue = 1;
    self.dragStateChanged(NO);
}
@end

@interface ProviderDropView : NSView <NSDraggingDestination>
@property (copy) BOOL (^moveProvider)(NSString *provider, NSString *before);
@property (weak) NSStackView *providerRow;
@property NSArray<NSStackView *> *providerRows;
@property NSView *insertionMarker;
@property (weak) ProviderDropView *extendedTarget;
@property BOOL snapToStart;
@end

@implementation ProviderDropView

- (NSStackView *)rowForY:(CGFloat)y {
    NSArray *rows = self.providerRows;
    for (NSStackView *row in rows) {
        NSRect frame = [row convertRect:row.bounds toView:self];
        if (y >= NSMinY(frame)) return row;
    }
    return rows.lastObject ?: self.providerRow;
}

- (NSString *)insertionBefore:(NSPoint)point markerX:(CGFloat *)markerX {
    CGFloat x = NSMidX(self.bounds);
    NSStackView *row = [self rowForY:point.y];
    for (NSView *group in row.arrangedSubviews) {
        if (!group.identifier) continue;
        NSRect frame = [group convertRect:group.bounds toView:self];
        if (point.x < NSMidX(frame)) {
            if (markerX) *markerX = NSMinX(frame) - 3;
            return group.identifier;
        }
        x = NSMaxX(frame) + 3;
    }
    if (markerX) *markerX = x;
    NSUInteger rowIndex = [self.providerRows indexOfObjectIdenticalTo:row];
    if (row && rowIndex != NSNotFound && rowIndex + 1 < self.providerRows.count) {
        return self.providerRows[rowIndex + 1].arrangedSubviews.firstObject.identifier;
    }
    return nil;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    return [self draggingUpdated:sender];
}

- (NSPoint)insertionPointForDrag:(id<NSDraggingInfo>)sender {
    if (self.extendedTarget) {
        NSPoint local = [self convertPoint:sender.draggingLocation fromView:nil];
        return NSMakePoint(self.snapToStart ? -1 : NSWidth(self.extendedTarget.bounds) + 1, local.y);
    }
    return [self convertPoint:sender.draggingLocation fromView:nil];
}

- (void)highlightInsertionAt:(NSPoint)point {
    self.layer.backgroundColor = [NSColor colorWithWhite:0.18 alpha:1].CGColor;
    CGFloat x;
    [self insertionBefore:point markerX:&x];
    if (!self.insertionMarker) {
        self.insertionMarker = [NSView new];
        self.insertionMarker.wantsLayer = YES;
        self.insertionMarker.layer.backgroundColor = NSColor.whiteColor.CGColor;
        self.insertionMarker.layer.cornerRadius = 1;
        [self addSubview:self.insertionMarker];
    }
    NSStackView *row = [self rowForY:point.y];
    NSRect rowBounds = row ? [row convertRect:row.bounds toView:self] : self.bounds;
    self.insertionMarker.frame = NSMakeRect(x - 1, NSMinY(rowBounds) + 5, 2, MAX(0, NSHeight(rowBounds) - 10));
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    if (![sender.draggingSource isKindOfClass:ProviderLogoButton.class]) return NSDragOperationNone;
    [self.extendedTarget ?: self highlightInsertionAt:[self insertionPointForDrag:sender]];
    return NSDragOperationMove;
}

- (void)clearInsertion {
    [self.insertionMarker removeFromSuperview];
    self.insertionMarker = nil;
    self.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:1].CGColor;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    [self.extendedTarget ?: self clearInsertion];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    if (![sender.draggingSource isKindOfClass:ProviderLogoButton.class]) return NO;
    NSString *provider = [sender.draggingPasteboard stringForType:ProviderDragType];
    ProviderDropView *target = self.extendedTarget ?: self;
    NSString *before = [target insertionBefore:[self insertionPointForDrag:sender] markerX:NULL];
    return provider && target.moveProvider && target.moveProvider(provider, before);
}
@end

@interface NotchSettingsPanel : NSPanel
@property (copy) void (^dismissAction)(void);
@end

@implementation NotchSettingsPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (NSTimeInterval)animationResizeTime:(NSRect)frame { return 0.22; }
- (void)cancelOperation:(id)sender { if (self.dismissAction) self.dismissAction(); }
@end

@interface QuotaLabel : NSTextField
@property NSTrackingArea *hoverArea;
@property (weak) ProviderLogoButton *providerButton;
@property NSString *quotaKey;
@property BOOL hovering;
@property NSString *usageText;
@property NSString *usageTitle;
@property NSDate *resetDate;
- (void)updateDisplay;
@end

@implementation QuotaLabel

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)mouseDown:(NSEvent *)event {
    if (self.providerButton) [self.providerButton mouseDown:event];
    else [super mouseDown:event];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect | NSTrackingActiveAlways | NSTrackingMouseEnteredAndExited
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}

- (void)mouseEntered:(NSEvent *)event {
    self.hovering = YES;
    [self updateDisplay];
}

- (void)mouseExited:(NSEvent *)event {
    self.hovering = NO;
    [self updateDisplay];
}

- (void)updateDisplay {
    if (!self.hovering) {
        self.stringValue = self.usageText ?: @"—";
        return;
    }
    if (!self.resetDate) {
        self.stringValue = @"—";
        return;
    }
    NSInteger minutes = (NSInteger)ceil(self.resetDate.timeIntervalSinceNow / 60.0);
    if (minutes <= 0) {
        self.stringValue = @"now";
    } else if (minutes >= 1440) {
        self.stringValue = [NSString stringWithFormat:@"%ldd", minutes / 1440];
    } else if (minutes >= 60) {
        self.stringValue = [NSString stringWithFormat:@"%ldh", minutes / 60];
    } else {
        self.stringValue = [NSString stringWithFormat:@"%ldm", minutes];
    }
}

@end

static NSArray<NSDictionary *> *BuiltInProviders(void) {
    return @[
        @{@"id": @"antigravity", @"name": @"Antigravity", @"weeklyOnly": @NO},
        @{@"id": @"claude", @"name": @"Claude Code", @"weeklyOnly": @NO},
        @{@"id": @"codex", @"name": @"Codex", @"weeklyOnly": @YES},
        @{@"id": @"opencode", @"name": @"OpenCode Go", @"optional": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"monthly"]},
        @{@"id": @"devin", @"name": @"Devin", @"optional": @YES,
            @"periods": @[@"daily", @"weekly"]},
        @{@"id": @"pi", @"name": @"Pi", @"optional": @YES,
            @"periods": @[@"fiveHour", @"weekly"]},
        @{@"id": @"omp", @"name": @"Oh My Pi", @"optional": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"daily", @"monthly"]},
        @{@"id": @"cursor", @"name": @"Cursor", @"optional": @YES, @"viaOMP": @YES,
            @"periods": @[@"weekly", @"monthly"]},
        @{@"id": @"grok", @"name": @"Grok Build", @"optional": @YES, @"viaOMP": @YES,
            @"periods": @[@"weekly"]},
        @{@"id": @"muse", @"name": @"Muse Code", @"optional": @YES, @"periods": @[@"fiveHour", @"weekly"]},
        @{@"id": @"kimi", @"name": @"Kimi Code", @"optional": @YES, @"viaOMP": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"monthly"]},
        @{@"id": @"minimax", @"name": @"MiniMax", @"optional": @YES, @"viaOMP": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"daily", @"monthly"]},
        @{@"id": @"zcode", @"name": @"ZCode", @"optional": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"monthly"]},
        @{@"id": @"glm", @"name": @"GLM Coding Plan", @"optional": @YES,
            @"periods": @[@"fiveHour", @"weekly", @"daily", @"monthly"]},
        @{@"id": @"gemini", @"name": @"Gemini CLI", @"optional": @YES, @"periods": @[@"daily"]}
    ];
}

static NSImage *ProviderLogo(NSString *identifier) {
    NSURL *url = [NSBundle.mainBundle URLForResource:identifier withExtension:@"png"];
    NSImage *logo = url ? [[NSImage alloc] initWithContentsOfURL:url] : nil;
    if ([@[@"opencode", @"devin", @"pi", @"omp", @"cursor", @"grok", @"fx", @"hermes"] containsObject:identifier]) logo.template = YES;
    return logo;
}

static NSString *QuotaPeriod(NSString *key) {
    if ([key isEqualToString:@"daily"]) return @"Daily";
    if ([key isEqualToString:@"weekly"]) return @"Weekly";
    if ([key isEqualToString:@"monthly"]) return @"Monthly";
    return @"5-hour";
}

static NSArray<NSString *> *ProviderPeriods(NSDictionary *provider) {
    return provider[@"periods"] ?: ([provider[@"weeklyOnly"] boolValue] ? @[@"weekly"] : @[@"fiveHour", @"weekly"]);
}

static id ReadJSON(NSURL *executable, NSArray<NSString *> *arguments) {
    NSTask *task = [NSTask new];
    NSPipe *pipe = [NSPipe pipe];
    task.executableURL = executable;
    task.arguments = arguments;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = pipe;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    dispatch_semaphore_t exited = dispatch_semaphore_create(0);
    task.terminationHandler = ^(NSTask *completed) { dispatch_semaphore_signal(exited); };
    if (![task launchAndReturnError:nil]) return nil;

    NSFileHandle *input = pipe.fileHandleForReading;
    struct pollfd descriptor = { .fd = input.fileDescriptor, .events = POLLIN };
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 20;
    NSMutableData *data = [NSMutableData data];
    BOOL complete = NO;
    while (data.length <= 64 * 1024) {
        double remaining = deadline - NSProcessInfo.processInfo.systemUptime;
        if (remaining <= 0 || poll(&descriptor, 1, (int)ceil(remaining * 1000)) <= 0) break;
        char buffer[4096];
        ssize_t count = read(descriptor.fd, buffer, sizeof(buffer));
        if (count == 0) complete = YES;
        if (count <= 0) break;
        [data appendBytes:buffer length:(NSUInteger)count];
    }
    [input closeFile];
    NSTimeInterval remaining = fmax(0, deadline - NSProcessInfo.processInfo.systemUptime);
    if (!complete || dispatch_semaphore_wait(exited, dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(remaining * NSEC_PER_SEC))) != 0) {
        if (task.running) kill(task.processIdentifier, SIGKILL);
        return nil;
    }
    if (task.terminationStatus != 0) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

static NSDictionary *ReadQuotas(NSURL *executable, NSArray<NSString *> *arguments) {
    id result = ReadJSON(executable, arguments);
    return [result isKindOfClass:NSDictionary.class] ? result : nil;
}

static NSNumber *QuotaNumber(id value, double maximum) {
    if (![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return nil;
    double number = [value doubleValue];
    return isfinite(number) && number >= 0 && number <= maximum ? value : nil;
}

static NSTextField *DetailLabel(NSString *text, CGFloat size, NSFontWeight weight, NSColor *color,
                               NSRect frame) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.frame = frame;
    return label;
}

@interface RefreshButton : NSButton
@property NSImage *restingImage;
@property NSView *spinningGlyph;
@end
@implementation RefreshButton
@end

static NSBitmapImageRep *RefreshGlyphBitmap(NSImage *image, NSColor *tint) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:36 pixelsHigh:36 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSSize size = image.size;
    if (!bitmap || size.width <= 0 || size.height <= 0) return nil;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    NSRect canvas = NSMakeRect(0, 0, 36, 36);
    [NSColor.clearColor setFill];
    NSRectFillUsingOperation(canvas, NSCompositingOperationCopy);
    CGFloat scale = MIN(28 / size.width, 28 / size.height);
    size.width *= scale;
    size.height *= scale;
    [image drawInRect:NSMakeRect((36 - size.width) / 2, (36 - size.height) / 2, size.width, size.height)];
    [tint setFill];
    NSRectFillUsingOperation(canvas, NSCompositingOperationSourceAtop);
    [NSGraphicsContext restoreGraphicsState];
    return bitmap;
}

static void SetRefreshSpinning(RefreshButton *button, BOOL spinning) {
    if (!button) return;
    button.enabled = !spinning;
    if (!spinning) {
        if (button.spinningGlyph) {
            [button.spinningGlyph removeFromSuperview];
            button.spinningGlyph = nil;
            button.image = button.restingImage;
            button.restingImage = nil;
        }
        return;
    }
    if (button.spinningGlyph) return;
    NSBitmapImageRep *bitmap = RefreshGlyphBitmap(button.image, button.contentTintColor ?: NSColor.labelColor);
    if (!bitmap) return;
    button.restingImage = button.image;
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(
        NSMidX(button.bounds) - 9, NSMidY(button.bounds) - 9, 18, 18)];
    host.wantsLayer = YES;
    button.image = nil;
    [button addSubview:host];
    button.spinningGlyph = host;

    // Animate a layer we own. AppKit can use a different anchor for its view backing layers.
    CALayer *glyph = [CALayer layer];
    glyph.contents = (__bridge id)bitmap.CGImage;
    glyph.contentsScale = 2;
    glyph.bounds = CGRectMake(0, 0, 18, 18);
    glyph.anchorPoint = CGPointMake(0.5, 0.5);
    glyph.position = CGPointMake(NSMidX(host.bounds), NSMidY(host.bounds));
    [host.layer addSublayer:glyph];

    CABasicAnimation *rotation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotation.fromValue = @0;
    rotation.toValue = @(-2 * M_PI);
    rotation.duration = 0.8;
    rotation.repeatCount = HUGE_VALF;
    [glyph addAnimation:rotation forKey:@"refreshSpin"];
}

static NSColor *ProviderTitleColor(NSString *identifier) {
    NSDictionary<NSString *, NSArray<NSColor *> *> *colors = @{
        @"antigravity": @[[NSColor colorWithSRGBRed:49/255.0 green:134/255.0 blue:1 alpha:1],
                         [NSColor colorWithSRGBRed:0.12 green:0.34 blue:0.69 alpha:1]],
        @"claude": @[[NSColor colorWithSRGBRed:217/255.0 green:119/255.0 blue:87/255.0 alpha:1],
                     [NSColor colorWithSRGBRed:0.62 green:0.28 blue:0.18 alpha:1]],
        @"codex": @[[NSColor colorWithSRGBRed:177/255.0 green:167/255.0 blue:1 alpha:1],
                    [NSColor colorWithSRGBRed:0.31 green:0.27 blue:0.67 alpha:1]]
    };
    NSArray<NSColor *> *pair = colors[identifier];
    if (!pair) return NSColor.labelColor;
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        NSAppearanceName match = [appearance bestMatchFromAppearancesWithNames:@[
            NSAppearanceNameDarkAqua, NSAppearanceNameAqua
        ]];
        return [match isEqualToString:NSAppearanceNameDarkAqua] ? pair.firstObject : pair.lastObject;
    }];
}

static void StyleSurface(NSView *view, NSColor *color, CGFloat radius) {
    view.wantsLayer = YES;
    view.layer.backgroundColor = color.CGColor;
    view.layer.cornerRadius = radius;
}

@interface NotchLimits : NSObject <NSApplicationDelegate>
@property NSArray<NSPanel *> *panels;
@property NSPanel *notchBackground;
@property NSMutableDictionary<NSString *, NSArray<QuotaLabel *> *> *labels;
@property NSTimer *timer;
@property BOOL refreshing;
@property BOOL refreshQueued;
@property NSMutableArray<NSDictionary *> *customProviders;
@property NSMutableSet<NSString *> *hiddenProviders;
@property NSMutableSet<NSString *> *enabledOptionalProviders;
@property NSString *springProvider;
@property NSMutableDictionary<NSString *, NSMutableDictionary *> *snapshots;
@property NotchSettingsPanel *settingsPanel;
@property NSView *settingsContent;
@property NSPoint settingsAttachment;
@property NSMutableDictionary<NSString *, NSString *> *providerSides;
@property NSArray<NSString *> *providerOrder;
@property RefreshButton *detailsRefreshButton;
@property BOOL draggingProvider;
@property NSArray<NSPanel *> *extendedDropPanels;
@property NSStatusItem *settingsStatusItem;
@property NSScrollView *providerScroll;
@property RefreshButton *scanButton;
@property NSTextField *scanStatus;
@property NSArray<NSDictionary *> *discovered;
@property NSDate *claudeRetryAt;
@property NSUInteger claudeRateLimitCount;
- (void)updateProviderList;
@property NSPopover *details;
@property NSString *detailsName;
@property NSImage *detailsLogo;
@property NSPanel *notchMenu;
@property NSRect notchHoverZone;
@property NSTimer *hoverTimer;
@property NSTimer *leaveTimer;
@property id globalMouseMonitor;
@property id localMouseMonitor;
@property NSPoint lastPointer;
@property NSString *detailsProvider;
- (void)show:(NSDictionary *)quotas;
- (void)renderQuotas;
- (void)updateDetails;
- (void)refresh:(id)sender;
@end

@implementation NotchLimits

- (BOOL)isProviderShown:(NSDictionary *)provider {
    NSString *identifier = provider[@"id"];
    return [provider[@"optional"] boolValue] ? [self.enabledOptionalProviders containsObject:identifier]
        : ![self.hiddenProviders containsObject:identifier];
}

- (NSArray<NSString *> *)quotaKeysForProvider:(NSString *)identifier {
    for (NSDictionary *provider in [BuiltInProviders() arrayByAddingObjectsFromArray:self.customProviders ?: @[]]) {
        if ([provider[@"id"] isEqualToString:identifier]) return ProviderPeriods(provider);
    }
    return @[];
}

- (NSStackView *)group:(NSString *)provider name:(NSString *)name periods:(NSArray<NSString *> *)periods {
    ProviderLogoButton *logo = [ProviderLogoButton new];
    __weak NotchLimits *app = self;
    logo.dragStateChanged = ^(BOOL dragging) { [app setProviderDragging:dragging]; };
    logo.target = self;
    logo.action = @selector(showDetails:);
    logo.identifier = provider;
    logo.bordered = NO;
    logo.imagePosition = NSImageOnly;
    logo.imageScaling = NSImageScaleProportionallyDown;
    logo.accessibilityLabel = [name stringByAppendingString:@" quota details"];
    logo.image = ProviderLogo(provider)
        ?: [NSImage imageWithSystemSymbolName:@"gauge" accessibilityDescription:name];
    logo.contentTintColor = NSColor.whiteColor;
    logo.toolTip = name;
    [logo.widthAnchor constraintEqualToConstant:14].active = YES;
    [logo.heightAnchor constraintEqualToConstant:14].active = YES;

    NSMutableArray<QuotaLabel *> *values = [NSMutableArray array];
    for (NSString *key in [periods subarrayWithRange:NSMakeRange(0, MIN(2, periods.count))]) {
        QuotaLabel *label = [QuotaLabel new];
        label.providerButton = logo;
        label.quotaKey = key;
        label.editable = NO;
        label.selectable = NO;
        label.bezeled = NO;
        label.drawsBackground = NO;
        label.stringValue = @"—";
        label.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightBold];
        label.textColor = NSColor.whiteColor;
        label.alignment = NSTextAlignmentCenter;
        label.usageTitle = [NSString stringWithFormat:@"%@ · %@ used", name, QuotaPeriod(key)];
        label.toolTip = label.usageTitle;
        label.accessibilityLabel = label.usageTitle;
        [label.widthAnchor constraintEqualToConstant:32].active = YES;
        [label.heightAnchor constraintEqualToConstant:14].active = YES;
        [values addObject:label];
    }
    self.labels[provider] = values;
    NSStackView *percentages = [NSStackView stackViewWithViews:values];
    percentages.orientation = NSUserInterfaceLayoutOrientationVertical;
    percentages.alignment = NSLayoutAttributeCenterX;
    percentages.spacing = 0;
    NSStackView *group = [NSStackView stackViewWithViews:@[logo, percentages]];
    group.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    group.alignment = NSLayoutAttributeCenterY;
    group.spacing = 2;
    group.identifier = provider;
    return group;
}

- (NSStackView *)providerRowWithGroups:(NSArray<NSStackView *> *)groups {
    NSStackView *row = [NSStackView stackViewWithViews:groups];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.edgeInsets = NSEdgeInsetsMake(0, 4, 0, 4);
    row.spacing = 6;
    return row;
}

- (NSPanel *)panelWithGroups:(NSArray<NSStackView *> *)groups {
    NSStackView *row = [self providerRowWithGroups:groups];
    return [self panelWithContent:row rows:@[row] size:NSMakeSize(ceil(row.fittingSize.width), 28)];
}

- (NSPanel *)panelWithRows:(NSArray<NSArray<NSStackView *> *> *)groups onLeft:(BOOL)onLeft {
    if (groups.count <= 1) return [self panelWithGroups:groups.firstObject ?: @[]];
    NSMutableArray<NSStackView *> *rows = [NSMutableArray array];
    CGFloat width = 0;
    for (NSArray *group in groups) {
        NSStackView *row = [self providerRowWithGroups:group];
        [row.heightAnchor constraintEqualToConstant:32].active = YES;
        [rows addObject:row];
        width = MAX(width, ceil(row.fittingSize.width));
    }
    NSStackView *column = [NSStackView stackViewWithViews:rows];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = onLeft ? NSLayoutAttributeTrailing : NSLayoutAttributeLeading;
    column.spacing = 0;
    return [self panelWithContent:column rows:rows size:NSMakeSize(width, rows.count * 32)];
}

- (NSPanel *)panelWithContent:(NSStackView *)row rows:(NSArray<NSStackView *> *)rows size:(NSSize)size {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.level = NSStatusWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
    panel.releasedWhenClosed = NO;

    NSView *view = [[ProviderDropView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    panel.contentView = view;
    ((ProviderDropView *)view).providerRow = rows.firstObject;
    ((ProviderDropView *)view).providerRows = rows;
    view.wantsLayer = YES;
    view.layer.backgroundColor = NSColor.blackColor.CGColor;
    view.layer.cornerRadius = 8;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [row.centerYAnchor constraintEqualToAnchor:view.centerYAnchor]
    ]];
    view.menu = [self appMenu];
    return panel;
}

- (NSMenu *)appMenu {
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Settings…" action:@selector(showSettings:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Refresh Limits" action:@selector(refresh:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Quit Notch Limits" action:@selector(quit:) keyEquivalent:@""].target = self;
    return menu;
}

- (NSArray<NSDictionary *> *)orderedProviders {
    NSArray *available = [BuiltInProviders() arrayByAddingObjectsFromArray:self.customProviders ?: @[]];
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:available.count];
    NSMutableDictionary *remaining = [NSMutableDictionary dictionaryWithCapacity:available.count];
    for (NSDictionary *provider in available) remaining[provider[@"id"]] = provider;
    for (NSString *identifier in self.providerOrder) {
        NSDictionary *provider = remaining[identifier];
        if (!provider) continue;
        [ordered addObject:provider];
        [remaining removeObjectForKey:identifier];
    }
    for (NSDictionary *provider in available) {
        if (remaining[provider[@"id"]]) [ordered addObject:provider];
    }
    return ordered;
}

- (void)rebuildStrip {
    [self.details close];
    for (NSPanel *panel in self.panels) [panel close];
    self.labels = [NSMutableDictionary dictionary];
    NSMutableArray *left = [NSMutableArray array];
    NSMutableArray *right = [NSMutableArray array];
    for (NSDictionary *provider in [self orderedProviders]) {
        NSString *identifier = provider[@"id"];
        if (![self isProviderShown:provider]) continue;
        NSStackView *group = [self group:identifier name:provider[@"name"] periods:ProviderPeriods(provider)];
        NSString *side = self.providerSides[identifier];
        BOOL onLeft = side ? [side isEqualToString:@"left"]
            : [identifier isEqualToString:@"antigravity"] || [identifier isEqualToString:@"claude"];
        [(onLeft ? left : right) addObject:group];
    }
    NSMutableArray *leftRows = [NSMutableArray array];
    NSMutableArray *rightRows = [NSMutableArray array];
    NSUInteger l = 0, r = 0;
    while (l < left.count || r < right.count) {
        NSUInteger remainingLeft = left.count - l;
        NSUInteger remainingRight = right.count - r;
        NSUInteger leftCount = MIN(3, remainingLeft);
        NSUInteger rightCount = MIN(3, remainingRight);
        leftCount += MIN(6 - leftCount - rightCount, remainingLeft - leftCount);
        rightCount += MIN(6 - leftCount - rightCount, remainingRight - rightCount);
        if (leftCount) [leftRows addObject:[left subarrayWithRange:NSMakeRange(l, leftCount)]];
        if (rightCount) [rightRows addObject:[right subarrayWithRange:NSMakeRange(r, rightCount)]];
        l += leftCount;
        r += rightCount;
    }
    self.panels = @[[self panelWithRows:leftRows onLeft:YES], [self panelWithRows:rightRows onLeft:NO]];
    self.panels.firstObject.alphaValue = left.count ? 1 : 0;
    self.panels.lastObject.alphaValue = right.count ? 1 : 0;
    __weak NotchLimits *app = self;
    for (NSUInteger index = 0; index < self.panels.count; index++) {
        NSString *side = index == 0 ? @"left" : @"right";
        ProviderDropView *drop = (ProviderDropView *)self.panels[index].contentView;
        [drop registerForDraggedTypes:@[ProviderDragType]];
        drop.moveProvider = ^BOOL(NSString *provider, NSString *before) {
            return [app moveProvider:provider toSide:side before:before];
        };
    }
    if (self.labels.count == 0 && !self.settingsStatusItem) {
        self.settingsStatusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        self.settingsStatusItem.button.title = @"Limits";
        self.settingsStatusItem.menu = [self appMenu];
    } else if (self.labels.count > 0 && self.settingsStatusItem) {
        [NSStatusBar.systemStatusBar removeStatusItem:self.settingsStatusItem];
        self.settingsStatusItem = nil;
    }
    [self positionStrip];
    [self renderQuotas];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.customProviders = [[defaults arrayForKey:@"CustomProviders"] mutableCopy] ?: [NSMutableArray array];
    self.providerSides = [[defaults dictionaryForKey:@"ProviderSides"] mutableCopy] ?: [NSMutableDictionary dictionary];
    self.providerOrder = [defaults arrayForKey:@"ProviderOrder"];
    self.hiddenProviders = [NSMutableSet setWithArray:[defaults arrayForKey:@"HiddenProviders"] ?: @[]];
    self.enabledOptionalProviders = [NSMutableSet setWithArray:[defaults arrayForKey:@"EnabledOptionalProviders"] ?: @[]];
    self.snapshots = [NSMutableDictionary dictionary];
    id priorRetry = [defaults objectForKey:@"ClaudeQuotaRetryAt"];
    if ([priorRetry isKindOfClass:NSDate.class]) self.claudeRetryAt = priorRetry;
    self.claudeRateLimitCount = MAX(0, [defaults integerForKey:@"ClaudeQuotaRateLimitCount"]);
    self.notchBackground = [self panelWithGroups:@[]];
    self.notchBackground.contentView.layer.cornerRadius = 0;
    self.notchBackground.ignoresMouseEvents = YES;
    [self rebuildStrip];
    [self watchNotchPointer];
    if (![defaults boolForKey:@"DidShowNotchSettingsHint"] && !NSIsEmptyRect(self.notchHoverZone)) {
        self.lastPointer = NSEvent.mouseLocation;
        [self openNotchMenu:nil];
        self.leaveTimer = [NSTimer scheduledTimerWithTimeInterval:8 target:self
            selector:@selector(closeNotchMenu:) userInfo:nil repeats:NO];
        [defaults setBool:YES forKey:@"DidShowNotchSettingsHint"];
    }
    [self refresh:nil];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:60 target:self
        selector:@selector(refresh:) userInfo:nil repeats:YES];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    [self positionStrip];
}

- (void)positionStrip {
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (candidate.safeAreaInsets.top > 0) {
            screen = candidate;
            break;
        }
    }
    if (!screen) return;

    NSRect left = screen.auxiliaryTopLeftArea;
    NSRect right = screen.auxiliaryTopRightArea;
    BOOL hasNotch = !NSIsEmptyRect(left) && !NSIsEmptyRect(right);
    NSPanel *leftPanel = self.panels.firstObject;
    NSPanel *rightPanel = self.panels.lastObject;
    leftPanel.contentView.layer.maskedCorners = kCALayerMinXMinYCorner;
    rightPanel.contentView.layer.maskedCorners = kCALayerMaxXMinYCorner;
    CGFloat leftWidth = NSWidth(leftPanel.frame);
    CGFloat rightWidth = NSWidth(rightPanel.frame);
    CGFloat center = round(NSMidX(screen.frame) + (leftWidth - rightWidth) / 2);
    CGFloat leftX = hasNotch ? NSMaxX(left) - leftWidth : center - leftWidth;
    CGFloat rightX = hasNotch ? NSMinX(right) : center;
    NSUInteger leftRows = ((ProviderDropView *)leftPanel.contentView).providerRows.count;
    NSUInteger rightRows = ((ProviderDropView *)rightPanel.contentView).providerRows.count;
    CGFloat leftHeight = leftRows > 1 ? leftRows * 32 : hasNotch ? NSHeight(left) : 28;
    CGFloat rightHeight = rightRows > 1 ? rightRows * 32 : hasNotch ? NSHeight(right) : 28;
    CGFloat leftY = (hasNotch ? NSMaxY(left) : NSMaxY(screen.visibleFrame)) - leftHeight;
    CGFloat rightY = (hasNotch ? NSMaxY(right) : NSMaxY(screen.visibleFrame)) - rightHeight;
    [leftPanel setFrame:NSMakeRect(leftX, leftY, leftWidth, leftHeight) display:YES];
    [rightPanel setFrame:NSMakeRect(rightX, rightY, rightWidth, rightHeight) display:YES];
    self.notchHoverZone = hasNotch
        ? NSMakeRect(NSMaxX(left), NSMinY(left) - 10, NSMinX(right) - NSMaxX(left), NSHeight(left) + 10)
        : NSZeroRect;
    self.settingsAttachment = NSMakePoint(hasNotch ? (NSMaxX(left) + NSMinX(right)) / 2 : NSMidX(screen.frame),
        hasNotch ? NSMinY(left) + 1 : NSMaxY(screen.visibleFrame));
    if (self.settingsPanel && NSWidth(self.settingsContent.frame) != [self settingsWidth]) {
        [self updateProviderList];
    } else if (self.settingsPanel.visible) {
        [self positionSettingsPanel];
    }
    if (self.notchMenu.visible) [self positionNotchMenu];
    if (hasNotch && (leftPanel.alphaValue || rightPanel.alphaValue)) {
        CGFloat seamOverlap = 1;
        [self.notchBackground setFrame:NSMakeRect(NSMaxX(left) - seamOverlap, NSMinY(left),
            NSMinX(right) - NSMaxX(left) + 2 * seamOverlap, NSHeight(left)) display:YES];
        [self.notchBackground orderFrontRegardless];
    } else {
        [self.notchBackground orderOut:nil];
    }
    for (NSPanel *panel in self.panels) {
        if (panel.alphaValue) [panel orderFrontRegardless];
    }
}

- (BOOL)moveProvider:(NSString *)provider toSide:(NSString *)side before:(NSString *)before {
    if (!self.labels[provider]) return NO;
    self.springProvider = provider;
    if ([provider isEqualToString:before]) return YES;
    NSMutableArray *order = [[[self orderedProviders] valueForKey:@"id"] mutableCopy];
    [order removeObject:provider];
    NSUInteger target = before ? [order indexOfObject:before] : NSNotFound;
    [order insertObject:provider atIndex:target == NSNotFound ? order.count : target];
    self.providerOrder = order;
    self.providerSides[provider] = side;
    [NSUserDefaults.standardUserDefaults setObject:self.providerSides forKey:@"ProviderSides"];
    [NSUserDefaults.standardUserDefaults setObject:order forKey:@"ProviderOrder"];
    return YES;
}

- (void)showExtendedDropPanels {
    NSScreen *screen = self.panels.firstObject.screen ?: self.panels.lastObject.screen;
    if (!screen) return;
    NSMutableArray *extensions = [NSMutableArray array];
    for (NSUInteger index = 0; index < self.panels.count; index++) {
        NSPanel *strip = self.panels[index];
        BOOL left = index == 0;
        CGFloat start = left ? NSMinX(screen.frame) : NSMaxX(strip.frame);
        CGFloat end = left ? NSMinX(strip.frame) : NSMaxX(screen.frame);
        if (end <= start) continue;
        NSRect frame = NSMakeRect(start, NSMinY(strip.frame), end - start, NSHeight(strip.frame));
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        panel.level = strip.level;
        panel.opaque = NO;
        panel.backgroundColor = [NSColor colorWithWhite:0 alpha:0.04];
        panel.hasShadow = NO;
        panel.hidesOnDeactivate = NO;
        panel.collectionBehavior = strip.collectionBehavior;
        ProviderDropView *view = [[ProviderDropView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))];
        view.extendedTarget = (ProviderDropView *)strip.contentView;
        view.snapToStart = left;
        [view registerForDraggedTypes:@[ProviderDragType]];
        panel.contentView = view;
        [panel orderWindow:NSWindowBelow relativeTo:strip.windowNumber];
        [extensions addObject:panel];
    }
    self.extendedDropPanels = extensions;
}

- (void)setProviderDragging:(BOOL)dragging {
    self.draggingProvider = dragging;
    if (!dragging) {
        for (NSPanel *panel in self.extendedDropPanels) [panel orderOut:nil];
        self.extendedDropPanels = nil;
        NSString *landed = self.springProvider;
        self.springProvider = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self rebuildStrip];
            if (landed && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
                NSView *tile = self.labels[landed].firstObject.providerButton.superview;
                tile.wantsLayer = YES;
                CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
                spring.fromValue = @0.82;
                spring.toValue = @1;
                spring.mass = 0.55;
                spring.stiffness = 240;
                spring.damping = 13;
                spring.duration = spring.settlingDuration;
                [tile.layer addAnimation:spring forKey:@"snapSpring"];
            }
        });
        return;
    }
    [self.details close];
    [self.notchMenu orderOut:nil];
    for (NSPanel *panel in self.panels) {
        if (!panel.alphaValue) {
            [panel setContentSize:NSMakeSize(50, NSHeight(panel.frame))];
            panel.alphaValue = 1;
        }
        panel.contentView.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:1].CGColor;
    }
    [self positionStrip];
    [self showExtendedDropPanels];
}

- (void)refresh:(id)sender {
    if (self.refreshing) {
        if (sender != self.timer) self.refreshQueued = YES;
        return;
    }
    self.refreshing = YES;
    if (self.details.shown) SetRefreshSpinning(self.detailsRefreshButton, YES);
    NSURL *helper = [NSBundle.mainBundle URLForAuxiliaryExecutable:@"provider-limits"];
    NSArray *custom = [self.customProviders copy];
    NSMutableDictionary *quotas = [NSMutableDictionary dictionary];
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    dispatch_group_t group = dispatch_group_create();
    NSMutableArray<NSString *> *requested = [NSMutableArray array];
    for (NSDictionary *provider in BuiltInProviders()) {
        NSString *identifier = provider[@"id"];
        if (![self isProviderShown:provider]) continue;
        if ([identifier isEqualToString:@"claude"] && self.claudeRetryAt.timeIntervalSinceNow > 0) continue;
        [requested addObject:identifier];
    }
    NSArray *arguments = @[@"--json", [@"--only=" stringByAppendingString:[requested componentsJoinedByString:@","]]];
    if (helper && requested.count) {
        dispatch_group_async(group, queue, ^{
            NSDictionary *builtIn = ReadQuotas(helper, arguments);
            if (builtIn) @synchronized (quotas) { [quotas addEntriesFromDictionary:builtIn]; }
        });
    }
    for (NSDictionary *provider in custom) {
        dispatch_group_async(group, queue, ^{
            NSURL *executable = [NSURL fileURLWithPath:provider[@"path"]];
            NSDictionary *result = ReadQuotas(executable, @[]);
            if (result) @synchronized (quotas) { quotas[provider[@"id"]] = result; }
        });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ [self show:quotas]; });
}

- (void)show:(NSDictionary *)quotas {
    NSDate *now = NSDate.date;
    id claude = quotas[@"claude"];
    if ([claude isKindOfClass:NSDictionary.class]) {
        NSNumber *retryAfter = QuotaNumber(claude[@"retryAfter"], DBL_MAX);
        if (retryAfter) {
            self.claudeRateLimitCount = MIN(self.claudeRateLimitCount, 3) + 1;
            double fallback = MIN(1800, 300 * (1 << (self.claudeRateLimitCount - 1)));
            self.claudeRetryAt = [now dateByAddingTimeInterval:retryAfter.doubleValue > 0
                ? MAX(60, retryAfter.doubleValue) : fallback];
            [NSUserDefaults.standardUserDefaults setObject:self.claudeRetryAt forKey:@"ClaudeQuotaRetryAt"];
            [NSUserDefaults.standardUserDefaults setInteger:self.claudeRateLimitCount forKey:@"ClaudeQuotaRateLimitCount"];
        } else if (QuotaNumber(claude[@"fiveHour"], 100) || QuotaNumber(claude[@"weekly"], 100)) {
            self.claudeRetryAt = nil;
            self.claudeRateLimitCount = 0;
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"ClaudeQuotaRetryAt"];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"ClaudeQuotaRateLimitCount"];
        }
    }
    [self.labels enumerateKeysAndObjectsUsingBlock:^(NSString *provider, NSArray<QuotaLabel *> *labels, BOOL *stop) {
        id payload = quotas[provider];
        NSDictionary *quota = [payload isKindOfClass:NSDictionary.class] ? payload : nil;
        NSArray *keys = [self quotaKeysForProvider:provider];
        NSMutableDictionary *snapshot = self.snapshots[provider] ?: [NSMutableDictionary dictionary];
        BOOL fetched = NO;
        for (NSString *key in keys) {
            NSNumber *value = QuotaNumber(quota[key], 100);
            if (!value) {
                snapshot[key][@"stale"] = @YES;
                continue;
            }
            fetched = YES;
            NSNumber *reset = QuotaNumber(quota[[key stringByAppendingString:@"Reset"]], 32503680000000.0);
            NSMutableDictionary *record = [@{@"used": @(round(100.0 - value.doubleValue)), @"updated": now} mutableCopy];
            if (reset.doubleValue > 0) {
                record[@"reset"] = [NSDate dateWithTimeIntervalSince1970:reset.doubleValue / 1000.0];
            }
            snapshot[key] = record;
        }
        snapshot[@"stale"] = @(!fetched);
        snapshot[@"error"] = [quota[@"error"] isKindOfClass:NSString.class] ? quota[@"error"] : nil;
        self.snapshots[provider] = snapshot;
    }];
    self.refreshing = NO;
    SetRefreshSpinning(self.detailsRefreshButton, NO);
    [self renderQuotas];
    if (self.refreshQueued) {
        self.refreshQueued = NO;
        [self refresh:nil];
    }
}

- (void)renderQuotas {
    [self.labels enumerateKeysAndObjectsUsingBlock:^(NSString *provider, NSArray<QuotaLabel *> *labels, BOOL *stop) {
        NSDictionary *snapshot = self.snapshots[provider];
        for (QuotaLabel *label in labels) {
            NSDictionary *record = snapshot[label.quotaKey];
            NSNumber *used = record[@"used"];
            BOOL stale = [record[@"stale"] boolValue] || [snapshot[@"stale"] boolValue];
            label.resetDate = record[@"reset"];
            label.usageText = used ? [NSString stringWithFormat:@"%@%%", used] : @"—";
            NSMutableArray *info = [NSMutableArray arrayWithObject:label.usageTitle];
            if (label.resetDate) [info addObject:[@"Resets " stringByAppendingString:[self formatDate:label.resetDate]]];
            if (stale && used) {
                [info addObject:[@"Last updated " stringByAppendingString:[self formatDate:record[@"updated"]]]];
            } else if (stale) {
                [info addObject:snapshot[@"error"] ?: @"Refresh failed"];
            }
            if ([provider isEqualToString:@"claude"] && self.claudeRetryAt.timeIntervalSinceNow > 0) {
                [info addObject:[@"Rate limited. Retry " stringByAppendingString:[self formatDate:self.claudeRetryAt]]];
            }
            label.toolTip = [[info componentsJoinedByString:@" · "]
                stringByAppendingString:@"\nRight-click for Settings"];
            label.alphaValue = stale && used ? 0.60 : 1;
            label.textColor = used.intValue >= 90 ? NSColor.systemRedColor
                : used.intValue >= 80 ? NSColor.systemYellowColor : NSColor.whiteColor;
            [label updateDisplay];
        }
    }];
    if (self.details.shown) [self updateDetails];
}

- (NSString *)formatDate:(NSDate *)date {
    return [NSDateFormatter localizedStringFromDate:date
        dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
}

- (void)showDetails:(NSButton *)sender {
    if (self.details.shown && [self.detailsProvider isEqualToString:sender.identifier]) {
        [self.details close];
        return;
    }
    [self.notchMenu orderOut:nil];
    [self.details close];
    self.detailsProvider = sender.identifier;
    self.detailsName = sender.toolTip;
    self.detailsLogo = ProviderLogo(sender.identifier) ?: sender.image;
    self.details = [NSPopover new];
    self.details.behavior = NSPopoverBehaviorTransient;
    self.details.contentViewController = [NSViewController new];
    [self updateDetails];
    [self.details showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMinY];
}

- (void)updateDetails {
    NSDictionary *snapshot = self.snapshots[self.detailsProvider];
    NSArray *keys = [self quotaKeysForProvider:self.detailsProvider];
    CGFloat width = 272;
    CGFloat height = 56;
    for (NSString *key in keys) height += [snapshot[key][@"stale"] boolValue] ? 90 : 72;
    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    NSImageView *logo = [[NSImageView alloc] initWithFrame:NSMakeRect(16, height - 37, 22, 22)];
    logo.image = self.detailsLogo;
    logo.contentTintColor = NSColor.labelColor;
    [content addSubview:logo];
    [content addSubview:DetailLabel(self.detailsName, 14, NSFontWeightSemibold,
        ProviderTitleColor(self.detailsProvider), NSMakeRect(46, height - 36, 162, 20))];
    NSImage *refreshImage = [NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:@"Refresh limits"];
    refreshImage = [refreshImage imageWithSymbolConfiguration:
        [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightBold]];
    RefreshButton *refresh = [RefreshButton new];
    refresh.image = refreshImage;
    refresh.imagePosition = NSImageOnly;
    refresh.target = self;
    refresh.action = @selector(refresh:);
    refresh.frame = NSMakeRect(width - 44, height - 41, 28, 28);
    refresh.bordered = NO;
    refresh.contentTintColor = ProviderTitleColor(self.detailsProvider);
    refresh.toolTip = @"Refresh limits";
    refresh.accessibilityLabel = @"Refresh limits";
    [content addSubview:refresh];
    self.detailsRefreshButton = refresh;
    SetRefreshSpinning(refresh, self.refreshing);

    NSDateFormatter *dates = [NSDateFormatter new];
    dates.dateStyle = NSDateFormatterMediumStyle;
    dates.timeStyle = NSDateFormatterShortStyle;
    dates.doesRelativeDateFormatting = YES;
    NSColor *supportingText = [NSColor.labelColor colorWithAlphaComponent:0.72];
    BOOL backingOff = [self.detailsProvider isEqualToString:@"claude"] && self.claudeRetryAt.timeIntervalSinceNow > 0;
    CGFloat top = height - 49;
    for (NSString *key in keys) {
        NSDictionary *record = snapshot[key];
        NSNumber *used = record[@"used"];
        BOOL stale = [record[@"stale"] boolValue];
        CGFloat cardHeight = stale ? 82 : 64;
        CGFloat cardWidth = width - 28;
        NSView *card = [[NSView alloc] initWithFrame:NSMakeRect(14, top - cardHeight, cardWidth, cardHeight)];
        StyleSurface(card, NSColor.blackColor, 8);
        NSString *period = [QuotaPeriod(key) stringByAppendingString:@" limit"];
        [card addSubview:DetailLabel(period, 12, NSFontWeightMedium, NSColor.labelColor,
            NSMakeRect(10, cardHeight - 24, 128, 16))];
        NSColor *emphasis = used.intValue >= 90 ? NSColor.systemRedColor
            : used.intValue >= 80 ? NSColor.systemYellowColor : NSColor.controlAccentColor;
        NSTextField *amount = DetailLabel(used ? [NSString stringWithFormat:@"%@%% used", used] : @"Unavailable",
            12, NSFontWeightSemibold, !used || stale ? NSColor.secondaryLabelColor : NSColor.labelColor,
            NSMakeRect(cardWidth - 104, cardHeight - 24, 94, 16));
        amount.alignment = NSTextAlignmentRight;
        [card addSubview:amount];

        NSView *track = [[NSView alloc] initWithFrame:NSMakeRect(10, cardHeight - 34, cardWidth - 20, 3)];
        StyleSurface(track, [NSColor.labelColor colorWithAlphaComponent:0.13], 1.5);
        if (used.doubleValue > 0) {
            NSView *fill = [[NSView alloc] initWithFrame:NSMakeRect(0, 0,
                NSWidth(track.bounds) * used.doubleValue / 100, 3)];
            StyleSurface(fill, stale ? [emphasis colorWithAlphaComponent:0.55] : emphasis, 1.5);
            [track addSubview:fill];
        }
        [card addSubview:track];

        NSDate *reset = record[@"reset"];
        NSString *status = backingOff && !used ? [@"Rate limited · Retry " stringByAppendingString:[dates stringFromDate:self.claudeRetryAt]]
            : reset ? [@"Resets " stringByAppendingString:[dates stringFromDate:reset]]
            : used ? @"Reset time unavailable" : [snapshot[@"stale"] boolValue] ? @"Couldn’t refresh" : @"Waiting for quota data";
        NSTextField *statusLabel = DetailLabel(status, 11, NSFontWeightRegular, supportingText,
            NSMakeRect(10, cardHeight - 54, cardWidth - 20, 15));
        statusLabel.toolTip = snapshot[@"error"] ?: status;
        [card addSubview:statusLabel];
        if (stale) {
            NSString *updated = [@"Last updated " stringByAppendingString:[dates stringFromDate:record[@"updated"]]];
            [card addSubview:DetailLabel(updated, 11, NSFontWeightRegular, supportingText,
                NSMakeRect(10, 9, cardWidth - 20, 15))];
        }
        [content addSubview:card];
        top -= cardHeight + 8;
    }
    self.details.contentViewController.view = content;
    self.details.contentSize = content.frame.size;
}

- (void)watchNotchPointer {
    __weak NotchLimits *app = self;
    self.globalMouseMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskMouseMoved
        handler:^(NSEvent *event) { [app pointerMoved:NSEvent.mouseLocation]; }];
    self.localMouseMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved
        handler:^NSEvent *(NSEvent *event) {
            [app pointerMoved:NSEvent.mouseLocation];
            return event;
        }];
}

- (BOOL)isInNotchMenuRegion:(NSPoint)point {
    return NSPointInRect(point, self.notchHoverZone) ||
        (self.notchMenu.visible && NSPointInRect(point, NSInsetRect(self.notchMenu.frame, -4, -4)));
}

- (void)pointerMoved:(NSPoint)point {
    self.lastPointer = point;
    if ([self isInNotchMenuRegion:point] && !self.settingsPanel.visible && !self.details.shown && !self.draggingProvider) {
        [self.leaveTimer invalidate];
        self.leaveTimer = nil;
        if (!self.notchMenu.visible && !self.hoverTimer) {
            self.hoverTimer = [NSTimer scheduledTimerWithTimeInterval:0.38 target:self
                selector:@selector(openNotchMenu:) userInfo:nil repeats:NO];
        }
    } else {
        [self.hoverTimer invalidate];
        self.hoverTimer = nil;
        if (self.notchMenu.visible && !self.leaveTimer) {
            self.leaveTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self
                selector:@selector(closeNotchMenu:) userInfo:nil repeats:NO];
        }
    }
}

- (void)positionNotchMenu {
    if (NSIsEmptyRect(self.notchHoverZone)) {
        [self.notchMenu orderOut:nil];
        return;
    }
    CGFloat height = NSHeight(self.notchMenu.frame);
    [self.notchMenu setFrame:NSMakeRect(NSMinX(self.notchHoverZone),
        NSMinY(self.notchHoverZone) + 11 - height, NSWidth(self.notchHoverZone), height) display:YES];
}

- (void)openNotchMenu:(NSTimer *)timer {
    self.hoverTimer = nil;
    if ((timer && !NSPointInRect(self.lastPointer, self.notchHoverZone)) ||
        self.settingsPanel.visible || self.details.shown || self.draggingProvider) return;
    if (!self.notchMenu) {
        ProviderButton *settings = [ProviderButton new];
        settings.title = @"Settings…";
        settings.toolTip = @"Hover below the notch to find Settings again.";
        settings.target = self;
        settings.action = @selector(showSettings:);
        settings.font = [NSFont boldSystemFontOfSize:12];
        settings.bordered = NO;
        settings.contentTintColor = NSColor.whiteColor;
        settings.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        NSStackView *row = [NSStackView stackViewWithViews:@[settings]];
        row.alignment = NSLayoutAttributeCenterY;
        self.notchMenu = [self panelWithGroups:@[row]];
        self.notchMenu.contentView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    }
    [self positionNotchMenu];
    [self.notchMenu orderFrontRegardless];
}

- (void)closeNotchMenu:(NSTimer *)timer {
    self.leaveTimer = nil;
    if (![self isInNotchMenuRegion:self.lastPointer]) [self.notchMenu orderOut:nil];
}

- (CGFloat)settingsWidth {
    return NSIsEmptyRect(self.notchHoverZone) ? 185 : NSWidth(self.notchHoverZone);
}

- (NSRect)settingsFrameWithHeight:(CGFloat)height {
    CGFloat width = [self settingsWidth];
    return NSMakeRect(self.settingsAttachment.x - width / 2, self.settingsAttachment.y - height, width, height);
}

- (void)positionSettingsPanel {
    [self.settingsPanel setFrame:[self settingsFrameWithHeight:NSHeight(self.settingsContent.frame)] display:YES];
    [self.settingsContent setFrameOrigin:NSZeroPoint];
}

- (void)dismissSettings:(id)sender {
    if (!self.settingsPanel.visible) return;
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self.settingsPanel setFrame:[self settingsFrameWithHeight:1] display:YES animate:YES];
    }
    [self.settingsPanel orderOut:nil];
    [self positionSettingsPanel];
}

- (NSButton *)settingsButton:(NSString *)symbol title:(NSString *)title action:(SEL)action frame:(NSRect)frame {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];
    image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightBold]];
    NSButton *button = [symbol isEqualToString:@"arrow.clockwise"] ? [RefreshButton new] : [NSButton new];
    button.image = image;
    button.imagePosition = NSImageOnly;
    button.target = self;
    button.action = action;
    button.frame = frame;
    button.bordered = NO;
    button.contentTintColor = NSColor.whiteColor;
    button.toolTip = title;
    button.accessibilityLabel = title;
    button.autoresizingMask = NSViewMinYMargin | NSViewMinXMargin;
    return button;
}

- (void)showSettings:(id)sender {
    [self.notchMenu orderOut:nil];
    [self.details close];
    if (!self.settingsPanel) {
        CGFloat width = [self settingsWidth];
        NSRect bounds = NSMakeRect(0, 0, width, 360);
        self.settingsPanel = [[NotchSettingsPanel alloc] initWithContentRect:bounds
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        self.settingsPanel.title = @"Notch Limits Settings";
        self.settingsPanel.releasedWhenClosed = NO;
        self.settingsPanel.hidesOnDeactivate = NO;
        self.settingsPanel.opaque = NO;
        self.settingsPanel.hasShadow = NO;
        self.settingsPanel.backgroundColor = NSColor.clearColor;
        self.settingsPanel.level = NSStatusWindowLevel;
        self.settingsPanel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        self.settingsPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
            NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
        __weak NotchLimits *app = self;
        self.settingsPanel.dismissAction = ^{ [app dismissSettings:nil]; };

        NSView *host = self.settingsPanel.contentView;
        StyleSurface(host, NSColor.blackColor, 13);
        host.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        host.layer.masksToBounds = YES;
        self.settingsContent = [[NSView alloc] initWithFrame:bounds];
        self.settingsContent.autoresizingMask = NSViewMinYMargin;
        [host addSubview:self.settingsContent];

        NSTextField *title = DetailLabel(@"Settings", 15, NSFontWeightBold, NSColor.whiteColor,
            NSMakeRect(10, 328, width - 70, 21));
        title.autoresizingMask = NSViewMinYMargin | NSViewWidthSizable;
        [self.settingsContent addSubview:title];
        self.scanStatus = DetailLabel(@"Providers", 10, NSFontWeightBold,
            NSColor.secondaryLabelColor, NSMakeRect(10, 309, width - 20, 17));
        self.scanStatus.autoresizingMask = NSViewMinYMargin | NSViewWidthSizable;
        [self.settingsContent addSubview:self.scanStatus];
        self.scanButton = (RefreshButton *)[self settingsButton:@"arrow.clockwise" title:@"Scan for CLIs"
            action:@selector(scanHarnesses:) frame:NSMakeRect(width - 62, 323, 27, 28)];
        [self.settingsContent addSubview:self.scanButton];
        [self.settingsContent addSubview:[self settingsButton:@"xmark" title:@"Close Settings"
            action:@selector(dismissSettings:) frame:NSMakeRect(width - 35, 323, 27, 28)]];

        self.providerScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(6, 42, width - 12, 261)];
        self.providerScroll.hasVerticalScroller = YES;
        self.providerScroll.autohidesScrollers = YES;
        self.providerScroll.drawsBackground = NO;
        self.providerScroll.autoresizingMask = NSViewHeightSizable | NSViewWidthSizable;
        [self.settingsContent addSubview:self.providerScroll];

        NSButton *add = [NSButton buttonWithTitle:@"Add Provider…" target:self action:@selector(addProvider:)];
        add.image = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:nil];
        add.imagePosition = NSImageLeading;
        add.alignment = NSTextAlignmentLeft;
        add.bordered = NO;
        add.contentTintColor = NSColor.whiteColor;
        add.font = [NSFont boldSystemFontOfSize:11];
        add.frame = NSMakeRect(9, 10, 131, 25);
        [self.settingsContent addSubview:add];
    }
    [self updateProviderList];
    if (!self.settingsPanel.visible && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self.settingsPanel setFrame:[self settingsFrameWithHeight:1] display:NO];
        [self.settingsPanel makeKeyAndOrderFront:nil];
        [self.settingsPanel setFrame:[self settingsFrameWithHeight:NSHeight(self.settingsContent.frame)]
            display:YES animate:YES];
    } else {
        [self positionSettingsPanel];
        [self.settingsPanel makeKeyAndOrderFront:nil];
    }
    [self scanHarnesses:nil];
}

- (void)scanHarnesses:(id)sender {
    if (!self.scanButton.enabled) return;
    NSURL *helper = [NSBundle.mainBundle URLForAuxiliaryExecutable:@"provider-limits"];
    if (!helper) {
        self.scanStatus.stringValue = @"CLI scanner unavailable.";
        return;
    }
    SetRefreshSpinning(self.scanButton, YES);
    self.scanStatus.stringValue = @"Scanning…";
    NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        id result = ReadJSON(helper, @[@"--catalog"]);
        NSTimeInterval remaining = MAX(0, 0.35 - (NSProcessInfo.processInfo.systemUptime - started));
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remaining * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SetRefreshSpinning(self.scanButton, NO);
            if (![result isKindOfClass:NSArray.class]) {
                self.scanStatus.stringValue = @"Scan failed. Try again.";
                return;
            }
            self.discovered = result;
            NSUInteger installed = 0;
            for (NSDictionary *entry in self.discovered) {
                if ([entry[@"path"] isKindOfClass:NSString.class]) installed++;
            }
            self.scanStatus.stringValue = [NSString stringWithFormat:@"%lu %@ found",
                installed, installed == 1 ? @"CLI" : @"CLIs"];
            [self updateProviderList];
        });
    });
}

- (void)updateProviderList {
    if (!self.providerScroll) return;
    NSArray *builtIns = BuiltInProviders();
    NSMutableDictionary *detected = [NSMutableDictionary dictionary];
    for (NSDictionary *harness in self.discovered) detected[harness[@"id"]] = harness;
    NSMutableArray *other = [NSMutableArray arrayWithArray:self.discovered ?: @[]];
    for (NSDictionary *builtIn in builtIns) {
        if (detected[builtIn[@"id"]]) [other removeObject:detected[builtIn[@"id"]]];
    }
    NSMutableArray *sections = [NSMutableArray arrayWithObject:@[@"Quota tracking", builtIns]];
    if (self.customProviders.count) [sections addObject:@[@"Custom providers", self.customProviders]];
    if (other.count || self.discovered) [sections addObject:@[@"Provider adapters", other]];
    CGFloat height = 4;
    for (NSArray *section in sections) height += 26 + MAX(1, [section[1] count]) * 43;
    CGFloat settingsHeight = 99 + MIN(height, 290);
    [self.settingsContent setFrameSize:NSMakeSize([self settingsWidth], settingsHeight)];
    [self positionSettingsPanel];
    CGFloat width = NSWidth(self.providerScroll.contentView.bounds);
    height = MAX(height, NSHeight(self.providerScroll.contentView.bounds));
    NSView *document = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    CGFloat top = height - 4;
    for (NSArray *section in sections) {
        NSArray *providers = section[1];
        [document addSubview:DetailLabel(section[0], 11, NSFontWeightBold, NSColor.secondaryLabelColor,
            NSMakeRect(5, top - 18, width - 10, 16))];
        top -= 21;
        if (!providers.count) {
            [document addSubview:DetailLabel(@"No other CLIs found.", 10,
                NSFontWeightBold, NSColor.secondaryLabelColor, NSMakeRect(10, top - 30, width - 20, 18))];
            top -= 43;
        }
        for (NSDictionary *provider in providers) {
            NSString *identifier = provider[@"id"];
            BOOL builtIn = [builtIns containsObject:provider];
            BOOL custom = [self.customProviders containsObject:provider];
            NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(4, top - 40, width - 8, 40)];
            StyleSurface(row, NSColor.blackColor, 7);
            [document addSubview:row];
            NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(5, 12, 16, 16)];
            icon.image = ProviderLogo(identifier)
                ?: [NSImage imageWithSystemSymbolName:custom ? @"gauge" : @"terminal" accessibilityDescription:nil];
            icon.contentTintColor = NSColor.secondaryLabelColor;
            [row addSubview:icon];
            NSDictionary *found = detected[identifier];
            NSTextField *name = DetailLabel(provider[@"name"], 11, NSFontWeightBold, NSColor.labelColor,
                NSMakeRect(25, 20, width - 75, 16));
            id path = found[@"path"] ?: provider[@"path"];
            name.toolTip = [path isKindOfClass:NSString.class] ? path : nil;
            [row addSubview:name];
            NSString *subtitle = @"Adapter needed";
            if (builtIn) {
                NSArray *periods = ProviderPeriods(provider);
                NSString *windows = periods.count == 1 ? QuotaPeriod(periods.firstObject)
                    : [periods.firstObject isEqualToString:@"daily"] ? @"Daily + weekly"
                    : [periods.firstObject isEqualToString:@"weekly"] ? @"Weekly + monthly" : @"5h + weekly";
                BOOL cliFound = [found[@"path"] isKindOfClass:NSString.class];
                subtitle = [provider[@"viaOMP"] boolValue] ? @"Via Oh My Pi"
                    : [identifier isEqualToString:@"glm"] ? @"Coding Plan"
                    : self.discovered && !cliFound ? @"CLI missing" : windows;
            } else if (custom) subtitle = @"Custom adapter";
            NSTextField *description = DetailLabel(subtitle, 10, NSFontWeightBold,
                NSColor.secondaryLabelColor, NSMakeRect(25, 5, width - 75, 15));
            description.toolTip = name.toolTip;
            [row addSubview:description];

            if (builtIn) {
                NSSwitch *toggle = [NSSwitch new];
                toggle.target = self;
                toggle.action = @selector(toggleProvider:);
                toggle.identifier = identifier;
                toggle.state = [self isProviderShown:provider] ? NSControlStateValueOn : NSControlStateValueOff;
                toggle.accessibilityLabel = [@"Show " stringByAppendingString:provider[@"name"]];
                toggle.controlSize = NSControlSizeSmall;
                toggle.frame = NSMakeRect(width - 51, 8, 38, 24);
                [row addSubview:toggle];
            } else {
                NSString *label = [NSString stringWithFormat:@"%@ %@", custom ? @"Remove" : @"Add adapter for", provider[@"name"]];
                NSButton *action = [self settingsButton:custom ? @"trash" : @"plus" title:label
                    action:custom ? @selector(removeProvider:) : @selector(addProvider:)
                    frame:NSMakeRect(width - 42, 6, 28, 28)];
                action.identifier = custom ? identifier : provider[@"name"];
                [row addSubview:action];
            }
            top -= 43;
        }
        top -= 5;
    }
    [self.providerScroll setDocumentView:document];
    NSClipView *clip = self.providerScroll.contentView;
    [clip scrollToPoint:NSMakePoint(0, MAX(0, height - NSHeight(clip.bounds)))];
    [self.providerScroll reflectScrolledClipView:clip];
}

- (void)toggleProvider:(NSSwitch *)sender {
    BOOL enabled = sender.state == NSControlStateValueOn;
    for (NSDictionary *provider in BuiltInProviders()) {
        if (![provider[@"id"] isEqualToString:sender.identifier]) continue;
        if ([provider[@"optional"] boolValue]) {
            if (enabled) [self.enabledOptionalProviders addObject:sender.identifier];
            else [self.enabledOptionalProviders removeObject:sender.identifier];
            [NSUserDefaults.standardUserDefaults setObject:self.enabledOptionalProviders.allObjects forKey:@"EnabledOptionalProviders"];
        } else {
            if (enabled) [self.hiddenProviders removeObject:sender.identifier];
            else [self.hiddenProviders addObject:sender.identifier];
            [NSUserDefaults.standardUserDefaults setObject:self.hiddenProviders.allObjects forKey:@"HiddenProviders"];
        }
        break;
    }
    [self rebuildStrip];
    if (enabled) [self refresh:nil];
}

- (void)addProvider:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    NSOpenPanel *picker = [NSOpenPanel openPanel];
    picker.title = @"Choose a Quota Executable";
    picker.canChooseDirectories = NO;
    if ([picker runModal] != NSModalResponseOK) return;

    NSString *path = picker.URL.path;
    if (![NSFileManager.defaultManager isExecutableFileAtPath:path]) {
        NSAlert *error = [NSAlert new];
        error.messageText = @"This file isn’t executable";
        error.informativeText = @"Choose an executable or a script with execute permission and a shebang.";
        [error runModal];
        return;
    }

    NSString *suggestedName = [sender isKindOfClass:NSButton.class] ? [sender identifier] : nil;
    NSTextField *name = [NSTextField textFieldWithString:suggestedName ?: path.lastPathComponent.stringByDeletingPathExtension];
    name.placeholderString = @"Provider name";
    name.accessibilityLabel = @"Provider name";
    [name.widthAnchor constraintEqualToConstant:310].active = YES;
    NSArray *periodOptions = @[@[@"fiveHour", @"weekly"], @[@"daily", @"weekly"],
        @[@"fiveHour", @"weekly", @"monthly"], @[@"weekly"], @[@"daily"], @[@"monthly"]];
    NSPopUpButton *periods = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [periods addItemsWithTitles:@[@"5-hour and weekly", @"Daily and weekly", @"5-hour, weekly, and monthly",
        @"Weekly only", @"Daily only", @"Monthly only"]];
    periods.accessibilityLabel = @"Quota periods";
    [periods.widthAnchor constraintEqualToConstant:310].active = YES;
    NSTextField *schema = [NSTextField wrappingLabelWithString:
        @"Print remaining percentages as JSON. Use fiveHour, daily, weekly, or monthly. Add Reset to any key for an optional Unix timestamp in milliseconds."];
    [schema.widthAnchor constraintEqualToConstant:310].active = YES;
    NSStackView *form = [NSStackView stackViewWithViews:@[name, periods, schema]];
    form.orientation = NSUserInterfaceLayoutOrientationVertical;
    form.alignment = NSLayoutAttributeLeading;
    form.spacing = 8;
    form.frame = NSMakeRect(0, 0, 310, 112);

    NSAlert *confirm = [NSAlert new];
    confirm.messageText = @"Add custom provider?";
    confirm.informativeText = [@"Only add an executable you trust. Notch Limits will run:\n" stringByAppendingString:path];
    confirm.accessoryView = form;
    [confirm addButtonWithTitle:@"Add Provider"];
    [confirm addButtonWithTitle:@"Cancel"];
    confirm.window.initialFirstResponder = name;
    if ([confirm runModal] != NSAlertFirstButtonReturn) return;

    NSString *title = [name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    [self.customProviders addObject:@{
        @"id": NSUUID.UUID.UUIDString,
        @"name": title.length ? title : path.lastPathComponent,
        @"path": path,
        @"periods": periodOptions[MAX(0, periods.indexOfSelectedItem)]
    }];
    [self saveCustomProviders];
    [self refresh:nil];
}

- (void)removeProvider:(NSButton *)sender {
    NSUInteger index = [self.customProviders indexOfObjectPassingTest:^BOOL(NSDictionary *provider, NSUInteger i, BOOL *stop) {
        return [provider[@"id"] isEqualToString:sender.identifier];
    }];
    if (index == NSNotFound) return;
    [self.snapshots removeObjectForKey:self.customProviders[index][@"id"]];
    [self.customProviders removeObjectAtIndex:index];
    [self saveCustomProviders];
}

- (void)saveCustomProviders {
    [NSUserDefaults.standardUserDefaults setObject:self.customProviders forKey:@"CustomProviders"];
    [self updateProviderList];
    [self rebuildStrip];
}

- (void)quit:(id)sender {
    [NSApp terminate:nil];
}

@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        NotchLimits *delegate = [NotchLimits new];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        app.delegate = delegate;
        [app run];
    }
}
