#import "touch_controls.h"

#import <CoreMotion/CoreMotion.h>
#import <GameController/GameController.h>

#import "phone_rumble.h"
#import "settings_panel.h"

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

// The game doesn't see the middle of a stick, so small movements start behind it.
constexpr CGFloat kStickMiddle = 0.2;

CGPoint BeyondMiddle(CGFloat x, CGFloat y) {
  const CGFloat length = std::hypot(x, y);
  if (length < 0.004) {
    return CGPointZero;
  }
  const CGFloat wanted = std::min<CGFloat>(1, kStickMiddle + length * (1 - kStickMiddle));
  return CGPointMake(x * wanted / length, y * wanted / length);
}

// Set and used on the main thread.
__weak PhoneRumble* phone_rumble;

bool SDLCALL RumblePhone(void*, Uint16 low, Uint16 high) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [phone_rumble setLow:low / 65535.0f high:high / 65535.0f];
  });
  return true;
}

}  // namespace

@interface PadControl : UIView
- (instancetype)initWithControl:(const Control*)control;
@property(nonatomic, readonly) const Control* control;
// Called with the pressed state as x for a button or a trigger, and the direction for a stick.
@property(nonatomic, copy) void (^changed)(const Control* control, CGPoint value);
// Called when the finger goes well beyond the edge of a stick, and when it comes back.
@property(nonatomic, copy) void (^pushed)(BOOL beyond);
// Shown as pressed although no finger is on it.
@property(nonatomic) BOOL held;
// The finger moves the control itself.
@property(nonatomic) BOOL moving;
// Called when it was moved.
@property(nonatomic, copy) void (^moved)(PadControl* control);
- (void)press:(UITouch*)touch;
- (void)releaseAll;
@end

@implementation PadControl {
  UIView* _knob;
  BOOL _beyond;
  CGPoint _grip;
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
    [self shade:value.x > 0 || _held];
  }
  if (self.changed) {
    self.changed(_control, value);
  }
}

- (void)shade:(BOOL)pressed {
  self.backgroundColor = [UIColor colorWithWhite:pressed ? 1 : 0 alpha:pressed ? 0.35 : 0.25];
}

- (void)setHeld:(BOOL)held {
  _held = held;
  [self shade:held];
}

- (void)setMoving:(BOOL)moving {
  _moving = moving;
  self.layer.borderWidth = moving ? 2 : 1;
  self.layer.borderColor =
      (moving ? AccentColor() : [UIColor colorWithWhite:1 alpha:0.3]).CGColor;
}

- (void)setBeyond:(BOOL)beyond {
  if (_beyond != beyond) {
    _beyond = beyond;
    if (self.pushed) {
      self.pushed(beyond);
    }
  }
}

- (void)releaseAll {
  [self setBeyond:NO];
  [self send:CGPointZero];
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
  const CGFloat length = std::hypot(x, y);
  [self setBeyond:length > (_beyond ? 1.5 : 1.75)];
  if (length > 1) {
    x /= length;
    y /= length;
  }
  [self send:CGPointMake(x, y)];
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_moving) {
    const CGPoint at = [touches.anyObject locationInView:self.superview];
    _grip = CGPointMake(self.center.x - at.x, self.center.y - at.y);
    return;
  }
  [self press:touches.anyObject];
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_moving) {
    const CGPoint at = [touches.anyObject locationInView:self.superview];
    self.center = CGPointMake(at.x + _grip.x, at.y + _grip.y);
  } else if (_knob) {
    [self press:touches.anyObject];
  }
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_moving) {
    if (self.moved) {
      self.moved(self);
    }
    return;
  }
  [self releaseAll];
}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self touchesEnded:touches withEvent:event];
}
@end

