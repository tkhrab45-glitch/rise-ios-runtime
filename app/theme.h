#pragma once

#import <UIKit/UIKit.h>

// The colors of the pages: ice and deep blue.
UIColor* AccentColor();
// Text on the accent color.
UIColor* InkColor();

// The picture of the game: cover.png or cover.jpg of the app's folder in the Files app, or the one
// a private copy of the app comes with, or a drawing of a mountain.
UIImage* CoverImage();

// A wall behind the settings, made from the cover: far out of focus and darkened.
@interface Backdrop : UIView
- (instancetype)initWithShade:(CGFloat)shade;
@end
