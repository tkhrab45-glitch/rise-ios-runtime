#import "touch_controls.h"

#include <algorithm>
#include <cmath>

#include <SDL3/SDL.h>

namespace {

enum class Kind { kButton, kTrigger, kStick };

struct Control {
  const char* label;
  Kind kind;
  int code;  // SDL_GamepadButton, or the first SDL_GamepadAxis
  // Distance of the center from the edge of the safe area. A negative x counts from the right and
  // a negative y from the bottom.
  CGFloat x, y, size;
};

constexpr Control kControls[] = {
    {"", Kind::kStick, SDL_GAMEPAD_AXIS_LEFTX, 84, -84, 128},
    {"", Kind::kStick, SDL_GAMEPAD_AXIS_RIGHTX, -190, -84, 116},
    {"A", Kind::kButton, SDL_GAMEPAD_BUTTON_SOUTH, -76, -118, 50},
    {"B", Kind::kButton, SDL_GAMEPAD_BUTTON_EAST, -30, -162, 50},
    {"X", Kind::kButton, SDL_GAMEPAD_BUTTON_WEST, -122, -162, 50},
    {"Y", Kind::kButton, SDL_GAMEPAD_BUTTON_NORTH, -76, -206, 50},
    {"▲", Kind::kButton, SDL_GAMEPAD_BUTTON_DPAD_UP, 76, -240, 40},
    {"▼", Kind::kButton, SDL_GAMEPAD_BUTTON_DPAD_DOWN, 76, -184, 40},
    {"◀", Kind::kButton, SDL_GAMEPAD_BUTTON_DPAD_LEFT, 32, -212, 40},
    {"▶", Kind::kButton, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, 120, -212, 40},
    {"LT", Kind::kTrigger, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, 36, 40, 52},
    {"LB", Kind::kButton, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, 100, 40, 48},
    {"RT", Kind::kTrigger, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, -36, 40, 52},
    {"RB", Kind::kButton, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, -100, 40, 48},
    {"L3", Kind::kButton, SDL_GAMEPAD_BUTTON_LEFT_STICK, 180, -36, 38},
    {"R3", Kind::kButton, SDL_GAMEPAD_BUTTON_RIGHT_STICK, -280, -36, 38},
    {"View", Kind::kButton, SDL_GAMEPAD_BUTTON_BACK, 164, 40, 40},
    {"Menu", Kind::kButton, SDL_GAMEPAD_BUTTON_START, -164, 40, 40},
};

}  // namespace

@interface PadControl : UIView
- (instancetype)initWithControl:(const Control*)control;
@property(nonatomic, readonly) const Control* control;
// Called with the pressed state as x for a button or a trigger, and the direction for a stick.
@property(nonatomic, copy) void (^changed)(const Control* control, CGPoint value);
@end

@implementation PadControl {
  UIView* _knob;
}

- (instancetype)initWithControl:(const Control*)control {
  if ((self = [super initWithFrame:CGRectMake(0, 0, control->size, control->size)])) {
    _control = control;
    self.layer.cornerRadius = control->size / 2;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
    if (control->kind == Kind::kStick) {
      const CGFloat size = control->size * 0.4;
      _knob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
      _knob.layer.cornerRadius = size / 2;
      _knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
      _knob.userInteractionEnabled = NO;
      _knob.center = CGPointMake(control->size / 2, control->size / 2);
      [self addSubview:_knob];
    } else {
      UILabel* label = [[UILabel alloc] initWithFrame:self.bounds];
      label.text = @(control->label);
      label.textAlignment = NSTextAlignmentCenter;
      label.textColor = [UIColor colorWithWhite:1 alpha:0.8];
      label.font = [UIFont boldSystemFontOfSize:control->size * 0.3];
      [self addSubview:label];
    }
  }
  return self;
}

- (void)send:(CGPoint)value {
  if (_knob) {
    const CGFloat half = _control->size / 2;
    _knob.center = CGPointMake(half + value.x * half * 0.6, half + value.y * half * 0.6);
  } else {
    self.backgroundColor = [UIColor colorWithWhite:value.x > 0 ? 1 : 0 alpha:0.25];
  }
  if (self.changed) {
    self.changed(_control, value);
  }
}

- (void)press:(UITouch*)touch {
  if (!_knob) {
    [self send:CGPointMake(1, 0)];
    return;
  }
  const CGPoint at = [touch locationInView:self];
  const CGFloat half = _control->size / 2;
  CGFloat x = (at.x - half) / (half * 0.8);
  CGFloat y = (at.y - half) / (half * 0.8);
  if (const CGFloat length = std::hypot(x, y); length > 1) {
    x /= length;
    y /= length;
  }
  [self send:CGPointMake(x, y)];
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self press:touches.anyObject];
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_knob) {
    [self press:touches.anyObject];
  }
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self send:CGPointZero];
}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self send:CGPointZero];
}
@end

