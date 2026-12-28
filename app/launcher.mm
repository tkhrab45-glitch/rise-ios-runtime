#import "launcher.h"

#include "game_source.h"
#import "settings_panel.h"

#include <initializer_list>

namespace {

UIColor* Color(int rgb, CGFloat alpha) {
  return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                         green:((rgb >> 8) & 255) / 255.0
                          blue:(rgb & 255) / 255.0
                         alpha:alpha];
}

// A mountain under the northern lights.
UIImage* DrawIcon(CGFloat side) {
  UIGraphicsImageRenderer* renderer =
      [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext* context) {
    CGContextRef draw = context.CGContext;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray* sky = @[
      (id)Color(0x0B1A2E, 1).CGColor, (id)Color(0x1F5068, 1).CGColor, (id)Color(0xF2AE55, 1).CGColor
    ];
    const CGFloat places[] = {0, 0.55, 1};
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)sky, places);
    CGContextDrawLinearGradient(draw, gradient, CGPointZero, CGPointMake(0, side), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    const auto shape = [&](std::initializer_list<CGPoint> points, UIColor* color) {
      UIBezierPath* path = [UIBezierPath bezierPath];
      for (const CGPoint& point : points) {
        const CGPoint at = CGPointMake(point.x * side, point.y * side);
        path.empty ? [path moveToPoint:at] : [path addLineToPoint:at];
      }
      [path closePath];
      [color setFill];
      [path fill];
    };
    shape({{-0.1, 1}, {0.2, 0.52}, {0.42, 0.8}, {0.5, 1}}, Color(0x2A5870, 1));
    shape({{0.12, 1}, {0.56, 0.24}, {1.1, 1}}, Color(0x16324A, 1));
    shape({{0.56, 0.24}, {0.40, 0.515}, {0.48, 0.47}, {0.54, 0.56}, {0.62, 0.46}, {0.72, 0.54}},
          Color(0xE8F3F8, 1));
  }];
}

}  // namespace

@interface LauncherController : UIViewController
@property(nonatomic) BOOL metal;
@property(nonatomic, copy) NSString* documents;
@property(nonatomic, copy) void (^started)(void);
@end

@implementation LauncherController {
  CAGradientLayer* _sky;
  UIImageView* _icon;
  UIStackView* _titles;
  UILabel* _state;
  UIButton* _play;
  UIButton* _log;
  UIButton* _reset;
  NSMutableArray<UIButton*>* _presets;
  UIView* _box;
  UIScrollView* _scroll;
  SettingsList* _list;
  NSTimer* _timer;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
  return UIInterfaceOrientationMaskLandscape;
}
- (BOOL)prefersStatusBarHidden {
  return YES;
}
- (BOOL)prefersHomeIndicatorAutoHidden {
  return YES;
}

- (UIButton*)button:(NSString*)title size:(CGFloat)size action:(SEL)action {
  UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
  [button setTitle:title forState:UIControlStateNormal];
  [button setTitleColor:[UIColor colorWithWhite:1 alpha:0.4] forState:UIControlStateHighlighted];
  button.titleLabel.font = [UIFont boldSystemFontOfSize:size];
  button.titleLabel.adjustsFontSizeToFitWidth = YES;
  button.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
  button.layer.cornerRadius = 14;
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [self.view addSubview:button];
  return button;
}

