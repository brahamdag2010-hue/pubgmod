// language: Objective-C++, file: CheatMenu.mm
// PUBG Mobile iOS — in-game cheat menu + aimbot, gelinkt in gemodde IPA.
// Stock iOS (geen jailbreak). Compile:
//   xcrun -sdk iphoneos clang++ -arch arm64 -dynamiclib -fobjc-arc \
//     -framework UIKit -framework Foundation CheatMenu.mm -o CheatMenu.dylib
//
// !! VUL DE OFFSETS HIERONDER IN — zie de markers. Zonder echte offsets: crash. !!

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <cmath>
#include <atomic>
#include <string>

// ============ OFFSETS — VUL IN VOOR JOUW PUBG-VERSIE ============
namespace Off {
    constexpr uint64_t GWorld            = 0x0;   // <<< VUL IN: static ptr in UnityFramework __DATA
    constexpr uint64_t UWorld_LocalPlayer = 0x1D8; // <<< VUL IN
    constexpr uint64_t Player_AimTarget   = 0x4C0; // <<< VUL IN
    constexpr uint64_t Player_Team        = 0x3A0; // <<< VUL IN
    constexpr uint64_t Player_HeadPos     = 0x2B8; // <<< VUL IN
    constexpr uint64_t ActorList          = 0x98;  // <<< VUL IN
    constexpr uint64_t ActorListCount     = 0xA0;  // <<< VUL IN
}
// ================================================================

static std::atomic<bool>  g_aim{false};
static std::atomic<bool>  g_esp{false};
static std::atomic<bool>  g_silent{true};
static std::atomic<float> g_fov{120.0f};
static std::atomic<float> g_smooth{0.35f};
static std::atomic<bool>  g_menu_open{false};

template <class T> static inline T rd(uint64_t a) { return a ? *(T*)a : T{}; }
static inline uint64_t rdptr(uint64_t a) { return a ? *(uint64_t*)a : 0; }

struct Vec3 { float x, y, z; };
static inline float len(const Vec3& v) { return sqrtf(v.x*v.x + v.y*v.y + v.z*v.z); }
static inline Vec3 norm(const Vec3& v) { float l = len(v); return l > 1e-6f ? Vec3{v.x/l, v.y/l, v.z/l} : Vec3{0,0,0}; }

static uint64_t uf_base() {
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char* n = _dyld_get_image_name(i);
        if (n && strstr(n, "UnityFramework"))
            return (uint64_t)_dyld_get_image_header(i);
    }
    return 0;
}

// ============ AIMBOT TICK — aangeroepen door CADisplayLink ============
extern "C" void CheatTick() {
    if (!g_aim.load() && !g_esp.load()) return;
    uint64_t base = uf_base();
    if (!base) return;
    uint64_t gw = rdptr(base + Off::GWorld);
    if (!gw) return;
    uint64_t lp = rdptr(gw + Off::UWorld_LocalPlayer);
    if (!lp) return;
    uint64_t actors_root = rdptr(gw + Off::ActorList);
    if (!actors_root) return;
    uint64_t actors = rdptr(actors_root);
    int32_t n = rd<int32_t>(actors_root + (Off::ActorListCount - Off::ActorList));
    if (!actors || n <= 0 || n > 5000) return;

    int32_t myteam = rd<int32_t>(lp + Off::Player_Team);
    uint64_t best = 0; float best_ang = g_fov.load(); Vec3 best_head{};
    uint64_t cam_p = rdptr(lp + Off::Player_HeadPos);
    if (!cam_p) return;
    Vec3 cam = *(Vec3*)cam_p;

    for (int i = 0; i < n; ++i) {
        uint64_t a = rdptr(actors + (uint64_t)i * 8);
        if (!a || a == lp) continue;
        if (rd<int32_t>(a + Off::Player_Team) == myteam) continue;
        uint64_t hp = rdptr(a + Off::Player_HeadPos);
        if (!hp) continue;
        Vec3 head = *(Vec3*)hp;
        Vec3 to{ head.x - cam.x, head.y - cam.y, head.z - cam.z };
        float d = len(to);
        if (d < 1.f || d > 400.f) continue;
        float ang = asinf(std::min(1.f, to.z / d)) * 57.2958f;
        if (ang < best_ang) { best_ang = ang; best = a; best_head = head; }
    }
    if (!best || !g_aim.load()) return;

    Vec3 dir = norm(Vec3{ best_head.x - cam.x, best_head.y - cam.y, best_head.z - cam.z });
    float yaw   = atan2f(dir.y, dir.x) * 57.2958f;
    float pitch = asinf(dir.z) * 57.2958f;

    uint64_t rot = rdptr(lp + Off::Player_AimTarget);
    if (!rot) return;
    float* cy = (float*)(rot + 0x0);
    float* cp = (float*)(rot + 0x4);
    if (g_silent.load()) { *cy = yaw; *cp = pitch; }
    else { float s = g_smooth.load(); *cy += (yaw - *cy) * s; *cp += (pitch - *cp) * s; }
}

