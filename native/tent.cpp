// Off the Grid / tentative wheel display, independent of registration and gameplay.
#include <cstdint>
#include "counter.h"
#include <cstdio>
#include <cassert>
#include <cstring>
#include <algorithm>
namespace rh {
using Time=uint64_t;
constexpr uint32_t reserveKit=0x469780CC;
constexpr uint32_t kit=0x0D6B43BD, privateLabel=516166541u;
constexpr uint32_t bino=0x9B1C613C, spec=0x3387F7C9, rod=0xCCCA787D;
static_assert(kit!=bino && kit!=spec && kit!=rod && privateLabel!=bino && privateLabel!=spec && privateLabel!=rod);
constexpr uint32_t canonical(uint32_t id) {return id==reserveKit ? kit : id;}
static_assert(canonical(reserveKit)==kit && canonical(bino)==bino && canonical(rod)==rod);
enum Display { hide, browsing, confirmed };
struct Wheel {
    Time start{},last{},settle{},until{},changed{};
    bool held{},seen{},painted{};
    int actor{};
    uint32_t previous{},baseline{};
    unsigned transitions{};
    Display step(Time now,int ped,bool down,uint32_t item) {
        // Opening the wheel with the previous selection still equipped is ambiguous.
        if(!ped || ped!=actor || now-last>450) *this={};
        if(!ped) return hide;
        actor=ped;last=now;
        if(down && !held){
            start=now;baseline=item;seen=painted=false;settle=until=0;transitions=0;
            previous=item;changed=now;
        }
        if(item!=previous){
            changed=now;
            if(down && held) ++transitions;
            previous=item;
        }
        if(down){
            held=true;
            if(item==kit && transitions) seen=true;
            if(item==kit && seen && now-start>=150 && now-changed>=45){
                painted=true;
                return browsing;
            }
            return hide;
        }
        if(held) {
            held=false;
            if(now-start>=150 && !painted && (baseline!=kit || transitions)) settle=now+450;
        }
        if(item!=kit) until=0;
        if(settle && now<=settle && item==kit && now-changed>=35){
            settle=0;until=now+750;
        }
        if(now>settle) settle=0;
        return until>now ? confirmed : hide;
    }
};
}
#ifdef RH_TEST
using namespace rh;
int main(){
    Stats stats{};
    Index empty{};
    int scene=0;
    auto probe=[&](int x,int y)->Pixel{
        if(x<1050){
            if(scene>=2){
                if(x>=940 && x<=980)return {226,244,54,255};
                return {22,17,16,255};
            }
            if(y>=498 && y<510 && x>=(scene==1?906:894) && x<=(scene==1?1014:1026))
                return {226,244,54,255};
            return {};
        }
        if(y==625 || y==751 || x==1094 || x==1288)return {250,250,250,255};
        if(scene>=2 && y>665 && y<710 && x<1180 && x>1160)return {250,250,250,255};
        if(scene==3 && y>676 && y<702 && x>=1184 && x<=1208)return {};
        return {76,76,76,255};
    };
    assert(checkSlot(probe,false,false,empty,stats)==4);
    scene=1;assert(checkSlot(probe,false,false,empty,stats)==2);
    scene=2;assert(checkSlot(probe,true,false,empty,stats)==4);
    scene=3;assert(checkSlot(probe,true,false,empty,stats)==3);
    puts("PASS blank tool, narrower title, white overlay and dark icon under overlay");
    CardLock c;
    Index a{},b{};
    for(int i=1;i<=9;++i){a.rows[i]=0x60C006;b.rows[i]=0x60C038;}
    assert(!c.observe(100,4,a) && !c.observe(150,4,a));
    assert(!c.observe(210,3,a) && !c.locked); // real binoculars icon finished loading
    c.pause(230);c.pause(350);
    assert(!c.observe(470,4,b) && !c.observe(510,4,b) && !c.samples);
    assert(!c.observe(530,4,a) && !c.observe(580,4,a) && !c.observe(630,4,a));
    assert(c.observe(680,4,a) && c.locked);
    c.pause(700);
    for(int i=900;i<=1300;i+=50)assert(!c.observe(i,4,b)); // second blank
    assert(!c.observe(1400,4,a) && !c.observe(1460,4,a) && c.observe(1520,4,a));
    c={};
    for(int i=200;i<=800;i+=50)assert(!c.observe(i,4,Index{}));
    assert(!c.observe(900,4,b) && !c.observe(960,4,b) && c.observe(1020,4,b));
    puts("PASS single counter, trigger hold, late icon, unreadable counter, return and reopen");
    Wheel w;
    auto test=[&](Time t,bool down,uint32_t item,Display expected,int ped=1){
        assert(w.step(t,ped,down,item)==expected);
    };
    test(100,true,bino,hide);test(260,true,rod,hide);test(300,true,canonical(reserveKit),hide);
    test(360,true,canonical(reserveKit),browsing);test(370,true,bino,hide);test(500,false,bino,hide);
    w={};test(100,true,bino,hide);test(350,false,bino,hide);test(400,false,kit,hide);
    test(450,false,kit,confirmed);test(670,false,kit,confirmed);test(1030,false,kit,confirmed);
    test(1200,false,kit,hide);test(1250,true,kit,hide);test(1500,true,kit,hide);test(1550,false,kit,hide);
    w={};test(100,true,rod,hide);test(175,false,kit,hide);test(255,false,kit,hide);
    w={};test(100,true,bino,hide);test(300,true,kit,hide);test(400,true,kit,browsing);
    test(440,true,kit,hide,2);test(510,true,kit,hide,0);
    w={};test(100,true,bino,hide);test(330,true,kit,hide);test(890,true,kit,hide);
    w={};test(100,true,rod,hide);test(300,false,kit,hide);test(350,false,kit,confirmed);
    test(390,false,spec,hide);test(420,false,kit,hide);
    w={};test(100,true,rod,hide);test(310,false,rod,hide);test(710,false,rod,hide);test(850,false,kit,hide);
    for(auto h:{0u,bino,spec,rod,0xFFFFFFFFu}){
        w={};test(100,true,rod,hide);test(150,true,h,hide);test(350,true,h,hide);
        test(500,false,h,hide);test(580,false,h,hide);
    }
    puts("PASS wheel timing, early and late selection, stale state, taps, stock tools, player changes, lost focus");
}
#else
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <atomic>
#include "main.h"
#include "nativecaller.h"
#include "vise.h"
#include "slot.h"
namespace {
using namespace rh;
const vise_host_api_v1* host{};
HMODULE self{};
std::atomic<bool> running{};
constexpr uint64_t player=0x6471F11FF69D8A77ull,selected=0xA8FED2547BDA3A0Full,
    onFoot=0x4C80A64DFE011982ull,visible=0x0430B50DC8065BD9ull,dead=0x18AFB44582A4E077ull;
vise_str_view_t view(const char* s){return {s,strlen(s)};}
template<class... A> void tentLog(const char* fmt,A... a){
    char line[320]="[RH Tent] ";
    snprintf(line+10,sizeof(line)-10,fmt,a...);
    if(host && host->log) host->log(host->ctx,VISE_LOG_INFO,view(line));
}
struct Label {
    uint32_t key;bool ours{};
    void apply(){
        char buf[96]{};
        int before=textLabelGet(key,buf,sizeof(buf));
        if(before!=0 && !(before==10 && _strnicmp(buf,"Binoculars",10)==0)) {tentLog("private key %08X already defined, leaving alone",key);return;}
        ours=textLabelSet(key,"Tent")!=FALSE;
        int n=textLabelGet(key,buf,sizeof(buf));
        tentLog("private key %08X accepted=%d readback=%d",key,int(ours),int(n==4 && !memcmp(buf,"Tent",4)));
    }
    void clear(){
        char buf[96]{};
        if(ours && textLabelGet(key,buf,sizeof(buf))==4 && !memcmp(buf,"Tent",4)) textLabelClear(key);
        ours=false;
    }
} labels[]={{kit},{privateLabel}};
int icon=-1;

// Try the public UI store by name. This does not modify any stock picture.
// A lookup hit is a candidate for template_icon, not proof that the wheel reads it.
void inspectPictures() {
    for(const auto* path:{"game-picture:weaponspec_tool_binoculars_default",
        "game-picture:weaponspec_tool_binoculars","game-picture:weapon_tool_binoculars",
        "game-picture:weapon_binoculars","game-picture:grid_sml_l_wpn_binoculars",
        "game-picture:grid_sml_l_wpn_tool_binoculars","game-picture:weaponspec_tool_rh_kit_default"}){
        int id=createTexture(path),w=0,h=0;
        if(id>=0) getImageInfo(id,&w,&h,nullptr,nullptr);
        tentLog("%s id=%d %dx%d",path,id,w,h);
    }
}
bool foreground(){
    DWORD pid{};
    auto window=GetForegroundWindow();
    return window && GetWindowThreadProcessId(window,&pid) && pid==GetCurrentProcessId();
}
constexpr uint64_t hasKit=0x770BD74372134FD0ull;
#include "display.h"
void draw(Display mode){
    // Nonmodal badge above the wheel until the slot has been calibrated.
    const float y=mode==browsing ? .064f : .071f;
    constexpr float center=.50f;
    RECT client{};
    const HWND window=GetForegroundWindow();
    float unit=.5625f;
    if(window && GetClientRect(window,&client) && client.right>0 && client.bottom>0)
        unit=std::clamp(float(client.bottom)/float(client.right),.25f,1.0f);
    const float w=unit*.165f;
    drawRect(center-w*.5f,y,w,.065f,0x090A0CCB);
    if(icon>=0) drawImage(icon,center-.074f*unit,y+.0025f,.060f*unit,.060f,1.f);
    const float tx=center+(icon>=0 ? .030f*unit : 0.f);
    drawTextFont("TENT",tx+.001f*unit,y+.0145f,.031f,0x000000DD,1,2);
    drawTextFont("TENT",tx,y+.013f,.031f,0xFFFFFFFF,1,2);
}
void fiber(){
    Wheel w{}; Match match{}; Ped actor{};
    bool ready=false,inspected=false,attempted=false,padSeen=false;
    int reports=0;
    Time nextProbe=0;
    unsigned retries=0;
    Display prior=hide;
    while(running){
        scriptWait(0);
        if(!running) break;
        const Time now=GetTickCount64();
        if(!ready){
            if(now<nextProbe) continue;
            nextProbe=now+2000;
            ready=nativeExists(player) && nativeExists(selected) && nativeExists(onFoot)
                && nativeExists(visible) && nativeExists(dead) && nativeExists(hasKit);
            if(!ready){
                if(!retries++) tentLog("waiting for mapped player and selection natives");
                continue;
            }
            icon=createTexture("scripts/off_the_grid_tent_256.png");
            if(icon>=0) preloadTextures(&icon,1);
            tentLog("selection natives ready, icon id=%d",icon);
        }
        VhPad pad{};
        if(!getPadState(&pad)){
            w={};match.reset();prior=hide;continue;
        }
        if(!padSeen){padSeen=true;tentLog("controller available");}
        const bool down=(pad.buttons & 0x0100)!=0;
        if(!down && !w.held && !w.settle && !w.until) continue;
        if(!foreground()){w={};match.reset();prior=hide;continue;}
        const Ped ped=vh::invoke<Ped>(player);
        if(ped!=actor){ actor=ped;w={};match.reset();prior=hide; }
        if(!ped.valid() || !vh::invoke<bool>(visible) || vh::invoke<bool>(dead,ped) || !vh::invoke<bool>(onFoot,ped)){
            w={};match.reset();prior=hide;continue;
        }
        if(!attempted){
            attempted=true;
            tentLog("textLabelSet capability=%d",getHookFeature("textLabelSet"));
            for(auto& key:labels) key.apply();
        }
        const uint32_t rawId=vh::invoke<uint32_t>(selected,ped);
        const uint32_t id=canonical(rawId);
        bool wasHeld=w.held;
        auto lastItem=w.previous;
        auto mode=w.step(now,1,down,id);
        if(reports<64 && ((down && !wasHeld) || (wasHeld && !down) || (id!=lastItem) || (mode!=prior && mode!=hide))){
            tentLog("L1=%d elapsed=%llums selected=%08X changes=%u badge=%s",
                int(down),now-w.start,rawId,w.transitions,mode==browsing?"held":mode==confirmed?"release":"off");
            ++reports;
        }
        prior=mode;
        if(!down || !wasHeld || w.start==now) match.reset();
        bool pressed=pad.leftTrigger>95 || pad.rightTrigger>95;
        if(down && match.update(w,now,ped,id,labels[0].ours || labels[1].ours,pressed)) w.painted=true;
        else if(!down && mode==confirmed) draw(mode);
        if(!inspected && !down && id==kit){
            inspected=true;inspectPictures();
        }
    }
}
}
VISE_PLUGIN_ENTRY(const vise_host_api_v1* api,vise_plugin_info_v1* info){
    if(!api || !info || api->abi_major!=1 || api->abi_minor<3 ||
       api->size<offsetof(vise_host_api_v1,log)+sizeof(api->log))return VISE_ERR_INVALID_ARG;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCWSTR>(&vise_plugin_init),&self)) return VISE_ERR_INVALID_ARG;
    host=api;
    info->size=sizeof(*info);info->abi_major=1;info->abi_minor=3;
    info->name=view("Off the Grid Tent Display"); info->version=view("0.16.14");
    info->author=view("Off the Grid");
    running=true;
    scriptRegister(self,&fiber);
    tentLog("0.16.14 tent display loaded: single counter");
    return VISE_OK;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1*){
    running=false;
    if(self) scriptUnregister(self);
    for(auto& key:labels) key.clear();
    if(icon>=0)releaseTexture(icon);
    icon=-1;host=nullptr;self=nullptr;
}
#endif







