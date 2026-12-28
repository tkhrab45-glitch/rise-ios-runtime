#import "theme.h"

#import <CoreImage/CoreImage.h>

#include <initializer_list>

namespace {

UIColor* Color(int rgb, CGFloat alpha) {
  return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                         green:((rgb >> 8) & 255) / 255.0
                          blue:(rgb & 255) / 255.0
                         alpha:alpha];
}

// A mountain in the ice.
UIImage* DrawCover(CGFloat side) {
  UIGraphicsImageRenderer* renderer =
      [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext* context) {
    CGContextRef draw = context.CGContext;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray* sky = @[
      (id)Color(0x4A9CC4, 1).CGColor, (id)Color(0x9AD3E8, 1).CGColor, (id)Color(0xE4F5FA, 1).CGColor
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
    shape({{-0.1, 1}, {0.2, 0.52}, {0.42, 0.8}, {0.5, 1}}, Color(0x4A86AB, 1));
    shape({{0.12, 1}, {0.56, 0.24}, {1.1, 1}}, Color(0x1F557C, 1));
    shape({{0.56, 0.24}, {0.40, 0.515}, {0.48, 0.47}, {0.54, 0.56}, {0.62, 0.46}, {0.72, 0.54}},
          Color(0xF2FAFD, 1));
  }];
}

UIImage* Blurred(UIImage* image) {
  CIImage* input = [[CIImage alloc] initWithImage:image];
  if (!input) {
    return nil;
  }
  const CGRect extent = input.extent;
  CIImage* output = [[input imageByClampingToExtent]
      imageByApplyingGaussianBlurWithSigma:extent.size.width * 0.07];
  CGImageRef made = [[CIContext context] createCGImage:output fromRect:extent];
  UIImage* result = made ? [UIImage imageWithCGImage:made] : nil;
  CGImageRelease(made);
  return result;
}

}  // namespace

UIColor* AccentColor() {
  return Color(0x9FDDF3, 1);
}

UIColor* InkColor() {
  return Color(0x06182B, 1);
}

UIImage* CoverImage() {
  static UIImage* cover;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSString* documents =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    for (NSString* folder in @[ documents, NSBundle.mainBundle.bundlePath ]) {
      for (NSString* name in @[ @"cover.png", @"cover.jpg", @"cover.jpeg" ]) {
        cover = cover ?: [UIImage imageWithContentsOfFile:[folder stringByAppendingPathComponent:name]];
      }
    }
    cover = cover ?: DrawCover(256);
  });
  return cover;
}

@implementation Backdrop {
  UIImageView* _picture;
  CAGradientLayer* _shade;
}

- (instancetype)initWithShade:(CGFloat)shade {
  if ((self = [super initWithFrame:CGRectZero])) {
    static UIImage* blurred;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      blurred = Blurred(CoverImage());
    });
    self.backgroundColor = Color(0x0E3350, 1);
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    _picture = [[UIImageView alloc] initWithImage:blurred];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    [self addSubview:_picture];
    _shade = [CAGradientLayer layer];
    _shade.colors = @[
      (id)Color(0x0B3A5C, shade).CGColor, (id)Color(0x07253F, MIN(1, shade + 0.12)).CGColor,
      (id)Color(0x041524, MIN(1, shade + 0.2)).CGColor
    ];
    _shade.startPoint = CGPointMake(0.1, 0);
    _shade.endPoint = CGPointMake(0.9, 1);
    [self.layer addSublayer:_shade];
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  _picture.frame = self.bounds;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _shade.frame = self.bounds;
  [CATransaction commit];
}
@end