// ============ MENU UI ============
@interface CheatMenuVC : UIViewController
@end
@implementation CheatMenuVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    self.view.layer.cornerRadius = 12; self.view.clipsToBounds = YES;

    UILabel* title = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, 260, 28)];
    title.text = @"PUBG Menu"; title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:18];
    [self.view addSubview:title];

    NSArray* labels = @[@"Aimbot", @"Silent aim", @"ESP", @"FOV", @"Smooth"];
    for (int i = 0; i < 5; ++i) {
        UILabel* l = [[UILabel alloc] initWithFrame:CGRectMake(16, 52 + i*48, 160, 30)];
        l.text = labels[i]; l.textColor = [UIColor whiteColor];
        l.font = [UIFont systemFontOfSize:15];
        [self.view addSubview:l];

        if (i < 3) {
            UISwitch* sw = [[UISwitch alloc] initWithFrame:CGRectMake(230, 50 + i*48, 51, 31)];
            sw.onTintColor = [UIColor systemGreenColor];
            [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
            sw.tag = 100 + i; [self.view addSubview:sw];
        } else {
            UISlider* sl = [[UISlider alloc] initWithFrame:CGRectMake(180, 50 + i*48, 100, 31)];
            sl.tag = 200 + i;
            if (i == 3) { sl.minimumValue = 40; sl.maximumValue = 300; sl.value = 120; }
            else { sl.minimumValue = 0.05f; sl.maximumValue = 1.0f; sl.value = 0.35f; }
            [sl addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
            [self.view addSubview:sl];
        }
    }
}
- (void)toggle:(UISwitch*)s {
    int i = (int)s.tag - 100;
    if (i == 0) g_aim.store(s.isOn);
    else if (i == 1) g_silent.store(s.isOn);
    else if (i == 2) g_esp.store(s.isOn);
}
- (void)slide:(UISlider*)s {
    int i = (int)s.tag - 200;
    if (i == 3) g_fov.store(s.value);
    else if (i == 4) g_smooth.store(s.value);
}
@end

// ============ TICK DRIVER — CADisplayLink roept CheatTick 60x/sec ============
@interface CheatTicker : NSObject
@end
@implementation CheatTicker
- (void)tick { CheatTick(); }
@end

// ============ FLOATING WINDOW + 3-FINGER TOGGLE ============
static UIWindow* g_menuWindow = nil;
static CheatTicker* g_ticker = nil;

static void toggle_menu() {
    g_menu_open.store(!g_menu_open.load());
    if (g_menu_open.load()) {
        if (!g_menuWindow) {
            g_menuWindow = [[UIWindow alloc] initWithFrame:CGRectMake(20, 80, 300, 320)];
            g_menuWindow.windowLevel = UIWindowLevelAlert + 100;
            g_menuWindow.rootViewController = [CheatMenuVC new];
            g_menuWindow.backgroundColor = [UIColor clearColor];
        }
        g_menuWindow.hidden = NO;
    } else if (g_menuWindow) {
        g_menuWindow.hidden = YES;
    }
}

@interface CheatGestureTarget : NSObject
@end
@implementation CheatGestureTarget
- (void)fire { toggle_menu(); }
@end

__attribute__((constructor))
static void menu_init() {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{
        g_ticker = [CheatTicker new];
        CADisplayLink* link = [CADisplayLink displayLinkWithTarget:g_ticker
                                                          selector:@selector(tick)];
        [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];

        UIWindow* win = [UIApplication sharedApplication].windows.firstObject;
        UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc] initWithTarget:nil action:nil];
        tap.numberOfTouchesRequired = 3; tap.numberOfTapsRequired = 2;
        CheatGestureTarget* gt = [CheatGestureTarget new];
        [tap addTarget:gt action:@selector(fire)];
        [win addGestureRecognizer:tap];
    });
}
