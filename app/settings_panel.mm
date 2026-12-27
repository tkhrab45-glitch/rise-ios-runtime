#import "settings_panel.h"

#include <iterator>

namespace {

enum class Kind { kSwitch, kSlider };

struct Row {
  NSString* key;
  NSString* title;
  Kind kind;
  float initial;
  float low;
  float high;
  bool restart;
  bool metal_only;
};

const Row kRows[] = {
    {@"volume", @"ระดับเสียง", Kind::kSlider, 1.0f, 0.0f, 2.0f, false, false},
    {@"opacity", @"ความชัดของปุ่ม", Kind::kSlider, 1.0f, 0.15f, 1.0f, false, false},
    {@"size", @"ขนาดปุ่ม", Kind::kSlider, 1.0f, 0.7f, 1.4f, false, false},
    {@"show_controls", @"แสดงปุ่มบนจอ", Kind::kSwitch, 1, 0, 1, false, false},
    {@"show_status", @"แสดง FPS และความร้อน", Kind::kSwitch, 1, 0, 1, false, false},
    {@"fill", @"ภาพเต็มจอ (ภาพจะยืด)", Kind::kSwitch, 0, 0, 1, false, true},
    {@"background_shaders", @"เตรียม shader เบื้องหลัง (กระตุกน้อยลง แต่บางอย่างอาจโผล่ช้า)",
     Kind::kSwitch, 0, 0, 1, true, true},
    {@"vulkan", @"ใช้ Vulkan แทน Metal (ช้ากว่า)", Kind::kSwitch, 0, 0, 1, true, true},
    {@"old_sync", @"รอ GPU แบบเดิม (ช้ากว่า ใช้เมื่อภาพกะพริบ)", Kind::kSwitch, 0, 0, 1, false, true},
    {@"early_signals", @"ทดสอบ: สัญญาณเร็ว (ภาพอาจกะพริบ)", Kind::kSwitch, 0, 0, 1, false, true},
};

float Value(NSString* key) {
  if (NSNumber* saved = [NSUserDefaults.standardUserDefaults objectForKey:key]) {
    return saved.floatValue;
  }
  for (const Row& row : kRows) {
    if ([row.key isEqualToString:key]) {
      return row.initial;
    }
  }
  return 0;
}

}  // namespace

PlayerSettings LoadPlayerSettings() {
  return {
      .vulkan = Value(@"vulkan") != 0,
      .background_shaders = Value(@"background_shaders") != 0,
      .old_sync = Value(@"old_sync") != 0,
      .early_signals = Value(@"early_signals") != 0,
      .fill = Value(@"fill") != 0,
      .show_status = Value(@"show_status") != 0,
      .show_controls = Value(@"show_controls") != 0,
      .opacity = Value(@"opacity"),
      .size = Value(@"size"),
      .volume = Value(@"volume"),
  };
}

@implementation SettingsPanel {
  UIView* _box;
  UIScrollView* _scroll;
  UIStackView* _list;
  UILabel* _note;
}

- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal {
  if ((self = [super initWithFrame:frame])) {
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    self.multipleTouchEnabled = YES;

    _box = [UIView new];
    _box.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.95];
    _box.layer.cornerRadius = 16;
    _box.clipsToBounds = YES;
    [self addSubview:_box];

    _scroll = [UIScrollView new];
    [_box addSubview:_scroll];
    _list = [UIStackView new];
    _list.axis = UILayoutConstraintAxisVertical;
    _list.spacing = 10;
    [_scroll addSubview:_list];

    UILabel* title = [UILabel new];
    title.text = @"ตั้งค่า";
    title.font = [UIFont boldSystemFontOfSize:20];
    title.textColor = UIColor.whiteColor;
    [_list addArrangedSubview:[self line:title with:[self button:@"ปิด" action:@selector(close)]]];

    for (NSUInteger i = 0; i < std::size(kRows); ++i) {
      const Row& row = kRows[i];
      if (row.metal_only && !metal) {
        continue;
      }
      UILabel* label = [UILabel new];
      label.text = row.restart ? [row.title stringByAppendingString:@" *"] : row.title;
      label.font = [UIFont systemFontOfSize:15];
      label.textColor = UIColor.whiteColor;
      label.numberOfLines = 0;
      UIControl* control = nil;
      if (row.kind == Kind::kSwitch) {
        UISwitch* choice = [UISwitch new];
        choice.on = Value(row.key) != 0;
        control = choice;
      } else {
        UISlider* slider = [UISlider new];
        slider.minimumValue = row.low;
        slider.maximumValue = row.high;
        slider.value = Value(row.key);
        [slider.widthAnchor constraintEqualToConstant:200].active = YES;
        control = slider;
      }
      control.tag = static_cast<NSInteger>(i);
      [control addTarget:self
                    action:@selector(set:)
          forControlEvents:UIControlEventValueChanged];
      [_list addArrangedSubview:[self line:label with:control]];
    }

    _note = [UILabel new];
    _note.text = @"* มีผลเมื่อปิดแอปแล้วเปิดใหม่";
    _note.font = [UIFont systemFontOfSize:13];
    _note.textColor = [UIColor colorWithWhite:0.7 alpha:1];
    [_list addArrangedSubview:[self line:_note
                                    with:[self button:@"ส่งไฟล์ log" action:@selector(share:)]]];
  }
  return self;
}

