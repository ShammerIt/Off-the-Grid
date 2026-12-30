#pragma once
#include "slot.h"
namespace rh {
// The number is sampled, never hardcoded. Keep the first settled counter for
// this L1 hold, even as the player visits other cards and comes back.
struct CardLock {
    Index original{},candidate{};
    uint64_t since{},resume{};
    unsigned samples{};
    bool locked{};
    void pause(uint64_t now){samples=0;resume=now+170;}
    bool observe(uint64_t now,int stage,const Index& index) {
        if(stage!=4 || now<resume || (locked && index.difference(original)>12)){
            samples=0;return false;
        }
        // An empty or blown out counter cannot identify a carousel position.
        int lit=index.difference(Index{});
        if(lit<12 || lit>200){samples=0;return false;}
        if(!samples || index.difference(candidate)>12){
            candidate=index;samples=1;since=now;return false;
        }
        if(++samples<3 || now-since<115) return false;
        if(!locked){original=candidate;locked=true;}
        return true;
    }
};
}
