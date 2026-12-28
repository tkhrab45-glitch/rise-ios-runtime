// The settings pages alone, for pictures of them in the simulator.
#import "../launcher.h"
#import "../settings_panel.h"

@interface LauncherController : UIViewController
- (void)scrollTo:(CGFloat)part;
- (void)showPage:(NSInteger)page;
- (void)play;
@end

@interface PreviewDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic) UIWindow* window;
@end
@implementation PreviewDelegate
- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)options {
  NSString* page = NSProcessInfo.processInfo.arguments.lastObject;
  NSString* documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0];
  NSString* game = [documents stringByAppendingPathComponent:@"rottr-game"];
  [NSFileManager.defaultManager createDirectoryAtPath:game withIntermediateDirectories:YES attributes:nil error:nil];
  [NSData.data writeToFile:[game stringByAppendingPathComponent:@"default.xex"] atomically:YES];
  if ([page isEqualToString:@"sharp"]) {
    ApplyPreset(2);
  }
  // The simulator turns its screen off otherwise.
  application.idleTimerDisabled = YES;
  dispatch_async(dispatch_get_main_queue(), ^{
    // Blocks as in the app.
    if ([page isEqualToString:@"run"] || [page isEqualToString:@"play"]) {
      if ([page isEqualToString:@"play"]) {
        [NSTimer scheduledTimerWithTimeInterval:1
                                        repeats:NO
                                          block:^(NSTimer*) {
                                            for (UIWindow* window in application.windows) {
                                              if ([window.rootViewController respondsToSelector:@selector(play)]) {
                                                [(LauncherController*)window.rootViewController play];
                                              }
                                            }
                                          }];
      }
      self.window = RunLauncher(YES, documents);
      NSLog(@"The game starts");
      return;
    }
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    LauncherController* launcher = (LauncherController*)MakeLauncher(YES, documents, nil);
    self.window.rootViewController = launcher;
    [self.window makeKeyAndVisible];
    // "3" is the fourth page, "3e" its end.
    if (isdigit([page characterAtIndex:0])) {
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [launcher showPage:page.integerValue];
        [launcher scrollTo:[page hasSuffix:@"e"] ? 1 : 0];
      });
    }
    if ([page isEqualToString:@"middle"] || [page isEqualToString:@"end"]) {
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [launcher scrollTo:[page isEqualToString:@"end"] ? 1 : 0.55];
      });
    }
    if ([page isEqualToString:@"game"]) {
      SettingsPanel* panel = [[SettingsPanel alloc] initWithFrame:self.window.bounds metal:YES];
      [self.window addSubview:panel];
      [panel showPage:2];
    }
  });
  return YES;
}
@end

int main(int argc, char** argv) {
  @autoreleasepool {
    return UIApplicationMain(argc, argv, nil, NSStringFromClass([PreviewDelegate class]));
  }
}
