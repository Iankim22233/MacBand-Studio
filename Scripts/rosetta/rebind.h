#ifndef MB_REBIND_H
#define MB_REBIND_H
#ifdef __cplusplus
extern "C" {
#endif
/// Old plugins ask the retired ColorSync Manager for the system profile and pass the (uninitialised) result to
/// CGColorSpaceCreateWithPlatformColorSpace, which crashes on a modern macOS. After this is called, every plugin image loaded
/// from then on (and any already loaded outside the system folders) gets sRGB from that call instead.
void MBInstallLegacyColorSpaceFix(void);
#ifdef __cplusplus
}
#endif
#endif
