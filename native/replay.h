#pragma once
// In-memory GDI fixture. Does not open any window or sample the desktop.
void runReplay(const std::vector<Pixel>& pixels,int width,int height){
    const POINT origin{73,43};
    const int pitch=width+origin.x+10;
    const int rows=height+origin.y+10;
    BITMAPINFO info{};
    auto& h=info.bmiHeader;
    h.biSize=sizeof(h);h.biWidth=pitch;h.biHeight=-rows;
    h.biPlanes=1;h.biBitCount=32;h.biCompression=BI_RGB;
    auto dc=CreateCompatibleDC(nullptr);
    assert(dc);
    void* p=nullptr;
    auto bitmap=CreateDIBSection(dc,&info,DIB_RGB_COLORS,&p,nullptr,0);
    assert(bitmap && p);
    auto old=SelectObject(dc,bitmap);
    auto data=static_cast<Pixel*>(p);
    std::fill_n(data,rows*pitch,Pixel{255,255,255,255});
    Stats s{};
    Index index{};
    Layout l{1920,1080};
    assert(sampleWheel(dc,origin,l,false,false,index,s)==-4);
    assert(s.border==20 && s.middle==0);
    for(int y=0;y<height;y++)
        std::copy_n(pixels.data()+y*width,width,data+(y+origin.y)*pitch+origin.x);
    for(int frame=0;frame<24;frame++){
        s={};int stage=sampleWheel(dc,origin,l,frame>=2,false,index,s);
        assert(stage==4 && s.border==20 && s.middle>0 && s.edges==0);
        index=s.index;
    }
    s={};assert(sampleWheel(dc,POINT{},l,false,false,index,s)!=4);
    SelectObject(dc,old);DeleteObject(bitmap);DeleteDC(dc);
    puts("PASS GDI: white surface rejected, actual two-region BitBlt reads matched 24 frames, wrong origin rejected");
}
