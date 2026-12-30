#pragma once
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cstdio>
#include <cstdarg>
#include <string>
#include "main.h"
#include "natives.h"
#include "vise.h"
void bridgeLog(const char* s);
bool cabinetGuard();
namespace game {
inline Ped me(){ return PLAYER::PLAYER_PED_ID(); }
inline bool exists(Entity e){return e.valid() && ENTITY::DOES_ENTITY_EXIST(e);}
inline Vehicle vehicle(){return PED::GET_VEHICLE_PED_IS_USING(me(),FALSE);}
inline Vector3 coords(Entity e){return ENTITY::GET_ENTITY_COORDS(e,TRUE);}
inline float heading(Entity e){return ENTITY::GET_ENTITY_HEADING(e);}
inline const char* npcSwitchBlocked(){
    if (!exists(me()) || ENTITY::IS_ENTITY_DEAD(me())) return "Player unavailable";
    if (STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS() || !CAM::IS_SCREEN_FADED_IN()) return "Character switching or screen fading";
    if (PED::IS_PED_IN_ANY_VEHICLE(me(),FALSE,FALSE,FALSE)) return "Player seated";
    return nullptr;
}
}
namespace util {
inline void log(const char* fmt,...){
    char buf[256]{};va_list va;va_start(va,fmt);vsnprintf(buf,sizeof(buf),fmt,va);va_end(va);bridgeLog(buf);
}
inline bool notify(const char* fmt,...){
    char buf[256]{};va_list va;va_start(va,fmt);vsnprintf(buf,sizeof(buf),fmt,va);va_end(va);bridgeLog(buf);return false;
}
}
namespace i18n { inline std::string tr(const char* s){return s?s:"";} }
namespace nativeWardrobe { bool open(); int sessionState(); }