@implementation TouchControls {
  NSMutableArray<PadControl*>* _controls;
  UILabel* _status;
  UILabel* _message;
  UIButton* _gear;
  SDL_JoystickID _pad;
  SDL_Joystick* _joystick;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.multipleTouchEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self openPad];

    _controls = [NSMutableArray array];
    __weak TouchControls* weakSelf = self;
    for (const Control& control : kControls) {
      PadControl* view = [[PadControl alloc] initWithControl:&control];
      view.changed = ^(const Control* changed, CGPoint value) {
        [weakSelf control:changed moved:value];
      };
      [_controls addObject:view];
      [self addSubview:view];
    }

    _status = [UILabel new];
    _status.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _status.textColor = UIColor.whiteColor;
    _status.shadowColor = UIColor.blackColor;
    _status.textAlignment = NSTextAlignmentCenter;
    _status.userInteractionEnabled = YES;
    [_status addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(tapStatus)]];
    _status.adjustsFontSizeToFitWidth = YES;
    _status.minimumScaleFactor = 0.6;
    [self addSubview:_status];

    _gear = [UIButton buttonWithType:UIButtonTypeSystem];
    [_gear setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    _gear.tintColor = [UIColor colorWithWhite:1 alpha:0.8];
    _gear.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    _gear.layer.cornerRadius = 18;
    [_gear addTarget:self
                  action:@selector(tapGear)
        forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_gear];

    _message = [UILabel new];
    _message.font = [UIFont systemFontOfSize:15];
    _message.textColor = UIColor.whiteColor;
    _message.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
    _message.textAlignment = NSTextAlignmentCenter;
    _message.numberOfLines = 0;
    _message.hidden = YES;
    [self addSubview:_message];
  }
  return self;
}

- (void)tapGear {
  if (self.gearTapped) {
    self.gearTapped();
  }
}

- (void)showControls:(BOOL)show opacity:(CGFloat)opacity size:(CGFloat)size {
  for (PadControl* view in _controls) {
    view.hidden = !show;
    view.alpha = opacity;
    view.transform = CGAffineTransformMakeScale(size, size);
  }
}

- (void)setShowsStatus:(BOOL)shows {
  _status.hidden = !shows;
}
- (BOOL)showsStatus {
  return !_status.hidden;
}

- (void)tapStatus {
  if (self.statusTapped) {
    self.statusTapped();
  }
}

- (void)openPad {
  SDL_VirtualJoystickDesc description;
  SDL_INIT_INTERFACE(&description);
  description.type = SDL_JOYSTICK_TYPE_GAMEPAD;
  description.naxes = SDL_GAMEPAD_AXIS_COUNT;
  description.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
  description.name = "Touch controls";
  _pad = SDL_AttachVirtualJoystick(&description);
  _joystick = _pad ? SDL_OpenJoystick(_pad) : nullptr;
  if (!_joystick) {
    NSLog(@"No touch gamepad: %s", SDL_GetError());
    return;
  }
  // A trigger at rest is at the low end of its axis.
  SDL_SetJoystickVirtualAxis(_joystick, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
  SDL_SetJoystickVirtualAxis(_joystick, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
}

- (void)dealloc {
  if (_joystick) {
    SDL_CloseJoystick(_joystick);
  }
  if (_pad) {
    SDL_DetachVirtualJoystick(_pad);
  }
}

- (void)control:(const Control*)control moved:(CGPoint)value {
  if (!_joystick) {
    return;
  }
  const auto axis = [](CGFloat position) {
    return static_cast<Sint16>(std::clamp<CGFloat>(position, -1, 1) * SDL_JOYSTICK_AXIS_MAX);
  };
  switch (control->kind) {
    case Kind::kButton:
      SDL_SetJoystickVirtualButton(_joystick, control->code, value.x > 0);
      break;
    case Kind::kTrigger:
      SDL_SetJoystickVirtualAxis(_joystick, control->code,
                                 value.x > 0 ? SDL_JOYSTICK_AXIS_MAX : SDL_JOYSTICK_AXIS_MIN);
      break;
    case Kind::kStick:
      SDL_SetJoystickVirtualAxis(_joystick, control->code, axis(value.x));
      SDL_SetJoystickVirtualAxis(_joystick, control->code + 1, axis(value.y));
      break;
  }
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  for (PadControl* view in _controls) {
    const Control* control = view.control;
    view.center = CGPointMake(
        control->x < 0 ? CGRectGetMaxX(area) + control->x : CGRectGetMinX(area) + control->x,
        control->y < 0 ? CGRectGetMaxY(area) + control->y : CGRectGetMinY(area) + control->y);
  }
  _status.frame = CGRectMake(CGRectGetMidX(area) - 200, CGRectGetMinY(area), 360, 36);
  _gear.frame = CGRectMake(CGRectGetMidX(area) + 166, CGRectGetMinY(area) + 2, 36, 36);
  _message.frame = CGRectInset(area, area.size.width * 0.26, area.size.height * 0.26);
}

// Touches outside a control go to the window below.
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
  UIView* view = [super hitTest:point withEvent:event];
  return view == self ? nil : view;
}

- (void)setStatus:(NSString*)status {
  _status.text = status;
}
- (NSString*)status {
  return _status.text;
}
- (void)setMessage:(NSString*)message {
  _message.text = message;
  _message.hidden = message == nil;
}
- (NSString*)message {
  return _message.text;
}
@end
