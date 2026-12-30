#include <cstdio>
#include <cassert>
#include <vector>
#include <io.h>
#include <fcntl.h>
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include "slot.h"
using namespace rh;
#include "region.h"
#include "replay.h"
int main(){
    _setmode(_fileno(stdin),_O_BINARY);
    int width,height;
    assert(fread(&width,4,1,stdin)==1 && fread(&height,4,1,stdin)==1);
    assert(width==1919 && height==1079);
    std::vector<Pixel> pixels(width*height);
    assert(fread(pixels.data(),4,pixels.size(),stdin)==pixels.size());
    runReplay(pixels,width,height);
    for(Layout l:{Layout{width,height},{1920,1080},{2560,1440},{3840,2160},{1600,900},{1280,720}}){
        int fake=0;
        auto read=[&](int x,int y){
            if(fake==1 && y>=760) return Pixel{};
            if(fake==2 && x<1050) return Pixel{};
            if(fake==3 && x>1150 && x<1230 && y>660 && y<714)
                return x<1190 ? Pixel{} : Pixel{255,255,255,255};
            if(fake==4 && y<757 && x>1050)return Pixel{};
            if(fake==5 && x<1050)return (x>934 && x<986 && y>=501 && y<=516) ? Pixel{226,244,54,255}:Pixel{22,17,16,255};
            if(fake==6 && y>=760) return x%10==0?Pixel{250,252,255,255}:Pixel{};
            if(fake==7) return Pixel{255,255,255,255};
            if(fake==8 && x<1050)return (x>934 && x<986 && y>=501 && y<=516) ? Pixel{226,244,54,255}:Pixel{52,63,47,255};
            int i=int((l.x(x)+.5-l.w*.5)*1080./l.h+960);
            int j=int((l.y(y)+.5)*1080./l.h);
            if(l.h==height){i=l.x(x);j=l.y(y);}
            auto p=pixels[j*width+i];
            if(fake==9){auto v=(unsigned char)p.value();return Pixel{v,v,v,255};}
            if(fake==10)return Pixel{};
            return p;
        };
        Stats s{};
        Index original{};
        auto run=[&](bool shown=false,bool named=false){return checkSlot(read,shown,named,original,s);};
        int result=run();
        printf("%dx%d match %d border %d cyan %d/%d/%d edges %d\n",l.w,l.h,result,s.border,s.left,s.middle,s.right,s.edges);
        fflush(stdout);assert(result==4);
        original=s.index;
        assert(run(true)==4);
        fake=1;assert(run()==4);assert(run(true)==1);
        fake=2;assert(run()==2);
        fake=3;assert(run()==3);assert(run(true)==3);
        fake=4;assert(run()==0);
        fake=5;assert(run(true)==4);
        fake=6;assert(run()==4);assert(run(true)==1);
        fake=7;assert(run()==-4);
        fake=8;assert(run()==2);assert(run(false,true)==4);
        fake=9;assert(run()==4 && s.middle==0);fake=10;assert(run()==-4);
    }
    puts("PASS screenshot and simulated cases with no counter, changed counter, filled icon, title, border, overlay and blank readback");
}

