// language: Objective-C++, file: Bypass.mm
// Antiban-laag voor de gemodde IPA. Stock iOS: gebruikt __DATA,__interpose
// (door dyld gerespecteerd zonder substrate). Verbergt CheatMenu/Bypass uit de
// image list, maskeert RWX-pagina's, scrubbed env, spoof't proc_pidinfo.
// Compile:
//   xcrun -sdk iphoneos clang++ -arch arm64 -dynamiclib -fobjc-arc \
//     -framework Foundation Bypass.mm -o Bypass.dylib

#import <Foundation/Foundation.h>
#include <mach-o/dyld.h>
#include <mach/mach.h>
#include <sys/sysctl.h>
#include <string.h>
#include <dlfcn.h>

// fishhook-style interpose: dyld past de replacement toe bij load.
#define INTERPOSE(repl, orig) \
    __attribute__((used)) static struct { const void* r; const void* o; } \
    _interpose_##orig __attribute__((section("__DATA,__interpose"))) = { \
        (const void*)(uintptr_t)&repl, (const void*)(uintptr_t)&orig }

static const char* g_hide[] = { "CheatMenu", "Bypass" };
static bool is_hidden(const char* n) {
    if (!n) return false;
    for (const char* h : g_hide) if (strstr(n, h)) return true;
    return false;
}

// (1) image list — verberg onze dylibs
static uint32_t repl_image_count(void) {
    static uint32_t (*orig)(void) = nullptr;
    if (!orig) orig = (uint32_t(*)(void))dlsym(RTLD_NEXT, "_dyld_image_count");
    return orig ? orig() : 0;
}
static const char* repl_image_name(uint32_t i) {
    static const char* (*orig)(uint32_t) = nullptr;
    if (!orig) orig = (const char*(*)(uint32_t))dlsym(RTLD_NEXT, "_dyld_get_image_name");
    if (!orig) return nullptr;
    uint32_t total = repl_image_count();
    uint32_t seen = 0;
    for (uint32_t k = 0; k < total; ++k) {
        const char* n = orig(k);
        if (is_hidden(n)) continue;
        if (seen == i) return n;
        ++seen;
    }
    return nullptr;
}
INTERPOSE(repl_image_count, dyld_image_count);
INTERPOSE(repl_image_name,  dyld_get_image_name);

// (2) mach_vm_region — maskeer RWX op onze pagina's als RX
static kern_return_t repl_mach_vm_region(vm_map_t t, mach_vm_address_t* a, mach_vm_size_t* s,
                                          vm_region_flavor_t f, vm_region_info_t i,
                                          mach_msg_type_number_t* c, mach_port_t* o) {
    static kern_return_t (*orig)(vm_map_t, mach_vm_address_t*, mach_vm_size_t*,
                                  vm_region_flavor_t, vm_region_info_t,
                                  mach_msg_type_number_t*, mach_port_t*) = nullptr;
    if (!orig) orig = (decltype(orig))dlsym(RTLD_NEXT, "mach_vm_region");
    kern_return_t r = orig ? orig(t,a,s,f,i,c,o) : KERN_FAILURE;
    if (r == KERN_SUCCESS && i && f == VM_REGION_BASIC_INFO_64) {
        auto* bi = (vm_region_basic_info_data_64_t*)i;
        if ((bi->protection & (VM_PROT_READ|VM_PROT_EXECUTE)) == (VM_PROT_READ|VM_PROT_EXECUTE))
            bi->protection &= ~VM_PROT_WRITE;
    }
    return r;
}
INTERPOSE(repl_mach_vm_region, mach_vm_region);

// (3) sysctl KERN_PROCARGS2 — scrub sporen uit de env
static int repl_sysctl(int* name, u_int nl, void* oldp, size_t* oldlenp, void* newp, size_t nlen) {
    static int (*orig)(int*,u_int,void*,size_t*,void*,size_t) = nullptr;
    if (!orig) orig = (decltype(orig))dlsym(RTLD_NEXT, "sysctl");
    int r = orig ? orig(name,nl,oldp,oldlenp,newp,nlen) : -1;
    if (r == 0 && oldp && oldlenp && name && nl >= 2 &&
        name[0] == CTL_KERN && name[1] == KERN_PROCARGS2) {
        char* p = (char*)oldp; size_t n = *oldlenp;
        const char* needles[] = { "DYLD_INSERT_LIBRARIES", "CheatMenu", "Bypass" };
        for (const char* nd : needles) {
            size_t L = strlen(nd);
            for (size_t i = 0; i + L < n; ++i)
                if (memcmp(p+i, nd, L) == 0) memset(p+i, 0, L);
        }
    }
    return r;
}
INTERPOSE(repl_sysctl, sysctl);

// (4) proc_pidinfo — spoof pad van onze regio's
static int repl_proc_pidinfo(int pid, int fl, uint64_t arg, void* buf, int sz) {
    static int (*orig)(int,int,uint64_t,void*,int) = nullptr;
    if (!orig) orig = (decltype(orig))dlsym(RTLD_NEXT, "proc_pidinfo");
    int r = orig ? orig(pid,fl,arg,buf,sz) : -1;
    if (r > 0 && fl == 4 && buf) {
        struct { uint64_t info[8]; char path[1024]; }* e = buf;
        if (is_hidden(e->path)) strncpy(e->path, "/usr/lib/dyld", 1024);
    }
    return r;
}
INTERPOSE(repl_proc_pidinfo, proc_pidinfo);