@implementation TouchControls {
  NSMutableArray<PadControl*>* _controls;
  UILabel* _status;
  UILabel* _message;
  UIButton* _gear;
  SDL_JoystickID _pad;
  SDL_Joystick* _joystick;

  // The player's choices.
  int _show;
  BOOL _floating;
  BOOL _sprint;
  BOOL _toggle_aim;
  BOOL _swipes;
  CGPoint _invert;
  CGFloat _look_speed;
  CGFloat _swipe_speed;
  int _gyro;
  CGFloat _gyro_speed;
  UIImpactFeedbackGenerator* _tap;
  PhoneRumble* _rumble;

  // What turns the camera: the stick, a finger on the screen and the phone itself.
  CGPoint _stick_look;
  CGPoint _swipe_look;
  CGPoint _gyro_look;
  BOOL _aiming;
  CMMotionManager* _motion;
  UITouch* _swipe;
  CGPoint _swiped;
  CGPoint _last_swiped;
  CADisplayLink* _swipe_link;
  // The finger the left stick came to.
  UITouch* _floating_touch;
  UIStackView* _layout_bar;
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
      view.moved = ^(PadControl* moved) {
        [weakSelf keepPlace:moved];
      };
      if (control.code == SDL_GAMEPAD_AXIS_LEFTX && control.kind == Kind::kStick) {
        view.pushed = ^(BOOL beyond) {
          [weakSelf push:beyond];
        };
      }
      [_controls addObject:view];
      [self addSubview:view];
    }
    for (NSNotificationName name in
         @[ GCControllerDidConnectNotification, GCControllerDidDisconnectNotification ]) {
      [NSNotificationCenter.defaultCenter addObserver:self
                                             selector:@selector(showOrHide)
                                                 name:name
                                               object:nil];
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

- (void)loadSettings {
  _show = static_cast<int>(Setting(@"show_controls"));
  const CGFloat opacity = Setting(@"opacity");
  const CGFloat size = Setting(@"size");
  for (PadControl* view in _controls) {
    view.alpha = opacity;
    view.transform = CGAffineTransformMakeScale(size, size);
  }
  _floating = Setting(@"floating_stick") != 0;
  _sprint = Setting(@"push_sprint") != 0;
  _swipes = Setting(@"swipe_look") != 0;
  _invert = CGPointMake(Setting(@"invert_x") != 0 ? -1 : 1, Setting(@"invert_y") != 0 ? -1 : 1);
  _look_speed = Setting(@"look_speed");
  _swipe_speed = Setting(@"swipe_speed");
  _gyro_speed = Setting(@"gyro_speed");
  if (const BOOL toggle = Setting(@"toggle_aim") != 0; toggle != _toggle_aim) {
    _toggle_aim = toggle;
    [self aim:NO];
  }
  if (Setting(@"tap_haptics") == 0) {
    _tap = nil;
  } else if (!_tap) {
    _tap = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [_tap prepare];
  }
  if (Setting(@"vibration") != 2) {
    [_rumble setLow:0 high:0];
    _rumble = nil;
  } else if (!_rumble) {
    _rumble = [PhoneRumble new];
  }
  phone_rumble = _rumble;
  [self showOrHide];
  [self setGyro:_show ? static_cast<int>(Setting(@"gyro")) : 0];
}

// By itself, the buttons go when a real controller is there.
- (void)showOrHide {
  if (!NSThread.isMainThread) {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self showOrHide];
    });
    return;
  }
  const BOOL show = _layout_bar || _show == 1 || (_show == 2 && GCController.controllers.count == 0);
  for (PadControl* view in _controls) {
    if (view.hidden == show) {
      if (!show) {
        [view releaseAll];
      }
      view.hidden = !show;
    }
  }
}

- (BOOL)controlsShown {
  return _controls.count && !_controls[0].hidden;
}

- (void)push:(BOOL)beyond {
  if (_joystick && (_sprint || !beyond)) {
    SDL_SetJoystickVirtualButton(_joystick, SDL_GAMEPAD_BUTTON_LEFT_STICK, beyond);
  }
}

// ---- Turning the camera ----

- (void)sendLook {
  if (!_joystick) {
    return;
  }
  const auto axis = [](CGFloat position) {
    return static_cast<Sint16>(std::clamp<CGFloat>(position, -1, 1) * SDL_JOYSTICK_AXIS_MAX);
  };
  const CGFloat x = _stick_look.x * _look_speed + _swipe_look.x + _gyro_look.x;
  const CGFloat y = _stick_look.y * _look_speed + _swipe_look.y + _gyro_look.y;
  SDL_SetJoystickVirtualAxis(_joystick, SDL_GAMEPAD_AXIS_RIGHTX, axis(x * _invert.x));
  SDL_SetJoystickVirtualAxis(_joystick, SDL_GAMEPAD_AXIS_RIGHTY, axis(y * _invert.y));
}

- (void)setGyro:(int)gyro {
  _gyro = gyro;
  if (!gyro) {
    [_motion stopDeviceMotionUpdates];
    _motion = nil;
    _gyro_look = CGPointZero;
    [self sendLook];
    return;
  }
  if (_motion) {
    return;
  }
  _motion = [CMMotionManager new];
  _motion.deviceMotionUpdateInterval = 1.0 / 60;
  __weak TouchControls* weakSelf = self;
  [_motion startDeviceMotionUpdatesToQueue:NSOperationQueue.mainQueue
                               withHandler:^(CMDeviceMotion* motion, NSError*) {
                                 if (motion) {
                                   [weakSelf turnBy:motion.rotationRate];
                                 }
                               }];
}

