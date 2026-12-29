#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// AVAudioEngine raises an exception when the sound setup changes at the wrong moment, and Swift can't catch those: the app would close. This returns its text instead.
FOUNDATION_EXPORT NSString *_Nullable guarded(void (NS_NOESCAPE ^block)(void));
NS_ASSUME_NONNULL_END
