#pragma once

#import <UIKit/UIKit.h>

// The player's choices, kept between runs.
struct PlayerSettings {
  bool vulkan;               // draw with Vulkan although the app has the Metal driver
  bool background_shaders;   // compile new shaders while the game goes on
  bool old_sync;             // the command thread waits for the GPU at every poll, as before
  bool early_signals;        // tell the game about finished work before the GPU is done with it
  bool fill;                 // stretch the picture over the whole screen
  bool show_status;
  bool show_controls;
  float opacity;
  float size;
  float volume;
};
PlayerSettings LoadPlayerSettings();

// The list of settings over the game.
@interface SettingsPanel : UIView
// Called when a choice that works at once has changed.
@property(nonatomic, copy) void (^changed)(void);
@property(nonatomic, copy) void (^closed)(void);
// The folder with the logs, for the button that shares the newest one.
@property(nonatomic, copy) NSString* logFolder;
- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal;
@end
