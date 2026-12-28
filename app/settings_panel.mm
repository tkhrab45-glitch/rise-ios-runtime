#import "settings_panel.h"

#include <iterator>

namespace {

enum class Kind { kHeading, kSwitch, kSlider, kChoice };

struct Option {
  NSString* title;
  float value;
};

struct Row {
  Kind kind;
  NSString* key;
  NSString* title;
  NSString* note;
  float initial;
  float low;
  float high;
  bool restart;
  bool metal_only;
  Option options[5];
};

const Row kRows[] = {
    {Kind::kHeading, nil, @"ภาพ", nil, 0, 0, 0, false, true},
    {Kind::kChoice, @"frame_limit", @"เฟรมเรต", @"60 ลื่นกว่าแต่ร้อนเร็ว ถ้าเครื่องไม่ไหวจะกลับไป 30 เองชั่วคราว", 0, 0, 0,
     false, true, {{@"30", 0}, {@"60", 60}, {@"24", 24}, {@"20", 20}}},
    {Kind::kChoice, @"scene_height", @"ความละเอียดฉากในเกม", @"ต่ำลงแล้วลื่นขึ้นและร้อนน้อยลง เมนูยังคมเท่าเดิม", 576, 0, 0,
     true, true, {{@"576p", 576}, {@"640p", 640}, {@"720p", 720}}},
    {Kind::kSwitch, @"auto_scene", @"ลดความละเอียดเองตอนเครื่องร้อน",
     @"เมื่อร้อนจนเฟรมตก ฉากจะเบลอขึ้นเล็กน้อย แล้วกลับมาคมเมื่อเย็นลง ไม่มีผลเมื่อเลือก 720p", 1, 0, 1, false, true},
    {Kind::kChoice, @"output_height", @"ความละเอียดภาพบนจอ", @"เกมวาดที่ 720p แล้วขยายเป็นขนาดนี้", 720, 0, 0,
     false, true, {{@"720p", 720}, {@"900p", 900}, {@"1080p", 1080}, {@"เต็มจอ", 0}}},
    {Kind::kChoice, @"scaler", @"ขยายภาพให้คม", @"FSR กับ MetalFX เห็นผลเมื่อเลือกสูงกว่า 720p", 0, 0, 0,
     false, true, {{@"ปิด", 0}, {@"CAS", 1}, {@"FSR", 2}, {@"MetalFX", 3}}},
    {Kind::kChoice, @"antialiasing", @"ลดรอยหยัก", @"ขอบวัตถุเรียบขึ้น แต่ภาพนุ่มลงเล็กน้อย", 0, 0, 0, false,
     true, {{@"ปิด", 0}, {@"FXAA", 1}, {@"FXAA สูง", 2}}},
    {Kind::kChoice, @"anisotropic", @"พื้นผิวคมชัด", @"พื้นและกำแพงที่มองเฉียง ๆ จะคมขึ้น", -1, 0, 0, false, true,
     {{@"ตามเกม", -1}, {@"ปิด", 0}, {@"4x", 3}, {@"8x", 4}, {@"16x", 5}}},
    {Kind::kChoice, @"picture_size", @"ขนาดภาพบนจอ", @"ย่อภาพเกมให้เล็กลง ปุ่มสัมผัสอยู่ที่เดิม", 1, 0, 0,
     false, true, {{@"100%", 1}, {@"90%", 0.9f}, {@"80%", 0.8f}, {@"70%", 0.7f}, {@"60%", 0.6f}}},
    {Kind::kChoice, @"fill", @"สัดส่วนภาพ", @"เต็มจอจะยืดภาพออกด้านข้าง", 0, 0, 0, false, true,
     {{@"16:9", 0}, {@"เต็มจอ", 1}}},

    {Kind::kHeading, nil, @"ปุ่มและเสียง", nil, 0, 0, 0, false, false},
    {Kind::kSlider, @"volume", @"ระดับเสียง", nil, 1, 0, 2, false, false},
    {Kind::kSlider, @"opacity", @"ความชัดของปุ่ม", nil, 1, 0.15f, 1, false, false},
    {Kind::kSlider, @"size", @"ขนาดปุ่ม", nil, 1, 0.7f, 1.4f, false, false},
    {Kind::kSwitch, @"show_controls", @"แสดงปุ่มบนจอ", @"ปิดได้เมื่อใช้จอยจริง", 1, 0, 1, false, false},
    {Kind::kSwitch, @"show_status", @"แสดง FPS และความร้อน", nil, 1, 0, 1, false, false},

    {Kind::kHeading, nil, @"ขั้นสูง", nil, 0, 0, 0, false, false},
    {Kind::kSwitch, @"background_shaders", @"เตรียม shader เบื้องหลัง",
     @"กระตุกน้อยลง แต่บางอย่างอาจโผล่ช้า", 1, 0, 1, true, true},
    {Kind::kSwitch, @"precise_pixels", @"คำนวณผิวภาพละเอียด",
     @"หนักขึ้นและร้อนขึ้น เปิดเมื่อผิวภาพมีจุดหรือลายแปลก", 0, 0, 1, true, true},
    {Kind::kChoice, @"sync", @"การรอ GPU", @"ใช้แบบใหม่ ถ้าภาพผิดปกติให้เลือกแบบเดิม", 0, 0, 0, false, true,
     {{@"ใหม่", 0}, {@"แบบเดิม", 2}, {@"กันกะพริบ", 1}}},
    {Kind::kSwitch, @"vulkan", @"ใช้ Vulkan แทน Metal", @"ช้ากว่ามาก และตัวเลือกภาพด้านบนไม่มีผล", 0, 0, 1, true,
     true},
    {Kind::kSwitch, @"show_launcher", @"แสดงหน้าตั้งค่าก่อนเข้าเกม", nil, 1, 0, 1, false, false},
};

struct Preset {
  NSString* name;
  float frame_limit, scene_height, output_height, scaler, antialiasing, anisotropic;
};
const Preset kPresets[] = {
    {@"ประหยัดแบต", 24, 576, 720, 0, 0, 0},
    {@"ลื่นไหล", 0, 576, 720, 0, 0, -1},
    {@"คมชัด", 0, 720, 1080, 3, 1, 5},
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

void Save(NSString* key, float value) {
  [NSUserDefaults.standardUserDefaults setObject:@(value) forKey:key];
}

UILabel* Label(NSString* text, UIFont* font, CGFloat alpha) {
  UILabel* label = [UILabel new];
  label.text = text;
  label.font = font;
  label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
  label.numberOfLines = 0;
  return label;
}

}  // namespace

UIColor* AccentColor() {
  return [UIColor colorWithRed:0.95 green:0.68 blue:0.33 alpha:1];
}

PlayerSettings LoadPlayerSettings() {
  return {
      .vulkan = Value(@"vulkan") != 0,
      .precise_pixels = Value(@"precise_pixels") != 0,
      .scene_height = static_cast<int>(Value(@"scene_height")),
      .background_shaders = Value(@"background_shaders") != 0,
      .sync = static_cast<int>(Value(@"sync")),
      .fill = Value(@"fill") != 0,
      .show_status = Value(@"show_status") != 0,
      .show_controls = Value(@"show_controls") != 0,
      .show_launcher = Value(@"show_launcher") != 0,
      .opacity = Value(@"opacity"),
      .size = Value(@"size"),
      .volume = Value(@"volume"),
      .frame_limit = static_cast<int>(Value(@"frame_limit")),
      .output_height = static_cast<int>(Value(@"output_height")),
      .scaler = static_cast<int>(Value(@"scaler")),
      .antialiasing = static_cast<int>(Value(@"antialiasing")),
      .anisotropic = static_cast<int>(Value(@"anisotropic")),
      .picture_size = Value(@"picture_size"),
  };
}

NSArray<NSString*>* PresetNames() {
  NSMutableArray* names = [NSMutableArray array];
  for (const Preset& preset : kPresets) {
    [names addObject:preset.name];
  }
  return names;
}

void ApplyPreset(NSInteger index) {
  const Preset& preset = kPresets[index];
  Save(@"frame_limit", preset.frame_limit);
  Save(@"scene_height", preset.scene_height);
  Save(@"output_height", preset.output_height);
  Save(@"scaler", preset.scaler);
  Save(@"antialiasing", preset.antialiasing);
  Save(@"anisotropic", preset.anisotropic);
}

NSInteger CurrentPreset() {
  for (size_t i = 0; i < std::size(kPresets); ++i) {
    const Preset& preset = kPresets[i];
    if (Value(@"frame_limit") == preset.frame_limit &&
        Value(@"scene_height") == preset.scene_height &&
        Value(@"output_height") == preset.output_height && Value(@"scaler") == preset.scaler &&
        Value(@"antialiasing") == preset.antialiasing &&
        Value(@"anisotropic") == preset.anisotropic) {
      return static_cast<NSInteger>(i);
    }
  }
  return NSNotFound;
}

void ResetPlayerSettings() {
  for (const Row& row : kRows) {
    if (row.key) {
      [NSUserDefaults.standardUserDefaults removeObjectForKey:row.key];
    }
  }
}

BOOL ShareNewestLog(NSString* folder, UIView* from) {
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* newest = nil;
  NSDate* newest_date = NSDate.distantPast;
  for (NSURL* file in [files contentsOfDirectoryAtURL:[NSURL fileURLWithPath:folder]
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
    return NO;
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
  sheet.popoverPresentationController.sourceView = from;
  [from.window.rootViewController presentViewController:sheet animated:YES completion:nil];
  return YES;
}

// A capsule with the options side by side, the chosen one filled.
@interface OptionBar : UIControl
@property(nonatomic) NSInteger index;
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles;
@end

@implementation OptionBar {
  UIView* _mark;
  NSMutableArray<UILabel*>* _labels;
  NSMutableArray<NSNumber*>* _widths;
  CGFloat _total;
}

- (instancetype)initWithTitles:(NSArray<NSString*>*)titles {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _mark = [UIView new];
    _mark.backgroundColor = AccentColor();
    _mark.userInteractionEnabled = NO;
    [self addSubview:_mark];
    _labels = [NSMutableArray array];
    _widths = [NSMutableArray array];
    UIFont* font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    for (NSString* title in titles) {
      UILabel* label = Label(title, font, 1);
      label.numberOfLines = 1;
      label.textAlignment = NSTextAlignmentCenter;
      [self addSubview:label];
      [_labels addObject:label];
      const CGFloat width = MAX(44, ceil([title sizeWithAttributes:@{NSFontAttributeName : font}].width) + 18);
      [_widths addObject:@(width)];
      _total += width;
    }
    self.isAccessibilityElement = NO;
  }
  return self;
}

- (CGSize)intrinsicContentSize {
  return CGSizeMake(_total + 6, 36);
}

- (void)setIndex:(NSInteger)index {
  _index = index;
  [self setNeedsLayout];
}

- (void)layoutSubviews {
  [super layoutSubviews];
  self.layer.cornerRadius = self.bounds.size.height / 2;
  const CGFloat scale = (self.bounds.size.width - 6) / _total;
  const CGFloat height = self.bounds.size.height - 6;
  CGFloat x = 3;
  _mark.hidden = YES;
  for (NSUInteger i = 0; i < _labels.count; ++i) {
    const CGRect frame = CGRectMake(x, 3, _widths[i].doubleValue * scale, height);
    _labels[i].frame = frame;
    const bool chosen = static_cast<NSInteger>(i) == _index;
    _labels[i].textColor =
        chosen ? [UIColor colorWithWhite:0.06 alpha:1] : [UIColor colorWithWhite:1 alpha:0.85];
    if (chosen) {
      _mark.hidden = NO;
      _mark.frame = frame;
      _mark.layer.cornerRadius = height / 2;
    }
    x += frame.size.width;
  }
}

- (void)endTrackingWithTouch:(UITouch*)touch withEvent:(UIEvent*)event {
  [super endTrackingWithTouch:touch withEvent:event];
  const CGPoint at = [touch locationInView:self];
  if (!CGRectContainsPoint(CGRectInset(self.bounds, 0, -12), at)) {
    return;
  }
  for (NSUInteger i = 0; i < _labels.count; ++i) {
    if (at.x < CGRectGetMaxX(_labels[i].frame) || i + 1 == _labels.count) {
      self.index = static_cast<NSInteger>(i);
      [self sendActionsForControlEvents:UIControlEventValueChanged];
      return;
    }
  }
}
@end

@implementation SettingsList {
  NSMutableArray<UIControl*>* _choices;
}

- (instancetype)initWithMetal:(BOOL)metal inGame:(BOOL)inGame {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.axis = UILayoutConstraintAxisVertical;
    self.spacing = 14;
    _choices = [NSMutableArray array];
    for (NSUInteger i = 0; i < std::size(kRows); ++i) {
      const Row& row = kRows[i];
      if (row.metal_only && !metal) {
        continue;
      }
      if (row.kind == Kind::kHeading) {
        UILabel* heading = Label(row.title, [UIFont boldSystemFontOfSize:13], 1);
        heading.textColor = AccentColor();
        if (UIView* last = self.arrangedSubviews.lastObject) {
          [self setCustomSpacing:22 afterView:last];
        }
        [self addArrangedSubview:heading];
        continue;
      }
      UIControl* choice = nil;
      if (row.kind == Kind::kSwitch) {
        UISwitch* toggle = [UISwitch new];
        toggle.onTintColor = AccentColor();
        choice = toggle;
      } else if (row.kind == Kind::kSlider) {
        UISlider* slider = [UISlider new];
        slider.minimumValue = row.low;
        slider.maximumValue = row.high;
        slider.minimumTrackTintColor = AccentColor();
        [slider.widthAnchor constraintEqualToConstant:200].active = YES;
        choice = slider;
      } else {
        NSMutableArray* titles = [NSMutableArray array];
        for (const Option& option : row.options) {
          if (option.title) {
            [titles addObject:option.title];
          }
        }
        choice = [[OptionBar alloc] initWithTitles:titles];
      }
      choice.tag = static_cast<NSInteger>(i);
      [choice addTarget:self action:@selector(set:) forControlEvents:UIControlEventValueChanged];
      [_choices addObject:choice];

      NSString* title = row.restart && inGame ? [row.title stringByAppendingString:@" *"] : row.title;
      UIStackView* text = [[UIStackView alloc]
          initWithArrangedSubviews:@[ Label(title, [UIFont boldSystemFontOfSize:15], 1) ]];
      text.axis = UILayoutConstraintAxisVertical;
      text.spacing = 1;
      if (row.note) {
        [text addArrangedSubview:Label(row.note, [UIFont systemFontOfSize:12], 0.6)];
      }
      UIStackView* line = [[UIStackView alloc] initWithArrangedSubviews:@[ text, choice ]];
      line.alignment = UIStackViewAlignmentCenter;
      line.spacing = 12;
      [text setContentHuggingPriority:UILayoutPriorityDefaultLow
                              forAxis:UILayoutConstraintAxisHorizontal];
      [choice setContentHuggingPriority:UILayoutPriorityRequired
                                forAxis:UILayoutConstraintAxisHorizontal];
      [choice setContentCompressionResistancePriority:UILayoutPriorityRequired
                                              forAxis:UILayoutConstraintAxisHorizontal];
      [self addArrangedSubview:line];
    }
    [self reload];
  }
  return self;
}

- (void)reload {
  for (UIControl* choice in _choices) {
    const Row& row = kRows[choice.tag];
    const float value = Value(row.key);
    if (row.kind == Kind::kSwitch) {
      static_cast<UISwitch*>(choice).on = value != 0;
    } else if (row.kind == Kind::kSlider) {
      static_cast<UISlider*>(choice).value = value;
    } else {
      NSInteger index = 0;
      for (NSUInteger i = 0; i < std::size(row.options); ++i) {
        if (row.options[i].title && row.options[i].value == value) {
          index = static_cast<NSInteger>(i);
        }
      }
      static_cast<OptionBar*>(choice).index = index;
    }
  }
}

- (void)set:(UIControl*)choice {
  const Row& row = kRows[choice.tag];
  float value = 0;
  if (row.kind == Kind::kSwitch) {
    value = static_cast<UISwitch*>(choice).on ? 1 : 0;
  } else if (row.kind == Kind::kSlider) {
    value = static_cast<UISlider*>(choice).value;
  } else {
    value = row.options[static_cast<OptionBar*>(choice).index].value;
  }
  Save(row.key, value);
  if (self.chosen) {
    self.chosen(row.restart);
  }
}
@end

@implementation SettingsPanel {
  UIView* _box;
  UIScrollView* _scroll;
  UIStackView* _list;
  UILabel* _note;
}

- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal {
  if ((self = [super initWithFrame:frame])) {
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.multipleTouchEnabled = YES;

    _box = [UIView new];
    _box.backgroundColor = [UIColor colorWithRed:0.07 green:0.1 blue:0.15 alpha:0.95];
    _box.layer.cornerRadius = 20;
    _box.clipsToBounds = YES;
    [self addSubview:_box];
    _scroll = [UIScrollView new];
    _scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    [_box addSubview:_scroll];

    SettingsList* rows = [[SettingsList alloc] initWithMetal:metal inGame:YES];
    _note = Label(@"* มีผลเมื่อปิดแอปแล้วเปิดใหม่", [UIFont systemFontOfSize:13], 0.7);
    _list = [[UIStackView alloc] initWithArrangedSubviews:@[
      [self line:Label(@"ตั้งค่า", [UIFont boldSystemFontOfSize:20], 1)
            with:[self button:@"ปิด" action:@selector(close)]],
      rows,
      [self line:_note with:[self button:@"ส่งไฟล์ log" action:@selector(share:)]],
    ]];
    _list.axis = UILayoutConstraintAxisVertical;
    _list.spacing = 12;
    [_scroll addSubview:_list];

    __weak SettingsPanel* weakSelf = self;
    rows.chosen = ^(BOOL restart) {
      [weakSelf chosen:restart];
    };
  }
  return self;
}

- (void)chosen:(BOOL)restart {
  if (restart) {
    _note.textColor = AccentColor();
  } else if (self.changed) {
    self.changed();
  }
}

- (UIButton*)button:(NSString*)title action:(SEL)action {
  UIButton* button = [UIButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:title forState:UIControlStateNormal];
  button.tintColor = AccentColor();
  button.titleLabel.font = [UIFont boldSystemFontOfSize:16];
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [button.heightAnchor constraintGreaterThanOrEqualToConstant:40].active = YES;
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
  const CGFloat width = MIN(area.size.width - 24, 640);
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

- (void)close {
  [self removeFromSuperview];
}

- (void)share:(UIView*)sender {
  if (!ShareNewestLog(self.logFolder, sender)) {
    _note.text = @"ยังไม่มีไฟล์ log";
  }
}

@end
