#pragma once
#include "region.h"
// The DX12 swap chain may be absent from a window DC. Read only the visible,
// unobscured wheel regions with the client's origin mapped to screen coordinates.
bool gameOnTop(HWND window,Layout l,POINT origin){
    DWORD pid=0;
    if(!window || GetForegroundWindow()!=window || !IsWindowVisible(window) || IsIconic(window)
        || !GetWindowThreadProcessId(window,&pid) || pid!=GetCurrentProcessId()) return false;
    for(auto r:{RECT{886,491,1035,528},RECT{1089,619,1294,786}}){
        for(auto x:{r.left,(r.left+r.right)/2,r.right-1})
            for(auto y:{r.top,(r.top+r.bottom)/2,r.bottom-1}){
                POINT p{origin.x+l.x(x),origin.y+l.y(y)};
                auto target=WindowFromPoint(p);
                if(!target || GetAncestor(target,GA_ROOT)!=window)return false;
            }
    }
    return true;
}
int inspectSlot(Layout l,HWND window,bool shown,bool named,const Index& original,Stats& stats){
    POINT origin{};
    if(!window || l.h<700 || l.h>4320 || l.w<l.h || l.w>4*l.h ||
        !ClientToScreen(window,&origin) || !gameOnTop(window,l,origin))return -2;
    HDC source=GetDC(nullptr);
    if(!source)return -3;
    int result=sampleWheel(source,origin,l,shown,named,original,stats);
    ReleaseDC(nullptr,source);
    POINT end{};
    if(GetForegroundWindow()!=window || !ClientToScreen(window,&end) ||
        end.x!=origin.x || end.y!=origin.y){stats={};return -2;}
    return result;
}

