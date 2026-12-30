#pragma once
// Read only the lower-right card and title. Source coordinates are screen
// pixels, while the matcher uses client coordinates throughout.
struct Region {
    HDC dc{};
    HBITMAP dib{};
    HGDIOBJ prior{};
    Pixel* bits{};
    int x{},y{},w{},h{};
    Region()=default;
    Region(const Region&)=delete;
    Region& operator=(const Region&)=delete;
    bool read(HDC source, POINT origin,Layout l,int left,int top,int right,int bottom){
        x=l.x(left);y=l.y(top);
        w=l.x(right)-x;h=l.y(bottom)-y;
        if(!source || x<0 || y<0 || w<1 || h<1 || x+w>l.w || y+h>l.h)return false;
        BITMAPINFO info{};
        auto& head=info.bmiHeader;
        head.biSize=sizeof(head);head.biWidth=w;head.biHeight=-h;
        head.biPlanes=1;head.biBitCount=32;head.biCompression=BI_RGB;
        dc=CreateCompatibleDC(source);
        if(!dc)return false;
        void* data{};
        dib=CreateDIBSection(source,&info,DIB_RGB_COLORS,&data,nullptr,0);
        if(!dib || !data)return false;
        bits=static_cast<Pixel*>(data);
        prior=SelectObject(dc,dib);
        return prior && prior!=HGDI_ERROR &&
            BitBlt(dc,0,0,w,h,source,origin.x+x,origin.y+y,SRCCOPY);
    }
    Pixel at(int i,int j) const {
        return bits && i>=x && i<x+w && j>=y && j<y+h ? bits[(j-y)*w+i-x] : Pixel{};
    }
    ~Region(){
        if(dc && prior && prior!=HGDI_ERROR)SelectObject(dc,prior);
        if(dib)DeleteObject(dib);
        if(dc)DeleteDC(dc);
    }
};
inline int sampleWheel(HDC source,POINT origin,Layout l,bool shown,bool named,const Index& original,Stats& stats){
    Region card,title;
    if(!card.read(source,origin,l,1089,619,1294,786) ||
       !title.read(source,origin,l,886,491,1035,528) || !GdiFlush())return -3;
    return checkSlot([&](int x,int y){return (x>1060?card:title).at(l.x(x),l.y(y));},shown,named,original,stats);
}