- (void)turnBy:(CMRotationRate)rate {
  CGPoint look = CGPointZero;
  if (_motion && !_layout_bar && (_gyro == 2 || _aiming)) {
    // The phone's x axis points up when the home side is on the right, and its y axis to the left.
    const CGFloat side =
        self.window.windowScene.interfaceOrientation == UIInterfaceOrientationLandscapeRight ? 1 : -1;
    const CGFloat right = -rate.x * side;
    const CGFloat up = -rate.y * side;
    // A hand at rest trembles a little.
    if (std::hypot(right, up) > 0.035) {
      const CGFloat gain = 0.45 * _gyro_speed;
      look = BeyondMiddle(right * gain, -up * gain);
    }
  }
  if (!CGPointEqualToPoint(look, _gyro_look)) {
    _gyro_look = look;
    [self sendLook];
  }
}

- (void)swipeTick {
  const CGPoint now = _swiped;
  _swiped = CGPointZero;
  const CGFloat gain = 0.045 * _swipe_speed;
  const CGPoint look = BeyondMiddle((now.x + _last_swiped.x) * gain, (now.y + _last_swiped.y) * gain);
  _last_swiped = now;
  if (!CGPointEqualToPoint(look, _swipe_look)) {
    _swipe_look = look;
    [self sendLook];
  }
  if (!_swipe && CGPointEqualToPoint(look, CGPointZero)) {
    [_swipe_link invalidate];
    _swipe_link = nil;
  }
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  for (UITouch* touch in touches) {
    const CGPoint at = [touch locationInView:self];
    if (at.x < CGRectGetMidX(self.bounds)) {
      if (_floating && !_floating_touch) {
        _floating_touch = touch;
        _controls[0].center = at;
        [_controls[0] press:touch];
      }
    } else if (_swipes && !_swipe) {
      _swipe = touch;
      _swiped = _last_swiped = CGPointZero;
      if (!_swipe_link) {
        _swipe_link = [CADisplayLink displayLinkWithTarget:self selector:@selector(swipeTick)];
        _swipe_link.preferredFrameRateRange = CAFrameRateRangeMake(60, 60, 60);
        [_swipe_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
      }
    }
  }
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_floating_touch && [touches containsObject:_floating_touch]) {
    [_controls[0] press:_floating_touch];
  }
  if (_swipe && [touches containsObject:_swipe]) {
    const CGPoint now = [_swipe locationInView:self];
    const CGPoint before = [_swipe previousLocationInView:self];
    _swiped.x += now.x - before.x;
    _swiped.y += now.y - before.y;
  }
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_floating_touch && [touches containsObject:_floating_touch]) {
    _floating_touch = nil;
    [_controls[0] releaseAll];
    [self setNeedsLayout];
  }
  if (_swipe && [touches containsObject:_swipe]) {
    _swipe = nil;
  }
}

- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self touchesEnded:touches withEvent:event];
}

- (void)aim:(BOOL)aim {
  _aiming = aim;
  for (PadControl* view in _controls) {
    if (view.control->kind == Kind::kTrigger &&
        view.control->code == SDL_GAMEPAD_AXIS_LEFT_TRIGGER) {
      view.held = aim && _toggle_aim;
    }
  }
  if (_joystick) {
    SDL_SetJoystickVirtualAxis(_joystick, SDL_GAMEPAD_AXIS_LEFT_TRIGGER,
                               aim ? SDL_JOYSTICK_AXIS_MAX : SDL_JOYSTICK_AXIS_MIN);
  }
}

// ---- Moving the buttons ----

