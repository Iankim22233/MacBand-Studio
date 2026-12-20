// The entry point of a Rosetta wrapper component (an Intel build; see build-rosetta-wrapper.sh).
//
// macOS hosts an Intel-only Audio Unit in its own x86_64 helper process and shows its editor remotely, but it only
// knows how to open the classic C-style Audio Unit entry point. This file provides that entry point and forwards every
// call to an inner AudioUnit built from MBVST3AudioUnit, the same VST3 host the app uses in-process. The plugin to load
// is named in the wrapper's Info.plist (MBVST3Path / MBVST3ClassID).
#import <AudioToolbox/AudioToolbox.h>
#import <AudioUnit/AudioUnit.h>
#import <AudioToolbox/AUCocoaUIView.h>
#import <AppKit/AppKit.h>
#import <CoreAudioKit/CoreAudioKit.h>
#include <mutex>
#include <os/log.h>
#include <vector>
#include <map>
#import "MBVST3.h"
#include "rebind.h"
#include <atomic>
#include <cmath>

namespace {

struct Listener { AudioUnitPropertyListenerProc proc; void *userData; AudioUnit outer; };

struct Wrap {
    AudioComponentPlugInInterface iface;      // must stay first
    AudioComponentInstance outer = nullptr;
    AudioComponentInstance inner = nullptr;
    std::vector<Listener *> listeners;
    void *unit = nullptr;                    // the inner MBVST3AudioUnit (retained)
    UInt32 subtype = 0;
    bool standsInForAU = false;              // the inner unit is an old Audio Unit run with the colour-space fix, not the VST3 host
    std::atomic<double> bpm{120}, beat{0};   // the app's transport (private SysEx message), answered to an old Audio Unit's host callbacks
    std::atomic<bool> playing{false};
};

// The host callbacks an Audio Unit uses to read the tempo and position: it asks, we answer from the last message the app sent.
OSStatus cbBeatAndTempo(void *u, Float64 *outBeat, Float64 *outTempo) {
    Wrap *w = (Wrap *)u;
    static std::atomic<bool> logged{false};
    if (!logged.exchange(true)) os_log(OS_LOG_DEFAULT, "MBVST3: an old Audio Unit asked for the tempo (%.2f bpm)", (double)w->bpm);
    if (outBeat) *outBeat = w->beat; if (outTempo) *outTempo = w->bpm;
    return noErr;
}
OSStatus cbMusicalTime(void *u, UInt32 *outDelta, Float32 *outNum, UInt32 *outDen, Float64 *outDownbeat) {
    Wrap *w = (Wrap *)u;
    double beat = w->beat;
    if (outDelta) *outDelta = 0;
    if (outNum) *outNum = 4; if (outDen) *outDen = 4;
    if (outDownbeat) *outDownbeat = floor(beat / 4.0) * 4.0;
    return noErr;
}
OSStatus cbTransportState(void *u, Boolean *outPlaying, Boolean *outChanged, Float64 *outSample, Boolean *outCycling, Float64 *outCycleStart, Float64 *outCycleEnd) {
    Wrap *w = (Wrap *)u;
    if (outPlaying) *outPlaying = w->playing;
    if (outChanged) *outChanged = false;
    if (outSample) *outSample = w->beat * 60.0 / w->bpm * 48000.0;
    if (outCycling) *outCycling = false; if (outCycleStart) *outCycleStart = 0; if (outCycleEnd) *outCycleEnd = 0;
    return noErr;
}

std::mutex gLock;
std::mutex gOpenLock;                       // creating an inner unit and picking it up must not interleave with another
std::map<void *, Wrap *> gWraps;              // outer instance -> wrapper, so the editor factory can find its unit
NSMutableDictionary<NSValue *, NSViewController *> *gControllers;

inline Wrap *W(void *self) { return (Wrap *)self; }

AudioComponentDescription innerDescription(const AudioComponentDescription &outer) {
    AudioComponentDescription d = outer;
    d.componentManufacturer = 'MBin';
    d.componentFlags = 0; d.componentFlagsMask = 0;
    return d;
}

OSStatus Open(void *self, AudioComponentInstance instance) {
    Wrap *w = W(self);
    w->outer = instance;
    AudioComponentDescription outerDesc;
    AudioComponentGetDescription(AudioComponentInstanceGetComponent(instance), &outerDesc);
    w->subtype = outerDesc.componentSubType;
    static std::mutex once;
    static std::vector<UInt32> registered;
    // An entry that stands in for an old Audio Unit: run the real one in this (Intel) process, with the colour-space fix in place.
    NSDictionary *record = [MBVST3AudioUnit wrapperRecordForSubtype:outerDesc.componentSubType];
    if ([record[@"kind"] isEqualToString:@"au"]) {
        MBInstallLegacyColorSpaceFix();
        AudioComponentDescription real = {(OSType)[record[@"auType"] unsignedIntValue], (OSType)[record[@"auSubtype"] unsignedIntValue],
                                          (OSType)[record[@"auManufacturer"] unsignedIntValue], 0, 0};
        AudioComponent realComp = AudioComponentFindNext(nullptr, &real);
        if (!realComp) { os_log(OS_LOG_DEFAULT, "MBVST3: the old Audio Unit was not found"); return kAudioUnitErr_InvalidProperty; }
        OSStatus e = AudioComponentInstanceNew(realComp, &w->inner);
        os_log(OS_LOG_DEFAULT, "MBVST3: opened the old Audio Unit -> %d", (int)e);
        if (e != noErr) return e;
        w->standsInForAU = true;
        HostCallbackInfo hc = {};
        hc.hostUserData = w; hc.beatAndTempoProc = cbBeatAndTempo; hc.musicalTimeLocationProc = cbMusicalTime; hc.transportStateProc = cbTransportState;
        AudioUnitSetProperty(w->inner, kAudioUnitProperty_HostCallbacks, kAudioUnitScope_Global, 0, &hc, sizeof(hc));
        { std::lock_guard<std::mutex> g(gLock); gWraps[(void *)instance] = w; }
        return noErr;
    }
    AudioComponentDescription d = innerDescription(outerDesc);
    {
        std::lock_guard<std::mutex> g(once);
        bool done = false;
        for (UInt32 s : registered) if (s == d.componentSubType) done = true;
        if (!done) {
            [AUAudioUnit registerSubclass:[MBVST3AudioUnit class] asComponentDescription:d name:@"MacBand VST3 (inner)" version:1];
            registered.push_back(d.componentSubType);
        }
    }
    AudioComponent comp = AudioComponentFindNext(nullptr, &d);
    if (!comp) return kAudioUnitErr_InvalidProperty;
    OSStatus err;
    {
        std::lock_guard<std::mutex> g(gOpenLock);
        err = AudioComponentInstanceNew(comp, &w->inner);
        if (err != noErr) return err;
        w->unit = (void *)CFBridgingRetain([MBVST3AudioUnit lastCreated]);
    }
    if (!w->unit) os_log(OS_LOG_DEFAULT, "MBVST3: the inner unit was not found");
    { std::lock_guard<std::mutex> g(gLock); gWraps[(void *)instance] = w; }
    return noErr;
}

OSStatus Close(void *self) {
    Wrap *w = W(self);
    { std::lock_guard<std::mutex> g(gLock); gWraps.erase((void *)w->outer); }
    if (w->inner) AudioComponentInstanceDispose(w->inner);
    if (w->unit) CFBridgingRelease(w->unit);
    for (Listener *l : w->listeners) delete l;
    delete w;
    return noErr;
}

// MARK: forwarded calls

OSStatus fInitialize(void *self) { return AudioUnitInitialize(W(self)->inner); }
OSStatus fUninitialize(void *self) { return AudioUnitUninitialize(W(self)->inner); }

OSStatus fGetPropertyInfo(void *self, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement e, UInt32 *size, Boolean *writable) {
    if (p == kAudioUnitProperty_CocoaUI && !W(self)->standsInForAU) {
        if (size) *size = sizeof(AudioUnitCocoaViewInfo);
        if (writable) *writable = false;
        return noErr;
    }
    UInt32 sz = 0; Boolean wr = false;
    OSStatus err = AudioUnitGetPropertyInfo(W(self)->inner, p, s, e, &sz, &wr);
    if (size) *size = sz;
    if (writable) *writable = wr;
    return err;
}

OSStatus fGetProperty(void *self, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement e, void *data, UInt32 *size) {
    if (p == kAudioUnitProperty_CocoaUI && !W(self)->standsInForAU) {
        if (!data || !size || *size < sizeof(AudioUnitCocoaViewInfo)) return kAudioUnitErr_InvalidPropertyValue;
        NSBundle *b = [MBVST3AudioUnit wrapperBundle] ?: [NSBundle bundleForClass:[MBVST3AudioUnit class]];
        AudioUnitCocoaViewInfo info;
        info.mCocoaAUViewBundleLocation = (CFURLRef)CFBridgingRetain(b.bundleURL);
        info.mCocoaAUViewClass[0] = (CFStringRef)CFBridgingRetain(@"MBVST3RosettaView");
        memcpy(data, &info, sizeof(info));
        *size = sizeof(info);
        return noErr;
    }
    return AudioUnitGetProperty(W(self)->inner, p, s, e, data, size);
}

OSStatus fSetProperty(void *self, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement e, const void *data, UInt32 size) {
    // the host's own callbacks would call back into the app for every render; an old Audio Unit keeps the ones answered here
    if (p == kAudioUnitProperty_HostCallbacks && W(self)->standsInForAU) { return noErr; }
    return AudioUnitSetProperty(W(self)->inner, p, s, e, data, size);
}

void listenerTrampoline(void *refCon, AudioUnit, AudioUnitPropertyID p, AudioUnitScope s, AudioUnitElement e) {
    Listener *l = (Listener *)refCon;
    l->proc(l->userData, l->outer, p, s, e);
}

OSStatus fAddPropertyListener(void *self, AudioUnitPropertyID p, AudioUnitPropertyListenerProc proc, void *userData) {
    Wrap *w = W(self);
    Listener *l = new Listener{proc, userData, w->outer};
    w->listeners.push_back(l);
    return AudioUnitAddPropertyListener(w->inner, p, listenerTrampoline, l);
}

OSStatus fRemovePropertyListener(void *self, AudioUnitPropertyID p, AudioUnitPropertyListenerProc proc, void *userData) {
    Wrap *w = W(self);
    for (Listener *l : w->listeners)
        if (l->proc == proc && (userData == nullptr || l->userData == userData)) AudioUnitRemovePropertyListenerWithUserData(w->inner, p, listenerTrampoline, l);
    return noErr;
}
OSStatus fRemovePropertyListenerPlain(void *self, AudioUnitPropertyID p, AudioUnitPropertyListenerProc proc) { return fRemovePropertyListener(self, p, proc, nullptr); }

OSStatus fAddRenderNotify(void *self, AURenderCallback proc, void *refCon) { return AudioUnitAddRenderNotify(W(self)->inner, proc, refCon); }
OSStatus fRemoveRenderNotify(void *self, AURenderCallback proc, void *refCon) { return AudioUnitRemoveRenderNotify(W(self)->inner, proc, refCon); }

OSStatus fGetParameter(void *self, AudioUnitParameterID p, AudioUnitScope s, AudioUnitElement e, AudioUnitParameterValue *v) { return AudioUnitGetParameter(W(self)->inner, p, s, e, v); }
OSStatus fSetParameter(void *self, AudioUnitParameterID p, AudioUnitScope s, AudioUnitElement e, AudioUnitParameterValue v, UInt32 off) { return AudioUnitSetParameter(W(self)->inner, p, s, e, v, off); }
OSStatus fScheduleParameters(void *self, const AudioUnitParameterEvent *ev, UInt32 n) { return AudioUnitScheduleParameters(W(self)->inner, ev, n); }

OSStatus fRender(void *self, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts, UInt32 bus, UInt32 frames, AudioBufferList *io) {
    return AudioUnitRender(W(self)->inner, flags, ts, bus, frames, io);
}
OSStatus fReset(void *self, AudioUnitScope s, AudioUnitElement e) { return AudioUnitReset(W(self)->inner, s, e); }

OSStatus fMIDIEvent(void *self, UInt32 status, UInt32 d1, UInt32 d2, UInt32 off) { return MusicDeviceMIDIEvent(W(self)->inner, status, d1, d2, off); }
OSStatus fSysEx(void *self, const UInt8 *data, UInt32 n) {
    // the app's tempo/position message is for the host, not the plugin
    double bpm = 0, beat = 0; BOOL playing = NO;
    if (MBVST3ParseTransportMessage(data, n, &bpm, &beat, &playing)) {
        Wrap *w = W(self);
        if (w->unit) [(__bridge MBVST3AudioUnit *)w->unit setHostTempo:bpm beat:beat playing:playing];
        if (w->standsInForAU) { w->bpm = bpm > 0 ? bpm : 120; w->beat = beat; w->playing = playing; }
        os_log(OS_LOG_DEFAULT, "MBVST3 transport %{public}.2f bpm, beat %{public}.3f, playing %d", bpm, beat, playing);
        return noErr;
    }
    return MusicDeviceSysEx(W(self)->inner, data, n);
}
OSStatus fStartNote(void *self, MusicDeviceInstrumentID inst, MusicDeviceGroupID group, NoteInstanceID *noteID, UInt32 off, const MusicDeviceNoteParams *params) {
    return MusicDeviceStartNote(W(self)->inner, inst, group, noteID, off, params);
}
OSStatus fStopNote(void *self, MusicDeviceGroupID group, NoteInstanceID noteID, UInt32 off) { return MusicDeviceStopNote(W(self)->inner, group, noteID, off); }

AudioComponentMethod Lookup(SInt16 selector) {
    switch (selector) {
    case kAudioUnitInitializeSelect: return (AudioComponentMethod)fInitialize;
    case kAudioUnitUninitializeSelect: return (AudioComponentMethod)fUninitialize;
    case kAudioUnitGetPropertyInfoSelect: return (AudioComponentMethod)fGetPropertyInfo;
    case kAudioUnitGetPropertySelect: return (AudioComponentMethod)fGetProperty;
    case kAudioUnitSetPropertySelect: return (AudioComponentMethod)fSetProperty;
    case kAudioUnitAddPropertyListenerSelect: return (AudioComponentMethod)fAddPropertyListener;
    case kAudioUnitRemovePropertyListenerSelect: return (AudioComponentMethod)fRemovePropertyListenerPlain;
    case kAudioUnitRemovePropertyListenerWithUserDataSelect: return (AudioComponentMethod)fRemovePropertyListener;
    case kAudioUnitAddRenderNotifySelect: return (AudioComponentMethod)fAddRenderNotify;
    case kAudioUnitRemoveRenderNotifySelect: return (AudioComponentMethod)fRemoveRenderNotify;
    case kAudioUnitGetParameterSelect: return (AudioComponentMethod)fGetParameter;
    case kAudioUnitSetParameterSelect: return (AudioComponentMethod)fSetParameter;
    case kAudioUnitScheduleParametersSelect: return (AudioComponentMethod)fScheduleParameters;
    case kAudioUnitRenderSelect: return (AudioComponentMethod)fRender;
    case kAudioUnitResetSelect: return (AudioComponentMethod)fReset;
    case kMusicDeviceMIDIEventSelect: return (AudioComponentMethod)fMIDIEvent;
    case kMusicDeviceSysExSelect: return (AudioComponentMethod)fSysEx;
    case kMusicDeviceStartNoteSelect: return (AudioComponentMethod)fStartNote;
    case kMusicDeviceStopNoteSelect: return (AudioComponentMethod)fStopNote;
    default: return nullptr;
    }
}

} // namespace

