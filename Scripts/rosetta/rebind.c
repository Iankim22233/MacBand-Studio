// Swaps one imported function in plugin images (the same technique as Facebook's fishhook): the plugin's own symbol
// pointer for CGColorSpaceCreateWithPlatformColorSpace is pointed at a function that returns sRGB.
#include "rebind.h"
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <string.h>

static CGColorSpaceRef srgbInstead(void *ignoredProfile) {
    (void)ignoredProfile;
    return CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
}

static void rebindSymbol(const struct mach_header_64 *mh, intptr_t slide, const char *symname, void *replacement) {
    const struct load_command *lc = (const struct load_command *)(mh + 1);
    const struct symtab_command *st = NULL;
    const struct dysymtab_command *dst = NULL;
    const struct segment_command_64 *linkedit = NULL;
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_SYMTAB) st = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dst = (const struct dysymtab_command *)lc;
        else if (lc->cmd == LC_SEGMENT_64 && strcmp(((const struct segment_command_64 *)lc)->segname, SEG_LINKEDIT) == 0) linkedit = (const struct segment_command_64 *)lc;
    }
    if (!st || !dst || !linkedit) return;
    uintptr_t base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *syms = (const struct nlist_64 *)(base + st->symoff);
    const char *strs = (const char *)(base + st->stroff);
    const uint32_t *indirect = (const uint32_t *)(base + dst->indirectsymoff);
    lc = (const struct load_command *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
        const struct section_64 *sec = (const struct section_64 *)(seg + 1);
        for (uint32_t j = 0; j < seg->nsects; j++, sec++) {
            uint32_t type = sec->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            void **ptrs = (void **)(sec->addr + slide);
            const uint32_t *idx = indirect + sec->reserved1;
            for (uint32_t k = 0; k < sec->size / sizeof(void *); k++) {
                if (idx[k] == INDIRECT_SYMBOL_ABS || idx[k] == INDIRECT_SYMBOL_LOCAL) continue;
                if (strcmp(strs + syms[idx[k]].n_un.n_strx, symname) == 0) ptrs[k] = replacement;
            }
        }
    }
}

static void onImage(const struct mach_header *mh, intptr_t slide) {
    if (mh->magic != MH_MAGIC_64) return;
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname) return;
    const char *p = info.dli_fname;
    // the system and MacBand's own host are fine as they are
    if (!strncmp(p, "/System/", 8) || !strncmp(p, "/usr/", 5) || !strncmp(p, "/Library/Apple/", 15) || strstr(p, "MacBand Rosetta.component")) return;
    rebindSymbol((const struct mach_header_64 *)mh, slide, "_CGColorSpaceCreateWithPlatformColorSpace", (void *)srgbInstead);
}

void MBInstallLegacyColorSpaceFix(void) {
    static int installed = 0;
    if (installed) return;
    installed = 1;
    _dyld_register_func_for_add_image(onImage);
}
