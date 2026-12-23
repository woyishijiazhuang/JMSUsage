#import <AppKit/AppKit.h>

/// 运行时调用 macOS 26+ 的 NSGlassEffectView（Liquid Glass）。
/// style: 0 = regular, 1 = clear
NSView * _Nullable JMSMakeGlassView(NSRect frame, NSInteger style, CGFloat radius) {
    Class cls = NSClassFromString(@"NSGlassEffectView");
    if (!cls) return nil;
    NSView *v = [[cls alloc] initWithFrame:frame];
    @try {
        if ([v respondsToSelector:NSSelectorFromString(@"setStyle:")]) {
            [v setValue:@(style) forKey:@"style"];
        }
        if ([v respondsToSelector:NSSelectorFromString(@"setCornerRadius:")]) {
            [v setValue:@(radius) forKey:@"cornerRadius"];
        }
        if ([v respondsToSelector:NSSelectorFromString(@"setClipsToBounds:")]) {
            [v setValue:@YES forKey:@"clipsToBounds"];
        }
    } @catch (NSException *exception) {
        return nil;
    }
    return v;
}

/// 常驻“活跃/聚焦”外观的桌面窗口。
/// NSGlassEffectView 只在窗口 key 时显示高光描边和完整通透效果；App 失焦后普通窗口会变灰。
/// 这里覆盖几个私有查询，让玻璃视图始终认为窗口是 key / 有活跃外观，从而和原生桌面小组件一样常亮。
@interface JMSWidgetWindow : NSWindow
@end

@implementation JMSWidgetWindow

- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (BOOL)_isKeyWindow { return YES; }
- (BOOL)_isKeyWindowIgnoringFocus { return YES; }
- (BOOL)_hasActiveAppearance { return YES; }
- (BOOL)_hasActiveAppearanceIgnoringKeyFocus { return YES; }

@end

NSWindow *JMSMakeWidgetWindow(NSRect frame) {
    return [[JMSWidgetWindow alloc] initWithContentRect:frame
                                              styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
}