extern "C" __attribute__((visibility("default"))) void *MBVST3AUFactory(const AudioComponentDescription *) {
    Wrap *w = new Wrap();
    w->iface.Open = Open;
    w->iface.Close = Close;
    w->iface.Lookup = Lookup;
    w->iface.reserved = nullptr;
    return w;
}

// MARK: - Editor

/// Named by the CocoaUI property above: hands back the VST3 editor's view for the wrapper's unit.
@interface MBVST3RosettaView : NSObject <AUCocoaUIBase>
@end

@implementation MBVST3RosettaView
- (unsigned)interfaceVersion { return 0; }
- (NSView *)uiViewForAudioUnit:(AudioUnit)au withSize:(NSSize)preferredSize {
    MBVST3AudioUnit *unit = nil;
    { std::lock_guard<std::mutex> g(gLock); auto it = gWraps.find((void *)au); if (it != gWraps.end() && it->second->unit) unit = (__bridge MBVST3AudioUnit *)it->second->unit; }
    if (!unit) { os_log(OS_LOG_DEFAULT, "MBVST3 editor: unit not found by instance, using the newest"); unit = [MBVST3AudioUnit lastCreated]; }
    if (!unit) { os_log(OS_LOG_DEFAULT, "MBVST3 editor: no unit"); return nil; }
    __block NSViewController *controller = nil;
    __block BOOL done = NO;
    [unit requestViewControllerWithCompletionHandler:^(NSViewController *vc) { controller = vc; done = YES; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && [limit timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    if (!controller) { os_log(OS_LOG_DEFAULT, "MBVST3 editor: the plugin gave no editor"); return nil; }
    os_log(OS_LOG_DEFAULT, "MBVST3 editor: %{public}.0f x %{public}.0f", controller.view.frame.size.width, controller.view.frame.size.height);
    if (!gControllers) gControllers = [NSMutableDictionary new];
    gControllers[[NSValue valueWithPointer:au]] = controller;       // keeps the editor alive with its view
    return controller.view;
}
@end
