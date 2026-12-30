#include "adapter.h"
#include <atomic>
#include <cmath>
#include <cstring>
#include <chrono>

// Rolling Home native event adapter. No detours, patches, injected inputs,
// inventory edits, vehicle writes, or simulated wardrobe UI are performed.
// Native controller launch is adapted from licensed Kerosene implementation.
namespace {
const vise_host_api_v1* host=nullptr;
HMODULE self=nullptr;
vise_handle_t requestSub{}, permitSub{}, pingSub{};
enum Phase:int { Idle, Waiting, Queued, Monitoring, Disabled };
std::atomic<int> phase{Idle};
std::atomic<ULONGLONG> started{0};
std::atomic<ULONGLONG> heartbeat{0};
std::atomic<bool> running{false};
constexpr uint64_t model=0x2559BA9E0E35B891ull;
constexpr char statusEvent[]="rolling_home.wardrobe.status.v1";
constexpr char requestEvent[]="rolling_home.wardrobe.request.v1";
constexpr char permitEvent[]="rolling_home.wardrobe.permit.v1";
constexpr char pingEvent[]="rolling_home.wardrobe.ping.v1";
vise_str_view_t sv(const char* s){return {s,static_cast<uint32_t>(strlen(s))};}
void send(const char* word){
    if(!host || !host->emit_event) return;
    char json[64]{};
    snprintf(json,sizeof(json),"\"%s\"",word);
    host->emit_event(host->ctx,sv(statusEvent),sv(json),VISE_EVENT_EMIT_DEFERRED);
}
void VISE_CALL request(void*,vise_str_view_t,vise_str_view_t){
    const auto tick=heartbeat.load();
    if(!tick || GetTickCount64()-tick>1500){send("refused");return;}
    int expected=Idle;
    if(phase.compare_exchange_strong(expected,Waiting)){
        started=GetTickCount64();send("pending");bridgeLog("Wardrobe request awaiting cabin permit");
    }else if(expected==Disabled)send("disabled");
    else bridgeLog("Ignoring duplicate wardrobe request");
}
void VISE_CALL permit(void*,vise_str_view_t,vise_str_view_t){
    int expected=Waiting;
    if(GetTickCount64()-started<=2000 && phase.compare_exchange_strong(expected,Queued))
        bridgeLog("Cabin permit received");
}
void VISE_CALL ping(void*,vise_str_view_t,vise_str_view_t){
    const auto tick=heartbeat.load();
    if(!tick || GetTickCount64()-tick>1500){send("offline");return;}
    send(phase.load()==Idle?"ready":phase.load()==Disabled?"disabled":"busy");
}
bool finite(Vector3 p){return std::isfinite(p.x)&&std::isfinite(p.y)&&std::isfinite(p.z);}
bool freeEntity(Entity h){
    return !ENTITY::GET_ENTITY_COLLISION_DISABLED(h)
        && !vh::invoke<BOOL>(0xA848BFF0F7C2B682ull,h)
        && !vh::invoke<BOOL>(0x23CEEE22A1E33D17ull,h)
        && !ENTITY::IS_ENTITY_IN_WATER(h);
}
bool validRV(Vehicle rv,Ped me,Vector3 p) {
    if(!rv.valid() || !ENTITY::DOES_ENTITY_EXIST(rv)
        || vh::invoke<uint64_t>(0x6DEF2C9A2589560Cull,rv)!=model
        || ENTITY::GET_ENTITY_SPEED(rv)>.08f || !freeEntity(rv)
        || ENTITY::GET_ENTITY_UPRIGHT_VALUE(rv)<.993f || !VEHICLE::IS_VEHICLE_ON_ALL_WHEELS(rv)
        || !vh::invoke<BOOL>(0x2BDACD959D4223F0ull,rv)
        || VEHICLE::GET_PED_IN_VEHICLE_SEAT(rv,-1).valid()
        || !ENTITY::IS_ENTITY_TOUCHING_ENTITY(me,rv)) return false;
    const auto o=ENTITY::GET_ENTITY_COORDS(rv,TRUE),d=ENTITY::GET_ENTITY_FORWARD_VECTOR(rv);
    if(!finite(o)||!finite(d))return false;
    const float norm=std::hypot(d.x,d.y);
    if(norm<.96f||norm>1.04f)return false;
    const float dx=p.x-o.x,dy=p.y-o.y;
    const float r=(dx*d.y-dy*d.x)/norm,f=(dx*d.x+dy*d.y)/norm,z=p.z-o.z;
    // Independently ensure this is the confirmed rear Trotter aisle; the Lua
    // probe additionally requires cabinet-facing and an explicit controller action.
    return r>=-.50f&&r<=.80f&&f>=-4.24f&&f<=-2.30f&&z>=.60f&&z<=1.04f;
}
void fiber(){
    ULONGLONG nextPoll=0,monitorSince=0,lastGood=0;
    int closed=0;
    bool sawActive=false;
    while(running.load()){
        auto now=GetTickCount64();auto p=phase.load();
        heartbeat=now;
        if(p==Waiting && now-started>2000){
            phase=Idle;send("refused");bridgeLog("Wardrobe request expired without cabin permit");
        }else if(p==Queued){
            if(now-started>2000){
                phase=Idle;send("refused");
            }else{
                // On the registered ViceHook script fiber; no background thread calls game functions.
                phase=Monitoring;
                if(nativeWardrobe::open()){
                    monitorSince=lastGood=now;nextPoll=now+350;closed=0;sawActive=false;
                    send("opening");bridgeLog("Native wardrobe controller start returned; awaiting live session");
                }else{
                    // Conservative: do not retry a failed or uncertain VM invocation in this game session.
                    phase=Disabled;send("unconfirmed");bridgeLog("Wardrobe start refused/uncertain; restart before retry");
                }
            }
        }else if(p==Monitoring && now>=nextPoll){
            nextPoll=now+900;
            int state=nativeWardrobe::sessionState();
            if(state==1){
                lastGood=now;closed=0;
                if(!sawActive){sawActive=true;send("active");bridgeLog("Native wardrobe session confirmed active");}
            }else if(state==0){
                lastGood=now;
                if(sawActive && ++closed>=2){
                    phase=Idle;send("closed");bridgeLog("Native wardrobe session confirmed closed");
                }
            }else closed=0;
            if(phase.load()==Monitoring && ((!sawActive && now-monitorSince>9000) || now-lastGood>15000)){
                phase=Disabled;send("unconfirmed");
                bridgeLog("Wardrobe session status unconfirmed; cabin recovery remains paused until explicit safe reset");
            }
        }
        scriptWait(0);
    }
}
}
void bridgeLog(const char* s){
    if(host&&host->log) host->log(host->ctx,VISE_LOG_INFO,sv(s));
}
bool cabinetGuard(){
    if(getGameVersion()!=1794606036 || !getGameBase())return false;
    const Ped me=PLAYER::PLAYER_PED_ID();
    if(!me.valid() || !ENTITY::DOES_ENTITY_EXIST(me) || ENTITY::IS_ENTITY_DEAD(me)
       || !CAM::IS_SCREEN_FADED_IN() || STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS()
       || PED::IS_PED_IN_ANY_VEHICLE(me,FALSE,FALSE,FALSE)
       || PED::GET_VEHICLE_PED_IS_USING(me,FALSE).valid()
       || !PED::IS_PED_ON_FOOT(me) || PED::IS_PED_GETTING_INTO_A_VEHICLE(me)
       || ENTITY::IS_ENTITY_IN_AIR(me) || PED::IS_PED_RAGDOLL(me)
       || ENTITY::GET_ENTITY_SPEED(me)>.08f || !freeEntity(me)) return false;
    auto p=ENTITY::GET_ENTITY_COORDS(me,TRUE);
    if(!finite(p))return false;
    auto rv=PLAYER::GET_PLAYERS_LAST_VEHICLE();
    if(validRV(rv,me,p))return true;
    rv=vh::invoke<Entity>(0xC9BAE7E4AD0BA2FCull,p,9.0f,model,0);
    return validRV(rv,me,p);
}
VISE_PLUGIN_ENTRY(const vise_host_api_v1* api,vise_plugin_info_v1* info){
    if(!api || !info || api->abi_major!=1 || api->abi_minor<3
        || api->size<offsetof(vise_host_api_v1,emit_event)+sizeof(api->emit_event)
        || !api->subscribe_event || !api->emit_event || !api->unsubscribe_event)
        return VISE_ERR_INVALID_ARG;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&vise_plugin_init),&self))
        return VISE_ERR_INVALID_ARG;
    host=api;
    auto add=[&](const char* name,vise_event_fn cb,vise_handle_t* out){return api->subscribe_event(api->ctx,sv(name),cb,nullptr,out);};
    auto rc=add(requestEvent,request,&requestSub);
    if(rc!=VISE_OK){host=nullptr;return rc;}
    rc=add(permitEvent,permit,&permitSub);
    if(rc!=VISE_OK){api->unsubscribe_event(api->ctx,requestSub);host=nullptr;return rc;}
    rc=add(pingEvent,ping,&pingSub);
    if(rc!=VISE_OK){api->unsubscribe_event(api->ctx,requestSub);api->unsubscribe_event(api->ctx,permitSub);host=nullptr;return rc;}
    info->size=sizeof(*info);info->abi_major=1;info->abi_minor=3;
    info->name=sv("Rolling Home native wardrobe bridge");info->version=sv("0.1.0");info->author=sv("Rolling Home; MIT wardrobe adapter from Kerosene contributors");
    phase=Idle;running=true;
    heartbeat=0;
    scriptRegister(self,&fiber);
    bridgeLog("Rolling Home wardrobe bridge loaded; awaiting opt-in Lua request");
    return VISE_OK;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* api){
    running=false;
    if(self)scriptUnregister(self);
    if(api && api->unsubscribe_event){
        api->unsubscribe_event(api->ctx,requestSub);api->unsubscribe_event(api->ctx,permitSub);api->unsubscribe_event(api->ctx,pingSub);
    }
    host=nullptr;
}
