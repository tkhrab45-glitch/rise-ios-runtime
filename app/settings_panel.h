#pragma once

#import <UIKit/UIKit.h>

// The player's choices, kept between runs.
struct PlayerSettings {
  bool vulkan;              // draw with Vulkan although the app has the Metal driver
  bool precise_pixels;      // work out what pixels get from the corners of triangles in the shader
  int scene_height;     // the size the game draws its scenes at, 720 for its own
  bool background_shaders;  // compile new shaders while the game goes on
  int sync;                 // 0 no wait within a frame, 1 wait at every poll, 2 wait once a frame
  bool fill;                // stretch the picture over the whole screen
  bool show_status;
  bool show_controls;
  bool show_launcher;
  float opacity;
  float size;
  float volume;
  int frame_limit;     // frames a second, 0 for the game's own rate
  int output_height;   // rows of the picture sent to the screen, 0 for all the screen has
  int scaler;          // 0 none, 1 CAS, 2 FSR, 3 MetalFX
  int antialiasing;    // 0 none, 1 FXAA, 2 FXAA extreme
  int anisotropic;     // -1 as the game asks, 0 off, 3 4x, 4 8x, 5 16x
  float picture_size;  // of the screen, 1 for all of it
};
PlayerSettings LoadPlayerSettings();

UIColor* AccentColor();

// All the choices, one under the other.
@interface SettingsList : UIStackView
// Called after a choice; restart says that it works only from the next start of the game.
@property(nonatomic, copy) void (^chosen)(BOOL restart);
// The rows that say they need a restart are marked unless the game has not started yet.
- (instancetype)initWithMetal:(BOOL)metal inGame:(BOOL)inGame;
// Shows the saved values again.
- (void)reload;
@end

// Sets of picture choices, by index.
NSArray<NSString*>* PresetNames();
void ApplyPreset(NSInteger index);
// The one the saved choices are equal to, or NSNotFound.
NSInteger CurrentPreset();
void ResetPlayerSettings();

// Shares a copy of the newest file in the folder. False when there is none.
BOOL ShareNewestLog(NSString* folder, UIView* from);

// The list of settings over the game.
@interface SettingsPanel : UIView
// Called when a choice that works at once has changed.
@property(nonatomic, copy) void (^changed)(void);
// The folder with the logs, for the button that shares the newest one.
@property(nonatomic, copy) NSString* logFolder;
- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal;
@end
