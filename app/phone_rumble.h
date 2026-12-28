#pragma once

#import <Foundation/Foundation.h>

// The vibration of a controller, felt in the phone. For the main thread.
@interface PhoneRumble : NSObject
// The strength of the two motors, 0 to 1.
- (void)setLow:(float)low high:(float)high;
@end