- (UILabel*)label:(NSString*)text font:(UIFont*)font alpha:(CGFloat)alpha {
  UILabel* label = [UILabel new];
  label.text = text;
  label.font = font;
  label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
  label.numberOfLines = 2;
  label.adjustsFontSizeToFitWidth = YES;
  label.minimumScaleFactor = 0.7;
  return label;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  _sky = [CAGradientLayer layer];
  _sky.colors = @[
    (id)Color(0x07111E, 1).CGColor, (id)Color(0x12324A, 1).CGColor, (id)Color(0x2B2A3A, 1).CGColor
  ];
  _sky.startPoint = CGPointMake(0, 0);
  _sky.endPoint = CGPointMake(1, 1);
  [self.view.layer addSublayer:_sky];

  // A cover of the player's own, from the app's folder in the Files app.
  UIImage* cover = nil;
  for (NSString* name in @[ @"cover.png", @"cover.jpg", @"cover.jpeg" ]) {
    cover = cover ?: [UIImage imageWithContentsOfFile:[self.documents stringByAppendingPathComponent:name]];
  }
  _icon = [[UIImageView alloc] initWithImage:cover ?: DrawIcon(84)];
  _icon.contentMode = UIViewContentModeScaleAspectFill;
  _icon.clipsToBounds = YES;
  _icon.layer.cornerRadius = 18;
  [self.view addSubview:_icon];

  // A private copy of the app can name who made it.
  NSString* credit = [NSString
      stringWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"credit" ofType:@"txt"] ?: @""
                      encoding:NSUTF8StringEncoding
                         error:nil];
  credit = [credit stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  NSString* version = [@"เวอร์ชัน "
      stringByAppendingString:[NSBundle.mainBundle
                                  objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
                                  ?: @""];
  _titles = [[UIStackView alloc] initWithArrangedSubviews:@[
    [self label:@"Rise of the Tomb Raider" font:[UIFont boldSystemFontOfSize:23] alpha:1],
    [self label:credit.length ? [NSString stringWithFormat:@"%@ by %@", version, credit] : version
           font:[UIFont systemFontOfSize:13]
          alpha:0.65],
  ]];
  _titles.axis = UILayoutConstraintAxisVertical;
  _titles.spacing = 2;
  [self.view addSubview:_titles];

  _state = [self label:nil font:[UIFont systemFontOfSize:13 weight:UIFontWeightMedium] alpha:0.9];
  _state.numberOfLines = 3;
  [self.view addSubview:_state];

  _play = [self button:@"เล่น" size:20 action:@selector(play)];
  _play.backgroundColor = AccentColor();
  [_play setTitleColor:[UIColor colorWithWhite:0.06 alpha:1] forState:UIControlStateNormal];
  _log = [self button:@"ส่งไฟล์ log" size:14 action:@selector(share:)];
  _reset = [self button:@"คืนค่าเดิม" size:14 action:@selector(reset)];

  _presets = [NSMutableArray array];
  if (self.metal) {
    for (NSString* name in PresetNames()) {
      UIButton* button = [self button:name size:15 action:@selector(preset:)];
      button.tag = static_cast<NSInteger>(_presets.count);
      button.layer.borderWidth = 1.5;
      [_presets addObject:button];
    }
  }

  _box = [UIView new];
  _box.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
  _box.layer.cornerRadius = 18;
  _box.clipsToBounds = YES;
  [self.view addSubview:_box];
  _scroll = [UIScrollView new];
  _scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
  [_box addSubview:_scroll];
  _list = [[SettingsList alloc] initWithMetal:self.metal inGame:NO];
  [_scroll addSubview:_list];

  __weak LauncherController* weakSelf = self;
  _list.chosen = ^(BOOL) {
    [weakSelf markPreset];
  };
  [self markPreset];
  [self showState];
  _timer = [NSTimer scheduledTimerWithTimeInterval:2
                                           repeats:YES
                                             block:^(NSTimer*) {
                                               [weakSelf showState];
                                             }];
}

- (void)viewDidAppear:(BOOL)animated {
  [super viewDidAppear:animated];
  [_scroll flashScrollIndicators];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  const CGRect bounds = self.view.bounds;
  _sky.frame = bounds;
  CGRect area = UIEdgeInsetsInsetRect(bounds, self.view.safeAreaInsets);
  area = CGRectMake(area.origin.x + 8, 16, area.size.width - 16, bounds.size.height - 36);
  const CGFloat left = MIN(236, area.size.width * 0.32);
  const CGFloat x = area.origin.x;
  const CGFloat bottom = CGRectGetMaxY(area);

  _icon.frame = CGRectMake(x, area.origin.y, 84, 84);
  _titles.frame = CGRectMake(
      x, CGRectGetMaxY(_icon.frame) + 10, left,
      [_titles systemLayoutSizeFittingSize:CGSizeMake(left, 0)
             withHorizontalFittingPriority:UILayoutPriorityRequired
                   verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
          .height);
  const CGFloat half = (left - 8) / 2;
  _log.frame = CGRectMake(x, bottom - 42, half, 42);
  _reset.frame = CGRectMake(x + half + 8, bottom - 42, half, 42);
  _play.frame = CGRectMake(x, bottom - 42 - 10 - 54, left, 54);
  const CGFloat text = CGRectGetMaxY(_titles.frame) + 8;
  _state.frame = CGRectMake(x, text, left, MAX(0, CGRectGetMinY(_play.frame) - 8 - text));

  const CGFloat right = x + left + 24;
  const CGFloat width = CGRectGetMaxX(area) - right;
  CGFloat top = area.origin.y;
  if (_presets.count) {
    const CGFloat each = (width - 8 * (_presets.count - 1)) / _presets.count;
    for (UIButton* button in _presets) {
      button.frame = CGRectMake(right + button.tag * (each + 8), top, each, 42);
    }
    top += 52;
  }
  _box.frame = CGRectMake(right, top, width, bottom - top);
  _scroll.frame = _box.bounds;
  const CGFloat inner = width - 32;
  const CGFloat height = [_list systemLayoutSizeFittingSize:CGSizeMake(inner, 0)
                              withHorizontalFittingPriority:UILayoutPriorityRequired
                                    verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
                             .height;
  _list.frame = CGRectMake(16, 14, inner, height);
  _scroll.contentSize = CGSizeMake(width, height + 28);
}

- (void)markPreset {
  const NSInteger current = CurrentPreset();
  for (UIButton* button in _presets) {
    const bool chosen = button.tag == current;
    UIColor* color = chosen ? AccentColor() : [UIColor colorWithWhite:1 alpha:0.9];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.layer.borderColor =
        (chosen ? AccentColor() : [UIColor colorWithWhite:1 alpha:0.2]).CGColor;
    button.backgroundColor = chosen ? [AccentColor() colorWithAlphaComponent:0.15] : UIColor.clearColor;
  }
}

- (void)showState {
  NSString* heat = @"เครื่องเย็น พร้อมเล่น";
  UIColor* color = [UIColor colorWithWhite:1 alpha:0.8];
  switch (NSProcessInfo.processInfo.thermalState) {
    case NSProcessInfoThermalStateNominal:
      break;
    case NSProcessInfoThermalStateFair:
      heat = @"เครื่องเริ่มอุ่น";
      break;
    default:
      heat = @"เครื่องร้อน พักก่อนจะลื่นกว่า";
      color = AccentColor();
  }
  if (NSProcessInfo.processInfo.lowPowerModeEnabled) {
    heat = [heat stringByAppendingString:@"\nโหมดประหยัดพลังงานเปิดอยู่ เกมจะช้าลง"];
    color = AccentColor();
  }
  const GameSource game = FindGame(self.documents.fileSystemRepresentation);
  if (game.state != GameState::kReady) {
    color = AccentColor();
    NSString* name = @(game.path.c_str()).lastPathComponent;
    switch (game.state) {
      case GameState::kIncomplete:
        heat = [name stringByAppendingString:@" ยังไม่ครบ\nรอคัดลอกให้เสร็จ หรือคัดลอกใหม่"];
        break;
      case GameState::kNotADisc:
        heat = [name stringByAppendingString:@" ไม่ใช่แผ่นเกม Xbox 360 ที่อ่านได้"];
        break;
      default:
        heat = @"ไม่พบไฟล์เกม\nคัดลอก Rom.img มาไว้ในโฟลเดอร์ของแอปนี้";
        break;
    }
  } else if (game.image) {
    heat = [heat stringByAppendingFormat:@"\nไฟล์เกม: %@", @(game.path.c_str()).lastPathComponent];
  }
  _state.text = heat;
  _state.textColor = color;
}

- (void)preset:(UIButton*)button {
  ApplyPreset(button.tag);
  [_list reload];
  [self markPreset];
}

- (void)reset {
  ResetPlayerSettings();
  [_list reload];
  [self markPreset];
}

- (void)share:(UIView*)sender {
  if (!ShareNewestLog([self.documents stringByAppendingPathComponent:@"logs"], sender)) {
    [_log setTitle:@"ยังไม่มี log" forState:UIControlStateNormal];
  }
}

- (void)play {
  [_timer invalidate];
  _timer = nil;
  self.view.userInteractionEnabled = NO;
  [_play setTitle:@"กำลังเปิดเกม…" forState:UIControlStateNormal];
  if (self.started) {
    self.started();
  }
}

// For the pictures of the page in the tests.
- (void)scrollTo:(CGFloat)part {
  [self.view layoutIfNeeded];
  _scroll.contentOffset =
      CGPointMake(0, MAX(0, _scroll.contentSize.height - _scroll.bounds.size.height) * part);
}
@end

UIViewController* MakeLauncher(BOOL metal, NSString* documents, void (^started)(void)) {
  LauncherController* page = [LauncherController new];
  page.metal = metal;
  page.documents = documents;
  page.started = started;
  return page;
}

UIWindow* RunLauncher(BOOL metal, NSString* documents) {
  __block BOOL done = NO;
  UIWindow* window = nil;
  for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
    if ([scene isKindOfClass:[UIWindowScene class]]) {
      window = [[UIWindow alloc] initWithWindowScene:static_cast<UIWindowScene*>(scene)];
      break;
    }
  }
  if (!window) {
    window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
  }
  window.rootViewController = MakeLauncher(metal, documents, ^{
    done = YES;
  });
  // Over the launch screen SDL keeps until the game's window is there.
  window.windowLevel = UIWindowLevelNormal + 2;
  [window makeKeyAndVisible];
  const auto turn = [] {
    @autoreleasepool {
      [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
      // Scrolling has a mode of its own.
      [NSRunLoop.currentRunLoop runMode:UITrackingRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
    }
  };
  while (!done) {
    turn();
  }
  // Shows the text on the button before the start-up holds this thread.
  for (int i = 0; i < 5; ++i) {
    turn();
  }
  return window;
}
