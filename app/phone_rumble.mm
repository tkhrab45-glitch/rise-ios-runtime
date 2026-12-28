#import "phone_rumble.h"

#import <CoreHaptics/CoreHaptics.h>

#include <algorithm>

@implementation PhoneRumble {
  CHHapticEngine* _engine;
  id<CHHapticAdvancedPatternPlayer> _player;
  BOOL _playing;
}

- (BOOL)prepare {
  if (_player) {
    return YES;
  }
  if (!CHHapticEngine.capabilitiesForHardware.supportsHaptics) {
    return NO;
  }
  _engine = [[CHHapticEngine alloc] initAndReturnError:nil];
  _engine.playsHapticsOnly = YES;
  __weak PhoneRumble* weakSelf = self;
  const auto forget = ^{
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf forget];
    });
  };
  _engine.resetHandler = forget;
  _engine.stoppedHandler = ^(CHHapticEngineStoppedReason) {
    forget();
  };
  CHHapticEvent* event = [[CHHapticEvent alloc]
      initWithEventType:CHHapticEventTypeHapticContinuous
             parameters:@[
               [[CHHapticEventParameter alloc]
                   initWithParameterID:CHHapticEventParameterIDHapticIntensity
                                 value:1],
               [[CHHapticEventParameter alloc]
                   initWithParameterID:CHHapticEventParameterIDHapticSharpness
                                 value:0.3f],
             ]
           relativeTime:0
               duration:20];
  CHHapticPattern* pattern = [[CHHapticPattern alloc] initWithEvents:@[ event ]
                                                          parameters:@[]
                                                               error:nil];
  if (!pattern || ![_engine startAndReturnError:nil]) {
    return NO;
  }
  _player = [_engine createAdvancedPlayerWithPattern:pattern error:nil];
  _player.loopEnabled = YES;
  return _player != nil;
}

- (void)forget {
  _player = nil;
  _engine = nil;
  _playing = NO;
}

- (void)setLow:(float)low high:(float)high {
  const float strength = std::clamp(std::max(low, high * 0.8f), 0.0f, 1.0f);
  if (strength < 0.02f) {
    if (_playing) {
      _playing = NO;
      [_player stopAtTime:CHHapticTimeImmediate error:nil];
    }
    return;
  }
  if (![self prepare]) {
    return;
  }
  [_player sendParameters:@[
    [[CHHapticDynamicParameter alloc]
        initWithParameterID:CHHapticDynamicParameterIDHapticIntensityControl
                      value:strength
               relativeTime:0],
    [[CHHapticDynamicParameter alloc]
        initWithParameterID:CHHapticDynamicParameterIDHapticSharpnessControl
                      value:std::clamp(high - low, -0.3f, 0.6f)
               relativeTime:0],
  ]
                   atTime:CHHapticTimeImmediate
                    error:nil];
  if (!_playing) {
    _playing = [_player startAtTime:CHHapticTimeImmediate error:nil];
  }
}
@end
