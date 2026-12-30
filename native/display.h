#include "visible.h"
void paintSlot(Layout l,bool cover){
    float unit=float(l.h)/float(l.w);
    if(icon>=0)drawImage(icon,.5f+unit*(231-46)/1080.f,640.f/1080.f,unit*92/1080.f,92.f/1080.f,1.f);
    if(cover){
        drawRect(.5f-unit*76/1080.f,490.f/1080.f,unit*152/1080.f,38.f/1080.f,0x101116FF);
        for(int j=-1;j<=1;++j)for(int i=-1;i<=1;++i)
            if(i||j)drawTextFont("TENT",.5f+i*unit*.0014f,492.f/1080.f+j*.0014f,32.f/1080.f,0x070709FF,1,2);
        drawTextFont("TENT",.5f,492.f/1080.f,32.f/1080.f,0x36F4E2FF,1,2);
    }
}
struct Match {
    Time next{},last{};
    bool visible{},cover{true},owns{};
    int prior=-99;
    CardLock card{};
    Time recheck{};
    Layout layout{};
    void reset(){ *this={}; }
    bool update(const Wheel& w,Time now,Ped ped,uint32_t id,bool named,bool cycle){
        if(!w.held || now-w.start<150) {visible=false;return false;}
        if(last && now-last>220){ next=0;visible=false;card.samples=0; }
        last=now;
        if(cycle){visible=false;card.pause(now);next=card.resume;return false;}
        if(now>=next){
            HWND window=GetForegroundWindow();
            RECT client{};
            if(!window || !GetClientRect(window,&client)){visible=false;return false;}
            layout={client.right,client.bottom};
            if(!owns && now>=recheck){
                owns=vh::invoke<BOOL>(hasKit,ped,kit,0,TRUE) || vh::invoke<BOOL>(hasKit,ped,reserveKit,0,TRUE)
                    || itemCount(ped,kit)>0 || itemCount(ped,reserveKit)>0;
                recheck=now+300;
            }
            Stats stats{};
            int match=owns || id==kit ? inspectSlot(layout,window,visible,named,card.original,stats) : -1;
            bool before=visible;
            visible=card.observe(now,match,stats.index);
            if((before!=visible || match!=prior) && reportsLeft>0 && match>=1){
                tentLog("counter locked=%d delta=%d samples=%u",int(card.locked),
                    stats.index.difference(card.original),card.samples);
            }
            if((match!=prior || before!=visible) && reportsLeft>0){
                tentLog("stage=%d draw=%d own=%d border=%d cyan=%d/%d/%d edges=%d plate=%d range=%d-%d/%d-%d glyph=%d/%d/%d size=%dx%d",
                    match,int(visible),int(owns),stats.border,stats.left,stats.middle,stats.right,stats.edges,stats.plate,stats.cardLo,stats.cardHi,stats.titleLo,stats.titleHi,stats.lit[0],stats.lit[1],stats.lit[2],layout.w,layout.h);
                --reportsLeft;
            }
            prior=match;
            next=now+(visible || match==4?50:90);
        }
        if(visible)paintSlot(layout,cover);
        return visible;
    }
    inline static int reportsLeft=32;
};





