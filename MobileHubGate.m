// MobileHubGate.m - full-screen verification gate (MOBILE HUB BY WWT 2026)
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

// ====== CONFIG ======
// Your verification API. Receives POST {"code":"...","device":"..."} and must answer {"valid":true|false}.
// Validate codes ON THE SERVER (single-use / expiring). Never ship valid codes inside the game.
static NSString *const kVerifyURL = @"https://example.com/api/verify"; // TODO: change
static NSString *const kVerifiedKey = @"MHGateVerified";
// =====================

// Rotates freely so the gate adapts to portrait or landscape
@interface MHGateVC : UIViewController
@property (nonatomic, weak) UIView *content;
@end
@implementation MHGateVC
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (BOOL)shouldAutorotate { return YES; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; self.content.frame = self.view.bounds; }
@end

@interface MHGate : NSObject <WKScriptMessageHandler, WKNavigationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) WKWebView *web;
+ (instancetype)shared;
- (void)show;
@end

@implementation MHGate
+ (instancetype)shared { static MHGate *g; static dispatch_once_t o; dispatch_once(&o, ^{ g = [MHGate new]; }); return g; }

- (UIWindowScene *)activeScene {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)s;
    return nil;
}

- (void)show {
    if (self.window || [NSUserDefaults.standardUserDefaults boolForKey:kVerifiedKey]) return;
    NSString *path = [NSBundle.mainBundle pathForResource:@"mobilehub" ofType:@"html"];
    if (!path) return; // html must be inside the .app folder
    UIWindowScene *scene = [self activeScene];
    UIWindow *w = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 1000;
    MHGateVC *vc = [MHGateVC new];
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    [cfg.userContentController addScriptMessageHandler:self name:@"verify"];
    self.web = [[WKWebView alloc] initWithFrame:vc.view.bounds configuration:cfg];
    self.web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.web.navigationDelegate = self;
    self.web.scrollView.bounces = NO;
    [vc.view addSubview:self.web];
    vc.content = self.web;
    w.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
    w.rootViewController = vc;
    [w makeKeyAndVisible];
    self.window = w;
    NSURL *u = [NSURL fileURLWithPath:path];
    [self.web loadFileURL:u allowingReadAccessToURL:u.URLByDeletingLastPathComponent];
}

- (void)webView:(WKWebView *)wv decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))h {
    if (a.navigationType == WKNavigationTypeLinkActivated && a.request.URL) { // Discord / generator open in browser
        [UIApplication.sharedApplication openURL:a.request.URL options:@{} completionHandler:nil];
        h(WKNavigationActionPolicyCancel); return;
    }
    h(WKNavigationActionPolicyAllow);
}

- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m {
    NSString *code = [m.body isKindOfClass:NSString.class] ? m.body : @"";
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kVerifyURL]];
    r.HTTPMethod = @"POST"; r.timeoutInterval = 15;
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSString *dev = UIDevice.currentDevice.identifierForVendor.UUIDString ?: @"";
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"code": code, @"device": dev} options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        BOOL ok = NO;
        if (d && !e) { id j = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
            ok = [j isKindOfClass:NSDictionary.class] && [j[@"valid"] boolValue]; }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) { [NSUserDefaults.standardUserDefaults setBool:YES forKey:kVerifiedKey]; [self dismiss]; }
            else [self.web evaluateJavaScript:@"onVerifyResult(false)" completionHandler:nil];
        });
    }] resume];
}

- (void)dismiss {
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"verify"];
    self.window.hidden = YES; self.window = nil; self.web = nil;
}
@end

__attribute__((constructor)) static void MHGateInit(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [[MHGate shared] show]; }];
}
