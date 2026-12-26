#pragma once

#import <UIKit/UIKit.h>

// Touch buttons and sticks over the game, sent to the runtime as an SDL virtual gamepad.
@interface TouchControls : UIView
// The line of text at the top: frame rate, memory and heat.
@property(nonatomic, copy) NSString* status;
// A longer text in the middle of the screen, nil to hide it.
@property(nonatomic, copy) NSString* message;
@end
