#pragma once

#import <UIKit/UIKit.h>

// The page before the game. Returns when the player starts the game. The window stays, with a
// text that the game is loading, until the caller hides it.
UIWindow* RunLauncher(BOOL metal, NSString* documents);

// The page alone. Play calls started.
UIViewController* MakeLauncher(BOOL metal, NSString* documents, void (^started)(void));
