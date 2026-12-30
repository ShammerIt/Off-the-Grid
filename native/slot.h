#pragma once
#include <cstdint>
#include <cstdlib>
#include <algorithm>
namespace rh {
struct Pixel { unsigned char b,g,r,a;
    int value() const {return (int(r)+2*int(g)+int(b))/4;}
    bool white(int n=168) const {return r>=n && g>=n && b>=n;}
    bool cyan() const {return g>135 && g-r>50 && b-r>35;}
    bool plate() const {return abs(r-16)<6 && abs(g-17)<6 && abs(b-22)<6;}
};
struct Layout {
    int w,h;
    int x(int i) const {return (int)(w*.5+(i-960)*h/1080.);}
    int y(int i) const {return i*h/1080;}
};
// A tiny change detector for cycling between tools. No expected number or position
// in the carousel. An unreadable/absent counter cannot block initial recognition.
struct Index {
    uint32_t rows[12]{};
    int difference(const Index& other)const{
        int diff=0;
        for(int i=0;i<12;i++){
            uint32_t changes=rows[i]^other.rows[i];
            while(changes){++diff;changes&=changes-1;}
        }
        return diff;
    }
};
struct Stats {
    int border{},edges{},left{},middle{},right{},plate{};
    int cardLo=255,cardHi=0,titleLo=255,titleHi=0,lit[3]{};
    Index index{};
};
template<class Reader> int checkSlot(Reader read,bool shown,bool named,const Index& original,Stats& s) {
    s={};
    for(int x:{1108,1142,1173,1210,1248,1274})
        for(int y:{625,751}) s.border+=read(x,y).white(190);
    for(int x:{1094,1288})
        for(int y:{641,671,702,735}) s.border+=read(x,y).white(190);
    for(int y=620;y<=780;y+=4)for(int x=1090;x<=1290;x+=4){
        int v=read(x,y).value();
        s.cardLo=std::min(s.cardLo,v);s.cardHi=std::max(s.cardHi,v);
    }
    for(int y=0;y<12;y++)for(int x=0;x<32;x++)
        if(read(1160+x*2,760+y*2).white(166)) s.index.rows[y]|=1u<<x;
    for(int y=495;y<=524;y+=2)for(int x=890;x<=1030;x+=2){
        auto p=read(x,y);
        int v=p.value();
        s.titleLo=std::min(s.titleLo,v);s.titleHi=std::max(s.titleHi,v);
        // A bright glyph surrounded by a dark outline remains recognizable
        // under a different color profile or character-specific UI accent.
        if(v>=108 && std::min({read(x-3,y).value(),read(x+3,y).value(),
                               read(x,y-3).value(),read(x,y+3).value()})<55)
            ++s.lit[x<920?0:x>1000?2:1];
        if(p.cyan()){
            if(x<920)++s.left;else if(x>1000)++s.right;else ++s.middle;
        }
        if((x<=902 || x>=1018) && p.plate())++s.plate;
    }
    // A solid pale surface used to pass all 20 border probes.
    if(s.cardHi-s.cardLo<15 && s.titleHi-s.titleLo<15)return -4;
    if(s.border<15)return 0;
    if(s.titleHi-s.titleLo<45)return 2;
    // While the overlay is visible, its own title and icon can appear in the readback.
    // Only trust the plugin's plate if we previously verified this exact card.
    if(shown && s.index.difference(original)>12) return 1;
    if(shown && s.plate>=170 && s.middle>=20){
        // The white tent can brighten the card, never darken it. Look for
        // a late native silhouette against the unpainted margins of each
        // scanline, even if the plugin's title is still in the readback.
        for(int y=655;y<721;y+=2){
            int floor=std::min(read(1120,y).value(),read(1260,y).value())-29;
            for(int x=1148;x<1232;x+=2)
                if(read(x,y).value()<floor && ++s.edges>10)return 3;
        }
        return 4;
    }
    // The inherited BINOCULARS label has substantial ink on both ends.
    // Reject narrower cyan names during the empty frame of an icon swap.
    bool longName=s.left>=20 && s.right>=20 && s.middle>=60 &&
        s.left*10>=3*s.middle && s.right*10>=3*s.middle;
    bool shortName=named && s.middle>=36 && s.left<6 && s.right<6;
    bool outlined=s.middle<20 && s.lit[0]>=22 && s.lit[1]>=65 && s.lit[2]>=22;
    if(!longName && !shortName && !outlined)return 2;
    // A filled stock binoculars card also has the long title. Its outlined
    // picture has sharp, local changes that the blurred empty card lacks.
    for(int y=655;y<721;y+=2)for(int x=1148;x<1232;x+=2){
        auto a=read(x,y),b=read(x+3,y);
        if(abs(a.r-b.r)+abs(a.g-b.g)+abs(a.b-b.b)>125) ++s.edges;
    }
    if(s.edges>10)return 3;
    return 4;
}
}


