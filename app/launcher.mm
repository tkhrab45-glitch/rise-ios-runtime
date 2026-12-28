#import "launcher.h"

#include "game_source.h"
#import "settings_panel.h"

@interface LauncherController : UIViewController
@property(nonatomic) BOOL metal;
@property(nonatomic, copy) NSString* documents;
@property(nonatomic, copy) void (^started)(void);
@end

@implementation LauncherController {
  Backdrop* _backdrop;
  UIImageView* _icon;
  UIButton* _badge;
  UIImageView* _badgePicture;
  UIStackView* _badgeText;
  NSURL* _badgeLink;
  UIStackView* _titles;
  UILabel* _state;
  UIButton* _play;
  UIButton* _log;
  UIButton* _save;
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
  _backdrop = [[Backdrop alloc] initWithShade:0.62];
  [self.view addSubview:_backdrop];

  _icon = [[UIImageView alloc] initWithImage:CoverImage()];
  _icon.contentMode = UIViewContentModeScaleAspectFill;
  _icon.clipsToBounds = YES;
  _icon.layer.cornerRadius = 18;
  _icon.layer.borderWidth = 1;
  _icon.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
  [self.view addSubview:_icon];

  // A private copy of the app can have a card above the play button: badge.png, and badge.txt with
  // its two lines of text and the address a tap opens.
  NSBundle* bundle = NSBundle.mainBundle;
  if (UIImage* picture =
          [UIImage imageWithContentsOfFile:[bundle pathForResource:@"badge" ofType:@"png"] ?: @""]) {
    NSArray<NSString*>* lines =
        [([NSString stringWithContentsOfFile:[bundle pathForResource:@"badge" ofType:@"txt"] ?: @""
                                    encoding:NSUTF8StringEncoding
                                       error:nil]
              ?: @"") componentsSeparatedByString:@"\n"];
    _badge = [self button:nil size:14 action:@selector(openBadge)];
    _badgePicture = [[UIImageView alloc] initWithImage:picture];
    _badgePicture.layer.cornerRadius = 9;
    _badgePicture.clipsToBounds = YES;
    [_badge addSubview:_badgePicture];
    UILabel* first = [self label:lines.firstObject font:[UIFont boldSystemFontOfSize:15] alpha:1];
    UILabel* second = [self label:lines.count > 1 ? lines[1] : nil
                             font:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]
                            alpha:1];
    second.textColor = AccentColor();
    _badgeText = [[UIStackView alloc] initWithArrangedSubviews:@[ first, second ]];
    _badgeText.axis = UILayoutConstraintAxisVertical;
    _badgeText.spacing = 3;
    _badgeText.userInteractionEnabled = NO;
    [_badge addSubview:_badgeText];
    _badge.accessibilityLabel = [lines.firstObject stringByAppendingFormat:@" %@", second.text ?: @""];
    _badgeLink = lines.count > 2 && lines[2].length ? [NSURL URLWithString:lines[2]] : nil;
  }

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
    [self label:@"Rise of the Tomb Raider" font:[UIFont boldSystemFontOfSize:20] alpha:1],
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
  [_play setTitleColor:InkColor() forState:UIControlStateNormal];
  _save = [self button:@"สำรองเซฟ" size:14 action:@selector(save:)];
  _log = [self button:@"ส่งไฟล์ log" size:14 action:@selector(share:)];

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
  _box.backgroundColor = [InkColor() colorWithAlphaComponent:0.42];
  _box.layer.borderWidth = 1;
  _box.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
  _box.layer.cornerRadius = 18;
  _box.clipsToBounds = YES;
  [self.view addSubview:_box];
  _scroll = [UIScrollView new];
  _scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
  [_box addSubview:_scroll];
  _list = [[SettingsList alloc] initWithMetal:self.metal inGame:NO];
  [_scroll addSubview:_list];
  [self.view addSubview:_list.pageBar];

  __weak LauncherController* weakSelf = self;
  _list.chosen = ^(BOOL) {
    [weakSelf markPreset];
  };
  _list.turned = ^{
    [weakSelf turned];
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
  _backdrop.frame = bounds;
  CGRect area = UIEdgeInsetsInsetRect(bounds, self.view.safeAreaInsets);
  area = CGRectMake(area.origin.x + 8, 16, area.size.width - 16, bounds.size.height - 36);
  const CGFloat left = MIN(236, area.size.width * 0.32);
  const CGFloat x = area.origin.x;
  const CGFloat bottom = CGRectGetMaxY(area);

  // With the card there is less room for the cover.
  const CGFloat side =
      _badge ? MAX(72, MIN(104, area.size.height * 0.24)) : MAX(84, MIN(132, area.size.height * 0.32));
  _icon.frame = CGRectMake(x, area.origin.y, side, side);
  _titles.frame = CGRectMake(
      x, CGRectGetMaxY(_icon.frame) + 10, left,
      [_titles systemLayoutSizeFittingSize:CGSizeMake(left, 0)
             withHorizontalFittingPriority:UILayoutPriorityRequired
                   verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
          .height);
  const CGFloat half = (left - 8) / 2;
  _save.frame = CGRectMake(x, bottom - 42, half, 42);
  _log.frame = CGRectMake(x + half + 8, bottom - 42, half, 42);
  _play.frame = CGRectMake(x, bottom - 42 - 10 - 54, left, 54);
  const CGFloat text = CGRectGetMaxY(_titles.frame) + 8;
  CGFloat below = CGRectGetMinY(_play.frame) - 8;
  if (_badge) {
    const CGFloat height = 78;
    _badge.frame = CGRectMake(x, below - height, left, height);
    _badgePicture.frame = CGRectMake(5, 5, height - 10, height - 10);
    const CGFloat width = left - height - 14;
    const CGFloat text_height =
        [_badgeText systemLayoutSizeFittingSize:CGSizeMake(width, 0)
                  withHorizontalFittingPriority:UILayoutPriorityRequired
                        verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
            .height;
    _badgeText.frame = CGRectMake(height + 6, (height - text_height) / 2, width, text_height);
    below -= height + 8;
  }
  _state.frame = CGRectMake(x, text, left, MAX(0, below - text));

  const CGFloat right = x + left + 24;
  const CGFloat width = CGRectGetMaxX(area) - right;
  CGFloat top = area.origin.y;
  if (_presets.count) {
    const CGFloat each = (width - 8 * (_presets.count - 1)) / _presets.count;
    for (UIButton* button in _presets) {
      button.frame = CGRectMake(right + button.tag * (each + 8), top, each, 42);
    }
    top += 50;
  }
  _list.pageBar.frame = CGRectMake(right, top, width, 36);
  top += 44;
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

- (void)openBadge {
  if (_badgeLink) {
    [UIApplication.sharedApplication openURL:_badgeLink options:@{} completionHandler:nil];
  }
}

- (void)turned {
  _scroll.contentOffset = CGPointZero;
  [self.view setNeedsLayout];
}

- (void)save:(UIView*)sender {
  if (!ShareSaves(self.documents, sender)) {
    [_save setTitle:@"ยังไม่มีเซฟ" forState:UIControlStateNormal];
  }
}

- (void)share:(UIView*)sender {
  if (!ShareNewestLog(self.documents, sender)) {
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
- (void)showPage:(NSInteger)page {
  [_list showPage:page];
  [self turned];
}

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
