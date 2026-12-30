// Rolling Home 0.14.5. A single free food item per explicit fridge/cooler selection.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <atomic>
#include <charconv>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>
#include <cstdint>
#include "main.h"
#include "natives.h"
#include "vise.h"
static constexpr uint32_t KEROSENE_GAME_BUILD=0x6AF783D4u;
static const vise_host_api_v1* host=nullptr;
static vise_str_view_t view(const char* s){return {s,strlen(s)};}
namespace util {
template<class... A> std::string fmt(const char* format,A... args){
    char buf[300]{};snprintf(buf,sizeof(buf),format,args...);return buf;
}
template<class... A> void log(const char* format,A... args){
    if(host && host->log)host->log(host->ctx,VISE_LOG_INFO,view(("[RH Food] "+fmt(format,args...)).c_str()));
}
}
#include "consumables.hpp"
namespace {
constexpr uint32_t beer=0x644970A6;
constexpr uint32_t foods[]={beer,0xB34B51F9,0xF7680B7A,0x835296DD,0x9ACF60DC,0x1BFBEE46,
    0x69BC5388,0x74D97430,0x3F9C09B6,0x24E8FFC5,0x1B00D542};
struct Request {char source; int32_t inventory; uint32_t item,tag; ULONGLONG at;};
bool parse(std::string_view json,Request& r){
    // VISE delivers a JSON string "C:inventory:8hex:sequence" or "F:...".
    if(json.size()<16 || json.size()>36 || json.front()!='"' || json.back()!='"')return false;
    r.source=json[1];
    if((r.source!='C' && r.source!='F') || json[2]!=':')return false;
    const char* end=json.data()+json.size()-1;
    auto id=std::from_chars(json.data()+3,end,r.inventory);
    if(id.ec!=std::errc{} || r.inventory==-1 || end-id.ptr<11 || *id.ptr!=':' || id.ptr[9]!=':')return false;
    auto item=std::from_chars(id.ptr+1,id.ptr+9,r.item,16);
    auto tag=std::from_chars(id.ptr+10,end,r.tag);
    if(item.ec!=std::errc{} || item.ptr!=id.ptr+9 || tag.ec!=std::errc{} || tag.ptr!=end || !r.tag)return false;
    if(r.source=='C')return r.item==beer;
    for(auto h:foods)if(r.item==h)return true;
    return false;
}
#ifndef RH_TEST
HMODULE self=nullptr;
vise_handle_t subscription{};
std::atomic<bool> running{false};
SRWLOCK queueLock=SRWLOCK_INIT;
Request queued{};
bool disabled=false;
ULONGLONG cooldown=0;
void reply(const Request& r,const char* result){
    char json[80]{};
    snprintf(json,sizeof(json),"\"%c:%u:%s\"",r.source,r.tag,result);
    util::log("source=%c item=%08X status=%s",r.source,r.item,result);
    host->emit_event(host->ctx,view("rolling_home.food.result.v1"),view(json),VISE_EVENT_EMIT_DEFERRED);
}
void VISE_CALL receive(void*,vise_str_view_t,vise_str_view_t input){
    Request r{};
    if(!running || !input.data || !parse({input.data,input.len},r))return;
    r.at=GetTickCount64();
    AcquireSRWLockExclusive(&queueLock);
    bool busy=queued.tag!=0;
    if(!busy)queued=r;
    ReleaseSRWLockExclusive(&queueLock);
    if(busy)reply(r,"busy");
}
const char* submit(const Request& r){
    auto now=GetTickCount64();
    if(disabled || getGameVersion()!=KEROSENE_GAME_BUILD || !getGameBase())return "unsupported";
    if(now-r.at>600 || now<cooldown)return "busy";
    auto player=PLAYER::PLAYER_PED_ID();
    if(!player.valid() || !ENTITY::DOES_ENTITY_EXIST(player) || ENTITY::IS_ENTITY_DEAD(player)
        || !CAM::IS_SCREEN_FADED_IN() || STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS()
        || !PED::IS_PED_ON_FOOT(player) || PED::IS_PED_RAGDOLL(player)
        || PED::IS_PED_GETTING_INTO_A_VEHICLE(player) || PED::IS_PED_IN_ANY_VEHICLE(player,FALSE,FALSE,FALSE)
        || ENTITY::GET_ENTITY_SPEED(player)>.18f
        || INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED(player)!=r.inventory)return "changed";
    if(!wallet::transactionSupported()){disabled=true;return "unsupported";}
    int kept=0,refused=0;
    cooldown=now+450;
    int result=wallet::addItems(player,&r.item,1,&kept,&refused);
    if(result==4){disabled=true;return "fault";}
    if(result==3 || refused)return "noslot";
    return result==0 && kept==1 ? "submitted":"refused";
}
void fiber(){
    while(running.load()){
        Request r{};
        AcquireSRWLockExclusive(&queueLock);
        r=queued;queued={};
        ReleaseSRWLockExclusive(&queueLock);
        if(r.tag)reply(r,submit(r));
        scriptWait(0);
    }
}
#endif
}
#ifdef RH_TEST
#include <cassert>
int main(){
    Request r{};
    for(auto h:foods){
        auto msg=util::fmt("\"F:-1073741821:%08X:42\"",h);
        assert(parse(msg,r) && r.item==h && r.inventory==-1073741821 && r.tag==42);
        msg[1]='C';assert(parse(msg,r)==(h==beer));
    }
    assert(parse("\"C:0:644970A6:1\"",r));
    for(auto msg:{"","null","\"F:-1:644970A6:41\"","\"C:1:644970A6:0\"","\"F:0:00000001:1\"",
        "\"F:1:644970A6:1x\"","\"F:0:644970A6:4294967296\"","\"X:0:644970A6:42\"","\"C:0:644970A6:1:2\""})
        assert(!parse(msg,r));
    puts("PASS native request validation and 11 catalog item allowlist");
}
#else
VISE_PLUGIN_ENTRY(const vise_host_api_v1* api,vise_plugin_info_v1* info){
    if(!api || !info || api->abi_major!=1 || api->abi_minor<3
        || api->size<offsetof(vise_host_api_v1,emit_event)+sizeof(api->emit_event)
        || !api->subscribe_event || !api->emit_event || !api->unsubscribe_event)return VISE_ERR_INVALID_ARG;
    if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&vise_plugin_init),&self))return VISE_ERR_INVALID_ARG;
    host=api;
    auto rc=api->subscribe_event(api->ctx,view("rolling_home.food.request.v1"),receive,nullptr,&subscription);
    if(rc!=VISE_OK){host=nullptr;return rc;}
    info->size=sizeof(*info);info->abi_major=1;info->abi_minor=3;
    info->name=view("Rolling Home pantry");info->version=view("0.14.5");
    info->author=view("Rolling Home, transaction code by Kerosene contributors");
    running=true;
    scriptRegister(self,&fiber);
    util::log("Pantry 0.14.5 ready");
    return VISE_OK;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* api){
    running=false;
    if(api && api->unsubscribe_event)api->unsubscribe_event(api->ctx,subscription);
    if(self)scriptUnregister(self);
    host=nullptr;
}
#endif
