// MobileHubGate.m - MOBILE HUB BY WWT 2026
// Gate + code generation/verification bridge. All validation happens on YOUR server.
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

static NSString *const kAPI = @"https://www.mobilehubwwt.qd.je/gate"; // your site + /gate (no trailing slash)
static NSString *const kCodeKey = @"MHGateCode";
static NSString *const kExpKey  = @"MHGateExp";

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
@property (nonatomic, copy) NSString *notice;
+ (instancetype)shared;
- (void)launchCheck;
@end

@implementation MHGate
+ (instancetype)shared { static MHGate *g; static dispatch_once_t o; dispatch_once(&o, ^{ g = [MHGate new]; }); return g; }
- (NSUserDefaults *)ud { return NSUserDefaults.standardUserDefaults; }
- (void)clear { [self.ud removeObjectForKey:kCodeKey]; [self.ud removeObjectForKey:kExpKey]; }

// Runs every time the app becomes active
- (void)launchCheck {
    if (self.window) return;
    NSString *code = [self.ud stringForKey:kCodeKey];
    double exp = [self.ud doubleForKey:kExpKey];
    if (!code) { [self showWithNotice:nil]; return; }
    if (exp <= NSDate.date.timeIntervalSince1970) { [self clear]; [self showWithNotice:@"CODE EXPIRED, GENERATE A NEW ONE"]; return; }
    [self showWithNotice:@"CHECKING ACCESS..."];
    [self post:@"/verify" body:@{@"code": code} done:^(NSDictionary *j, NSError *e) {
        if (e) { [self dismiss]; return; } // no internet: local 2h window still valid, let them play
        if ([j[@"valid"] boolValue]) { [self dismiss]; }
        else { [self clear]; [self notify:@"CODE EXPIRED OR REVOKED, GENERATE A NEW ONE"]; }
    }];
}

- (UIWindowScene *)activeScene {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)s;
    return nil;
}

- (void)showWithNotice:(NSString *)n {
    NSString *path = [NSBundle.mainBundle pathForResource:@"mobilehub" ofType:@"html"];
    if (!path) return;
    self.notice = n;
    UIWindowScene *scene = [self activeScene];
    UIWindow *w = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 1000;
    MHGateVC *vc = [MHGateVC new];
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    [cfg.userContentController addScriptMessageHandler:self name:@"bridge"];
    self.web = [[WKWebView alloc] initWithFrame:vc.view.bounds configuration:cfg];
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

- (void)notify:(NSString *)t {
    self.notice = t;
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"setNotice('%@')", t] completionHandler:nil];
}
- (void)webView:(WKWebView *)wv didFinishNavigation:(WKNavigation *)nav { if (self.notice) [self notify:self.notice]; }

- (void)webView:(WKWebView *)wv decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))h {
    if (a.navigationType == WKNavigationTypeLinkActivated && a.request.URL) {
        [UIApplication.sharedApplication openURL:a.request.URL options:@{} completionHandler:nil];
        h(WKNavigationActionPolicyCancel); return;
    }
    h(WKNavigationActionPolicyAllow);
}

- (void)post:(NSString *)path body:(NSDictionary *)b done:(void (^)(NSDictionary *, NSError *))cb {
    NSMutableDictionary *m = [b mutableCopy];
    m[@"device"] = UIDevice.currentDevice.identifierForVendor.UUIDString ?: @"";
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kAPI stringByAppendingString:path]]];
    r.HTTPMethod = @"POST"; r.timeoutInterval = 15;
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:m options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        NSDictionary *dict = [j isKindOfClass:NSDictionary.class] ? j : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ cb(dict, e); });
    }] resume];
}

- (void)js:(NSString *)action result:(NSDictionary *)r {
    NSData *d = [NSJSONSerialization dataWithJSONObject:r options:0 error:nil];
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"onResult('%@',%@)", action, s] completionHandler:nil];
}

- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m {
    NSDictionary *b = [m.body isKindOfClass:NSDictionary.class] ? m.body : @{};
    NSString *a = b[@"action"];
    if ([a isEqualToString:@"close"]) { [self dismiss]; return; }
    if ([a isEqualToString:@"generate"]) {
        [self post:@"/generate" body:@{@"email": b[@"email"] ?: @"", @"password": b[@"password"] ?: @""} done:^(NSDictionary *j, NSError *e) {
            [self js:@"generate" result:j ?: @{@"ok": @NO, @"reason": @"network"}];
        }];
    } else if ([a isEqualToString:@"verify"]) {
        NSString *code = b[@"code"] ?: @"";
        [self post:@"/verify" body:@{@"code": code} done:^(NSDictionary *j, NSError *e) {
            BOOL ok = [j[@"valid"] boolValue];
            if (ok) { [self.ud setObject:code forKey:kCodeKey]; [self.ud setDouble:[j[@"expires"] doubleValue] forKey:kExpKey]; }
            [self js:@"verify" result:@{@"ok": @(ok)}];
        }];
    }
}

- (void)dismiss {
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"bridge"];
    self.window.hidden = YES; self.window = nil; self.web = nil; self.notice = nil;
}
@end

__attribute__((constructor)) static void MHGateInit(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [[MHGate shared] launchCheck]; }];
}
