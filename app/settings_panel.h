#pragma once

#import <UIKit/UIKit.h>

#import "theme.h"

// A choice of the player by its key, kept between runs. The keys and what they do are in kRows.
float Setting(NSString* key);

// All the choices, on pages. The bar to turn them has to be put somewhere above.
@interface SettingsList : UIStackView
@property(nonatomic, readonly) UIControl* pageBar;
// Called after a choice; restart says that it works only from the next start of the game.
@property(nonatomic, copy) void (^chosen)(BOOL restart);
// Called after another page is shown.
@property(nonatomic, copy) void (^turned)(void);
// Called for a button the list can't answer itself.
@property(nonatomic, copy) void (^asked)(NSString* key);
// The rows that say they need a restart are marked unless the game has not started yet.
- (instancetype)initWithMetal:(BOOL)metal inGame:(BOOL)inGame;
- (void)showPage:(NSInteger)page;
// Shows the saved values again.
- (void)reload;
@end

// Sets of picture choices, by index.
NSArray<NSString*>* PresetNames();
void ApplyPreset(NSInteger index);
// The one the saved choices are equal to, or NSNotFound.
NSInteger CurrentPreset();
void ResetPlayerSettings();

// Shares a copy of the newest log, or a zip of the saved games, of the app's folder. False when
// there is none.
BOOL ShareNewestLog(NSString* documents, UIView* from);
BOOL ShareSaves(NSString* documents, UIView* from);

// The settings over the game.
@interface SettingsPanel : UIView
// Called when a choice that works at once has changed.
@property(nonatomic, copy) void (^changed)(void);
// Called when the player wants to move the buttons, after the panel has gone.
@property(nonatomic, copy) void (^arrange)(void);
- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal;
- (void)showPage:(NSInteger)page;
@end
