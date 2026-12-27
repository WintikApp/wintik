// Loaded into every Windows program (DYLD_INSERT_LIBRARIES, see Shims.swift) while the
// microphone is off. A game that opens the microphone, for voice chat or just to see if there
// is one, is told at once that it can't. Otherwise Wine would ask macOS on the game's own
// thread and wait: the question can hide behind a full-screen game, which looks like a hang.
// Playing sound goes through the same function and is left alone.
#include <AudioToolbox/AudioToolbox.h>

static OSStatus setProperty(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope,
                            AudioUnitElement element, const void *data, UInt32 size) {
    if (property == kAudioOutputUnitProperty_EnableIO && scope == kAudioUnitScope_Input
        && size == sizeof(UInt32) && *(const UInt32 *)data != 0)
        return kAudioUnitErr_Unauthorized;
    return AudioUnitSetProperty(unit, property, scope, element, data, size);
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *new, *old; } swap = {
    (const void *)setProperty, (const void *)AudioUnitSetProperty,
};