- (void)arrange {
  if (_layout_bar) {
    return;
  }
  const auto button = [self](NSString* title, SEL action) {
    UIButtonConfiguration* look = [UIButtonConfiguration filledButtonConfiguration];
    look.title = title;
    look.baseBackgroundColor = AccentColor();
    look.baseForegroundColor = InkColor();
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    UIButton* made = [UIButton buttonWithConfiguration:look primaryAction:nil];
    [made addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return made;
  };
  _layout_bar = [[UIStackView alloc] initWithArrangedSubviews:@[
    button(@"คืนตำแหน่งเดิม", @selector(forgetPlaces)), button(@"เสร็จ", @selector(arranged))
  ]];
  _layout_bar.spacing = 12;
  [self addSubview:_layout_bar];
  _gear.hidden = YES;
  [self showOrHide];
  for (PadControl* view in _controls) {
    [view releaseAll];
    view.moving = YES;
  }
  [self aim:NO];
  self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
  [self setNeedsLayout];
}

- (void)arranged {
  [_layout_bar removeFromSuperview];
  _layout_bar = nil;
  _gear.hidden = NO;
  self.backgroundColor = nil;
  for (PadControl* view in _controls) {
    view.moving = NO;
  }
  [self showOrHide];
  [self setNeedsLayout];
}

- (void)forgetPlaces {
  [NSUserDefaults.standardUserDefaults removeObjectForKey:@"button_places"];
  [self setNeedsLayout];
}

- (void)keepPlace:(PadControl*)view {
  const CGPoint usual = [self usualPlace:view.control];
  NSMutableDictionary* places =
      [[NSUserDefaults.standardUserDefaults dictionaryForKey:@"button_places"] mutableCopy]
          ?: [NSMutableDictionary dictionary];
  places[[NSString stringWithFormat:@"%td", view.control - kControls]] =
      NSStringFromCGPoint(CGPointMake(view.center.x - usual.x, view.center.y - usual.y));
  [NSUserDefaults.standardUserDefaults setObject:places forKey:@"button_places"];
  [self setNeedsLayout];
}

- (CGPoint)usualPlace:(const Control*)control {
  const CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  return CGPointMake(
      control->x < 0 ? CGRectGetMaxX(area) + control->x : CGRectGetMinX(area) + control->x,
      control->y < 0 ? CGRectGetMaxY(area) + control->y : CGRectGetMinY(area) + control->y);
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
  description.Rumble = RumblePhone;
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
  [NSNotificationCenter.defaultCenter removeObserver:self];
  [_motion stopDeviceMotionUpdates];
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
  const bool pressed = value.x > 0;
  if (control->kind != Kind::kStick && pressed) {
    [_tap impactOccurred];
  }
  switch (control->kind) {
    case Kind::kButton:
      SDL_SetJoystickVirtualButton(_joystick, control->code, value.x > 0);
      break;
    case Kind::kTrigger:
      if (control->code == SDL_GAMEPAD_AXIS_LEFT_TRIGGER) {
        if (!_toggle_aim) {
          [self aim:pressed];
        } else if (pressed) {
          [self aim:!_aiming];
        }
        break;
      }
      SDL_SetJoystickVirtualAxis(_joystick, control->code,
                                 value.x > 0 ? SDL_JOYSTICK_AXIS_MAX : SDL_JOYSTICK_AXIS_MIN);
      break;
    case Kind::kStick:
      if (control->code == SDL_GAMEPAD_AXIS_RIGHTX) {
        _stick_look = value;
        [self sendLook];
        break;
      }
      SDL_SetJoystickVirtualAxis(_joystick, control->code, axis(value.x));
      SDL_SetJoystickVirtualAxis(_joystick, control->code + 1, axis(value.y));
      break;
  }
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  NSDictionary* places = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"button_places"];
  for (PadControl* view in _controls) {
    if (_floating_touch && view == _controls[0]) {
      continue;
    }
    CGPoint at = [self usualPlace:view.control];
    if (NSString* moved = places[[NSString stringWithFormat:@"%td", view.control - kControls]]) {
      const CGPoint by = CGPointFromString(moved);
      const CGFloat margin = 16;
      at.x = std::clamp<CGFloat>(at.x + by.x, margin, self.bounds.size.width - margin);
      at.y = std::clamp<CGFloat>(at.y + by.y, margin, self.bounds.size.height - margin);
    }
    view.center = at;
  }
  if (_layout_bar) {
    const CGSize size = [_layout_bar systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    _layout_bar.frame = CGRectMake(CGRectGetMidX(area) - size.width / 2,
                                   CGRectGetMidY(area) - size.height / 2, size.width, size.height);
  }
  _status.frame = CGRectMake(CGRectGetMidX(area) - 200, CGRectGetMinY(area), 360, 36);
  _gear.frame = CGRectMake(CGRectGetMidX(area) + 166, CGRectGetMinY(area) + 2, 36, 36);
  _message.frame = CGRectInset(area, area.size.width * 0.26, area.size.height * 0.26);
}

// Touches outside a control go to the window below, unless they move the stick or the camera.
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
  UIView* view = [super hitTest:point withEvent:event];
  if (view != self || _layout_bar) {
    return view;
  }
  const BOOL left = point.x < CGRectGetMidX(self.bounds);
  return self.controlsShown && point.y > 50 && (left ? _floating : _swipes) ? view : nil;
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
