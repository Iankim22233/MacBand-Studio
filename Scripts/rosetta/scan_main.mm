// x86_64 scanner: prints the audio classes of a VST3 bundle as JSON (the Rosetta twin of `MacBandStudio --scan-vst3`).
#import <Foundation/Foundation.h>
#import "MBVST3.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2) return 2;
        NSArray *items = [MBVST3AudioUnit scanBundleAtPath:[NSString stringWithUTF8String:argv[1]]];
        NSData *d = [NSJSONSerialization dataWithJSONObject:items options:0 error:nil];
        fwrite(d.bytes, 1, d.length, stdout);
    }
    return 0;
}