- (UIButton*)button:(NSString*)title action:(SEL)action {
  UIButton* button = [UIButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:title forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont boldSystemFontOfSize:16];
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [button.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;
  return button;
}

- (UIStackView*)line:(UIView*)left with:(UIView*)right {
  UIStackView* line = [[UIStackView alloc] initWithArrangedSubviews:@[ left, right ]];
  line.alignment = UIStackViewAlignmentCenter;
  line.spacing = 16;
  [right setContentHuggingPriority:UILayoutPriorityRequired
                           forAxis:UILayoutConstraintAxisHorizontal];
  [right setContentCompressionResistancePriority:UILayoutPriorityRequired
                                         forAxis:UILayoutConstraintAxisHorizontal];
  return line;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  const CGFloat width = MIN(area.size.width - 24, 540);
  const CGFloat inner = width - 40;
  const CGFloat height =
      [_list systemLayoutSizeFittingSize:CGSizeMake(inner, 0)
           withHorizontalFittingPriority:UILayoutPriorityRequired
                 verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
          .height;
  const CGFloat box = MIN(height + 32, area.size.height - 16);
  _box.frame = CGRectMake(CGRectGetMidX(area) - width / 2, CGRectGetMidY(area) - box / 2, width, box);
  _scroll.frame = _box.bounds;
  _list.frame = CGRectMake(20, 16, inner, height);
  _scroll.contentSize = CGSizeMake(width, height + 32);
}

- (void)set:(UIControl*)control {
  const Row& row = kRows[control.tag];
  const float value = row.kind == Kind::kSwitch ? (static_cast<UISwitch*>(control).on ? 1.0f : 0.0f)
                                                : static_cast<UISlider*>(control).value;
  [NSUserDefaults.standardUserDefaults setObject:@(value) forKey:row.key];
  if (row.restart) {
    _note.textColor = UIColor.systemYellowColor;
  } else if (self.changed) {
    self.changed();
  }
}

- (void)close {
  void (^closed)(void) = self.closed;
  [self removeFromSuperview];
  if (closed) {
    closed();
  }
}

- (void)share:(UIView*)sender {
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* newest = nil;
  NSDate* newest_date = NSDate.distantPast;
  for (NSURL* file in [files contentsOfDirectoryAtURL:[NSURL fileURLWithPath:self.logFolder]
                           includingPropertiesForKeys:@[ NSURLContentModificationDateKey ]
                                              options:0
                                                error:nil]) {
    NSDate* date = nil;
    [file getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
    if (date && [date compare:newest_date] == NSOrderedDescending) {
      newest = file;
      newest_date = date;
    }
  }
  if (!newest) {
    _note.text = @"ยังไม่มีไฟล์ log";
    return;
  }
  // The log goes on while it is shared, so a copy is.
  NSURL* copy = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
      URLByAppendingPathComponent:newest.lastPathComponent];
  [files removeItemAtURL:copy error:nil];
  if (![files copyItemAtURL:newest toURL:copy error:nil]) {
    copy = newest;
  }
  UIActivityViewController* sheet = [[UIActivityViewController alloc] initWithActivityItems:@[ copy ]
                                                                      applicationActivities:nil];
  sheet.popoverPresentationController.sourceView = sender;
  [self.window.rootViewController presentViewController:sheet animated:YES completion:nil];
}

@end
