#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>

NS_ASSUME_NONNULL_BEGIN

/// The playhead's tempo and position travel to a plugin running in Rosetta's helper as a private SysEx message
/// (macOS only carries standard properties and MIDI across to a remote Audio Unit).
/// Builds `F0 7D "MBT bpm beat playing" F7`.
#ifdef __cplusplus
extern "C" {
#endif
NSData *MBVST3MakeTransportMessage(double bpm, double beat, BOOL playing);
/// Reads such a message; NO if `bytes` is anything else.
BOOL MBVST3ParseTransportMessage(const uint8_t *_Nullable bytes, uint32_t length, double *_Nullable bpm, double *_Nullable beat, BOOL *_Nullable playing);
#ifdef __cplusplus
}
#endif

/// An AUAudioUnit that hosts a VST3 plugin, so VST3 instruments and effects plug into
/// AVAudioEngine exactly like Audio Units.
@interface MBVST3AudioUnit : AUAudioUnit

/// Register a VST3 class so `AVAudioUnit.instantiate` can create it via `subtype`.
+ (BOOL)registerPluginAtPath:(NSString *)path
                     classID:(NSString *)classID
                        name:(NSString *)name
                  instrument:(BOOL)isInstrument
                     subtype:(UInt32)subtype;

/// The plugin named in the Info.plist of the wrapper component this code is running inside, if any.
+ (nullable NSDictionary *)wrapperInfoForDescription:(AudioComponentDescription)desc;
/// The raw Info.plist record of one wrapper entry (a VST3's path and class, or the Audio Unit it stands in for).
+ (nullable NSDictionary *)wrapperRecordForSubtype:(UInt32)subtype;
/// The Rosetta wrapper component's bundle (found by its identifier), when running inside it.
+ (nullable NSBundle *)wrapperBundle;

/// The unit whose initializer finished most recently (used by the Rosetta shell to reach the unit its inner AudioUnit created).
+ (nullable MBVST3AudioUnit *)lastCreated;

/// Lists the audio classes in a .vst3 bundle: [{name, vendor, classID, instrument}].
+ (NSArray<NSDictionary *> *)scanBundleAtPath:(NSString *)path;

/// Transport info the plugin sees in its process context.
- (void)setHostTempo:(double)bpm beat:(double)beat playing:(BOOL)playing;

@end

NS_ASSUME_NONNULL_END
