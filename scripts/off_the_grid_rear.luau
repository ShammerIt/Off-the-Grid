-- Off the Grid 1.1.1 | Camp Kit standalone equipment and shoreline prompts
local Fleet=require("off_the_grid_profiles")
local ZERO=string.rep(string.char(0),16)
local ENTER=vise.joaat("INPUT_ENTER")
local okMenu,Menu=pcall(require,"list_menu_helpers")
local call=vise.native.call
local clock=vise.time.clock
local notice,untilAt="",0
local function log(s) vise.log("[RH Rear] "..tostring(s)) end
local function note(s) notice,untilAt=s,clock()+4;log(s) end
local Cook
do
    local ok,factory=pcall(require,"off_the_grid_cookout")
    if ok and type(factory)=="function" and vise.exports and vise.exports.provide then
        Cook=factory(note,okMenu and Menu or nil)
        vise.exports.provide("rolling_home.cookout.v1",Cook.fridge)
    else log("Cookout unavailable. Check scripts/lib/off_the_grid_cookout.luau") end
end
local function sent(name,sig,...)
    local result,err=call(name,sig,...)
    return result~=false and not err
end
local function finite(x) return type(x)=="number" and math.abs(x)<math.huge end
local function vec(x,y,z)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function pos(h) return vec(call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)) end
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function same(h,model)
    if type(h)~="string" or h==ZERO or not vise.native.handle_valid(h)
        or call("ENTITY::DOES_ENTITY_EXIST","h->b",h)~=true then return false end
    if not model then return true end
    local m=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    return type(m)=="string" and m:upper()==model:upper()
end
local function stopped(h)
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    return finite(speed) and math.abs(speed)<.09
end
-- Voyager is a trailer. Both hitch states report no parking brake.
local Voyager={id="voyager",model="0x2D3AD15FD56BCBC0", -- vise-validate: model-hash
    name="Voyager",doors={},features={camp=true,rear=true},camp=Fleet.list[1].camp,
    rear={direct=true,radius=5,z=-.14,heightTolerance=.51}}
local BC={profile={id="backcountry"},nextProbe=0}
function BC.restoredParking(h)
    if not vise.exports or not vise.exports.call then return false end
    local hash=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    if type(hash)~="string" then return false end
    local profile=Fleet.byModel[hash:upper()]
    local id=profile and profile.id or (hash:upper()==vise.mm3_64("journey"):upper() and "journey")
    if not id then return false end
    local ok,linked=pcall(vise.exports.call,"off_the_grid.motorhome.v1",id)
    return ok and linked==h and call("ENTITY::IS_ENTITY_DEAD","h->b",h)==false
end
local function parked(h,recovered)
    local up=call("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)
    if same(h,Voyager.model) then
        local v=call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
        return finite(up) and up>.99 and finite(v) and math.abs(v)<.045
            and call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)==true
            and call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
            and call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)==1
            and call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)==2
    end
    return finite(up) and up>.99 and stopped(h)
        and call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)==true
        and (recovered or call("VEHICLE::_IS_VEHICLE_HANDBRAKE_ON","h->b",h)==true or BC.restoredParking(h))
        and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO
        and call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
end
-- The short Journey has no walk-in profile. Only the exterior script
-- recognizes it, so the normal driver door and vehicle controls stay native.
local Journey={id="journey",name="Journey",model=vise.mm3_64("journey"),doors={},
    features={rear=true,camp=true},camp=Fleet.list[1].camp,
    rear={direct=true,radius=7,width=1.55,minY=-6.50,maxY=-2.25,z=-.30,heightTolerance=1.0}}
-- Survey only beside the left living area, behind the cab. Never issue
-- an open/close request for a cab door, hood or trunk.
function Journey.panel(h)
    local now=clock()
    if Journey.last~=h or not Journey.checkAt or now>=Journey.checkAt or now<Journey.checkAt-1 then
        local count=call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)
        local present,ids={},{}
        for i=0,5 do
            local value=call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,i)
            if type(value)~="boolean" then return end
            present[i]=value
            if value then ids[#ids+1]=i end
        end
        local id
        if count==#ids and present[0] and present[2]~=present[3] then id=present[2] and 2 or 3 end
        local key=tostring(count).."/"..table.concat(ids,",")
        if Journey.layout~=key or Journey.last~=h then
            log("Journey door layout "..key.." candidate="..tostring(id))
        end
        Journey.last,Journey.checkAt,Journey.panelId,Journey.layout=h,now+1,id,key
    end
    local id=Journey.panelId
    if not id or call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)~=1
        or call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",h,id)~=false then return end
    local a=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,id)
    if finite(a) and a>=-.02 and a<=1.2 then return id,a end
end
local function frame(h,ped,p,browsing)
    if not same(h) then return end
    local hash=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local profile=(type(hash)=="string" and hash:upper()==Voyager.model:upper()) and Voyager or Fleet.get(hash,h)
    if not profile and type(hash)=="string" and hash:upper()==Journey.model:upper() then profile=Journey end
    if not profile or not profile.features.rear then return end
    local area=profile.rear
    local o=pos(h)
    -- While browsing allow a small step as the rear panel settles.
    local margin=browsing and .35 or 0
    if not o or dist(o,p)>area.radius+margin or math.abs(p.z-o.z-area.z)>area.heightTolerance then return end
    local d=vec(call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
    if not d then return end
    local x,y=p.x-o.x,p.y-o.y
    local right,along=x*d.y-y*d.x,x*d.x+y*d.y
    if profile==Voyager then
        -- The stationary hatch is forward of the front door, on the right only.
        local rx,fy,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",h,p.x,p.y,p.z)
        if not vec(rx,fy,z) or rx<1.25 or rx>2.93 or fy<2.08 or fy>3.32 or z<-.63 or z>.19 then return end
        if not browsing then
            local face=vec(call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",ped))
            if not face or face.x*d.y-face.y*d.x>-.45 or not stopped(ped) or not parked(h)
                or call("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)~=false then return end
        end
        return {profile=Voyager,h=h,ped=ped,p=p,o=o,d=d,direct=true}
    end
    -- Leave the cab and the rear bumper to their separate controls.
    if profile==Journey and right<=-1.18 and right>=-3.15 and along>=-2.75 and along<=.90
        and (along>area.maxY or -right>area.width) then
        if not browsing and not parked(h) then return end
        local ok,id,a=pcall(Journey.panel,h)
        local status=ok and (id and tostring(id) or "menu only") or "survey unavailable"
        if Journey.surveyHandle~=h or Journey.surveyStatus~=status then
            log(string.format("Journey cabin left %.2f forward %.2f panel %s",-right,along,status))
            Journey.surveyHandle,Journey.surveyStatus=h,status
        end
        return {profile=Journey,h=h,ped=ped,p=p,o=o,d=d,direct=true,side=true,
            panel=ok and id or nil,angle=ok and a or 0}
    end
    if math.abs(right)>area.width+margin or along>area.maxY+margin or along<area.minY-margin then return end
    if browsing then
        -- The player has already opened the panel. A self-closing lid must
        -- not cancel the list, and reopening it every tick would move the RV.
        return {profile=profile,h=h,ped=ped,p=p,o=o,d=d,direct=area.direct}
    end
    if not parked(h) then return end
    if area.direct then
        return {profile=profile,h=h,ped=ped,p=p,o=o,d=d,direct=true}
    end
    if call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,profile.doors.rear)~=true
        or call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",h,profile.doors.rear)~=false then return end
    local angle=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,profile.doors.rear)
    if finite(angle) and angle>=-.02 and angle<1.2 then
        return {profile=profile,h=h,ped=ped,p=p,o=o,d=d,angle=angle}
    end
end
local camp
-- A fixed campsite uses its own tent as a reference, never the last vehicle.

local function anchoredCamp(c)
    if not c or c.packing then return false end
    if not c.fixed then return same(c.rv,c.profile.model) and parked(c.rv,c.rvSite~=nil) end
    if c.gear then
        if c.hull then
            return same(c.hull,c.model) and same(c.cooler.h,c.cooler.model)
                and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",c.cooler.h,c.hull)==true
        end
        local a=c.items[1]
        local q=a and same(a.h,a.model) and pos(a.h)
        return q and a.anchor and dist(q,a.anchor)<.28
    end
    local t=c.tent
    local p=same(t.h,t.model) and pos(t.h)
    return p and t.anchor and dist(p,t.anchor)<.28 and stopped(t.h)
end
-- Apply per-frame controls near this camp only. No persistent pad changes.
local guardCamp=(function()
    local hits={}
    for _,name in ipairs({"INPUT_MELEE_ATTACK","INPUT_MELEE_ATTACK_LIGHT",
        "INPUT_MELEE_ATTACK_HEAVY","INPUT_MELEE_GRAPPLE","INPUT_MELEE_GRAPPLE_ATTACK"}) do
        hits[#hits+1]=vise.joaat(name)
    end
    local attack=vise.joaat("INPUT_ATTACK")
    local function near(p,a)
        return a and math.abs(p.z-a.floor)<1.65 and (p.x-a.x)^2+(p.y-a.y)^2<1.90^2
    end
    return function(c)
        if not c.ready or c.packing or vise.story.is_mission_active()~=false then return end
        local ped=call("PLAYER::PLAYER_PED_ID","->h")
        if not same(ped) then return end
        local p=pos(ped)
        if not p then return end
        local close=near(p,c.fire) or near(p,c.cooler) or near(p,c.grill) or near(p,c.tent)
        if not close then
            for _,a in ipairs(c.chairs) do if near(p,a) then close=true;break end end
        end
        if not close or call("PED::IS_PED_ON_FOOT","h->b",ped)~=true then return end
        for _,key in ipairs(hits) do sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,key,true) end
        -- An unarmed trigger press can also punch or kick a nearby prop.
        local ok,armed=pcall(call,"WEAPON::IS_PED_ARMED","h,i32->b",ped,7)
        if ok and armed==false then sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,attack,true) end
    end
end)()
-- Suppress jump and melee only while holding the cooler control.
local Food=(function()
    local M={}
    local actions={}
    for _,name in ipairs({"INPUT_JUMP","INPUT_RELOAD","INPUT_MELEE_ATTACK","INPUT_MELEE_ATTACK_LIGHT",
        "INPUT_MELEE_ATTACK_HEAVY","INPUT_MELEE_BLOCK","INPUT_MELEE_GRAPPLE","INPUT_MELEE_GRAPPLE_ATTACK"}) do
        actions[#actions+1]=vise.joaat(name)
    end
    local since,owner,ped,last,consumed
    function M.block()
        for _,id in ipairs(actions) do
            vise.native.call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,id,true)
        end
    end
    function M.hold(r,now,canTake)
        M.block()
        if not vise.input.pad_is_down("SQUARE") then
            since,owner,ped,last,consumed=nil,nil,nil,nil,false
            return false
        end
        if owner~=r.h or ped~=r.ped or not last or now-last>.20 then
            since,owner,ped=now,r.h,r.ped
            consumed=not vise.input.pad_just_pressed("SQUARE")
        end
        last=now
        if not canTake then since=now;return false end
        if consumed then return false end
        if now-since>=.60 then consumed=true;return true end
        return false
    end
    function M.reset()
        since,owner,ped,last=nil,nil,nil,nil
    end
    return M
end)()

local refillAt=0
local coolerRows={{"square","Hold for cooler"}}
local function inventory(ped)
    local id=call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED","h->i32",ped)
    if finite(id) and id~=-1 and call("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)==true then return id end
end
local Serving
local function campBusy(ped,deck)
    if camp and camp.fixed then return Serving.cabinState(ped)~="free" end
    if deck then return deck.occupied(ped) end
    return Serving.occupied(ped)
end
local Deck=(function()
    local M={}
    local function coolerList(withFood)
        local rows,kinds={},{}
        local function append(group)
            for _,item in ipairs(group) do
                rows[#rows+1]=item[2]
                kinds[#kinds+1]=item[1]
            end
        end
        append(Fleet.drinks)
        if withFood then append(Fleet.foods) end
        return rows,kinds
    end
    local job
    function M.occupied(ped)
        local ok,a,b=pcall(function()
            return call("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION","h,b->b",ped,false),
                call("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION","h,b->b",ped,true)
        end)
        return ok and (a==true or b==true)
    end
    local function take(r,kind,now)
        if not kind then return end
        local ok,reason=Serving.start(r.ped,kind,nil,now,r.h,nil,nil,camp and camp.fixed)
        if not ok then note(reason) end
    end
    function M.open() return job~=nil end
    function M.cancel()
        if job then
            job=nil
            pcall(Menu.close)
            Food.reset()
        end
    end
    function M.begin(r,now)
        if job or not camp or not camp.cooler or camp.cooler.h~=r.h or not camp.cooler.deck then return end
        if campBusy(r.ped,M) or vise.story.is_mission_active()~=false then return end
        if not okMenu then return note("Cooler menu unavailable") end
        local list,actions=coolerList(camp.profile==Journey or camp.fixed==true)
        if Cook then
            local label,token=Cook.fridge(r.ped)
            if label and token then
                list[#list+1]=label
                actions[#actions+1]={cookout=token}
            end
        end
        local ok,why=Menu.open(list,{stay_open=false,x=r.q.x,y=r.q.y,z=r.q.z+.58})
        if not ok then log("Cooler list rejected: "..tostring(why));return note("Cooler menu unavailable") end
        job={ped=r.ped,h=r.h,cooler=true,at=now,p=r.p,inv=inventory(r.ped),actions=actions}
        Food.reset()
        log("Camp cooler open: "..#list.." rows")
    end
    function M.tick(now,current)
        local t=job
        if not t then return false end
        local r=current(t)
        if not r or not r.cooler or not BC.gear.still(t.ped) or dist(t.p,r.p)>.35 or now-t.at>30
            or now<t.at or campBusy(t.ped,M) or (Cook and not Cook.handsFree(t.ped))
            or inventory(t.ped)~=t.inv then
            M.cancel();return true
        end
        Food.block()
        call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER,true)
        local event,index=Menu.update()
        if event=="back" or event=="picked" then
            M.cancel()
            refillAt=now+.4
            local action=event=="picked" and t.actions[index]
            if type(action)=="table" and action.cookout then
                note(Cook.fridge(r.ped,action.cookout) or "Check cooler again")
            elseif action then take(r,action,now) end
        end
        return true
    end
    return M
end)()
local function useCooler(r,now)
    local ready=now>=refillAt and BC.gear.still(r.ped)
    if now<refillAt then Food.block();Food.reset();return end
    local hold=Food.hold(r,now,ready)
    if not ready then return end
    if hold or vise.input.just_pressed("T") then
        return Deck.begin(r,now)
    end
    return coolerRows
end
local function atStation(ped,p,grill)
    if not camp or not camp.ready or camp.packing then return end
    local a
    if camp.hull and (grill or call("PED::IS_PED_ON_SPECIFIC_VEHICLE","h,h->b",ped,camp.hull)~=true) then return end
    if grill then a=camp.grill else a=camp.cooler end
    if not a then return end
    if not same(a.h,a.model) then return end
    local q=pos(a.h)
    if not q or dist(q,a)>1.45 or math.abs(p.z-q.z)>1.55
        or (p.x-q.x)^2+(p.y-q.y)^2>1.48^2 then return end
    if camp.fixed then
        if not anchoredCamp(camp) then return end
    else
        if not same(camp.rv,camp.profile.model) then return end
        local o=pos(camp.rv)
        if not o or dist(o,camp.origin)>.6 or not stopped(camp.rv) then return end
        if grill and not parked(camp.rv,camp.rvSite~=nil) then return end
    end
    return {h=a.h,ped=ped,p=p,q=q,cooler=not grill,grill=grill}
end
-- The ring center is a logical point. Its first stone is the live anchor.
local Brew={hint={{"square","Hold to cook over campfire"}}}
function Brew.near(ped,p)
    local a=camp and camp.fire
    if not a or not camp.ready or camp.packing or not same(a.h,a.model)
        or math.abs(p.z-a.floor)>1.55 then return end
    local dx,dy=a.x-p.x,a.y-p.y
    local d=math.sqrt(dx*dx+dy*dy)
    if d<.75 or d>1.85 then return end
    local q=pos(a.h)
    if not q or dist(q,a)>1.45 or not anchoredCamp(camp) or camp.out then return end
    if not camp.fixed then
        local o=pos(camp.rv)
        if not o or dist(o,camp.origin)>.60 then return end
    end
    local x,y=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",ped)
    if not finite(x) or not finite(y) or dx*x+dy*y<.58*d then return end
    return {fire=true,h=a.h,ped=ped,p=p,q=a}
end
local Home
if Cook and okMenu then
    local loaded,kitchens=pcall(require,"off_the_grid_kitchens")
    if loaded and type(kitchens)=="function" then
        local ok,api=pcall(kitchens,Menu,note,same,pos,dist,stopped)
        if ok then Home=api else log(api) end
    end
end
-- Camp seating owns a single confirmed scenario, never the RV or a world chair.
local Seat=(function()
    local M={}
    local bench=0xA6268CB2 -- sit_bench_attable
    local sitRows={{"tri","Sit down"}}
    local upOnly={{"circle","Get up"}}
    local seatedRows={{"square","Align seat"},{"circle","Get up"}}
    local editing={{"square","Done"},{"circle","Get up"}}
    local blocks={ENTER,vise.joaat("INPUT_JUMP"),vise.joaat("INPUT_RELOAD")}
    local phone=vise.joaat("INPUT_PHONE")
    local cache={}
    local function own(t)
        return same(t.ped) and call("PLAYER::PLAYER_PED_ID","->h")==t.ped
            and call("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",t.ped,bench)==true
    end
    local function idle(ped)
        return call("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",ped)==false
            and call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==false
            and call("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)==false
            and call("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)==false
    end
    local function anchored(a)
        if not same(a.h,a.model) or not a.anchor then return false end
        local q=pos(a.h)
        return q and dist(a.anchor,q)<.13 and stopped(a.h)
    end
    function M.nearest(ped,p,other)
        if not camp or not camp.ready or camp.packing or (not camp.fire and not camp.gear) then return other end
        local best=other and ((p.x-other.q.x)^2+(p.y-other.q.y)^2) or 1.22^2
        local match
        for _,a in ipairs(camp.chairs) do
            local d=(p.x-a.x)^2+(p.y-a.y)^2
            if d<best and math.abs(p.z-a.floor)<1.55 and anchored(a) then
                best,match=d,a
            end
        end
        if match and anchoredCamp(camp) then
            return {chair=match,h=match.h,ped=ped,p=p}
        end
        return other
    end
    local function settings(key)
        if not cache[key] then
            local ok,q=pcall(function() return vise.storage.get(key) end)
            if not ok or type(q)~="table" or not finite(q.side) or not finite(q.height)
                or math.abs(q.side)>.201 or q.height<-.551 or q.height>.551 then
                q={side=0,height=0}
            end
            cache[key]=q
        end
        return cache[key]
    end
    function M.prompt(r,trigger,held,now)
        if not trigger then return held and sitRows or nil end
        if not idle(r.ped) then return note("Finish the current action first") end
        local carried=Serving.chairItem(r.ped)
        if carried and not Serving.ready(r.ped,carried) then return note("Finish the sip or bite first") end
        if not carried and campBusy(r.ped) then return note("Finish the current action first") end
        local a=r.chair
        local key=Fleet.key(camp.profile,"camp_chair_"..(a.style or a.slot))
        local q=settings(key)
        local dx,dy
        if camp.gear then dx,dy=-2*math.sin(a.heading),2*math.cos(a.heading)
        else dx,dy=camp.fire.x-a.x,camp.fire.y-a.y end
        if dx*dx+dy*dy<1 then return note("Chair too close to fire") end
        M.active={ped=r.ped,item=carried,a=a,key=key,origin=r.p,angle=math.atan2(-dx,dy),
            side=q.side,height=q.height,stage="cover",at=now}
        untilAt=0
    end
    local function finish(t,reason)
        -- Standing up is the game's normal scenario exit. Never warp the player
        -- back onto the chair, or clear an unrelated task after interruption.
        if t.requested and own(t) then
            if not sent("TASK::CLEAR_PED_TASKS","h,b,b->",t.ped,false,false)
                and not t.item and not Serving.occupied(t.ped) and own(t) then
                sent("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",t.ped,false,false)
            end
        end
        M.active=nil
        if reason then note(reason) end
    end
    function M.stop()
        if M.active then finish(M.active) end
    end
    local function request(t,now)
        local a=t.a
        local x=a.x+math.cos(t.angle)*t.side
        local y=a.y+math.sin(t.angle)*t.side
        if not sent("TASK::TASK_START_SCENARIO_AT_POSITION","h,u32,v3,f32,i32,b,b,i32,f32,b->",
            t.ped,bench,x,y,a.floor+.37+t.height,t.angle,-1,false,true,0,-1.0,false) then
            return finish(t,"Could not sit down")
        end
        t.stage,t.at,t.requested,t.fadeAt="wait",now,true,now
    end
    local function press(vk,button)
        return vise.input.just_pressed(vk) or vise.input.pad_just_pressed(button)
    end
    function M.tick(now)
        local t=M.active
        local a,ped=t.a,t.ped
        local p=same(ped) and pos(ped)
        if not p or not camp or camp.packing or not camp.ready or not anchored(a)
            or not anchoredCamp(camp)
            or call("PLAYER::PLAYER_PED_ID","->h")~=ped or vise.story.is_mission_active()~=false
            or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
            or call("PED::IS_PED_RAGDOLL","h->b",ped)~=false
            or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false
            or math.abs(p.z-a.floor)>2 or (p.x-a.x)^2+(p.y-a.y)^2>1.5^2 then
            return finish(t)
        end
        for _,id in ipairs(blocks) do sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,id,true) end
        local seated=t.requested and own(t)
        if seated then sent("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",ped,a.h,true) end
        if press(76,"CIRCLE") then return finish(t) end
        local age=now-t.at
        if t.stage=="cover" then
            if age>2 then return finish(t,"Seat fade unavailable") end
            if not t.black or now-t.black>.25 then return end
            if t.requested then
                if not seated then return finish(t) end
                if not sent("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",ped,false,false) then
                    return finish(t,"Could not adjust chair")
                end
                t.requested=false
            elseif dist(t.origin,p)>.14 or not stopped(ped) or not idle(ped) then
                return finish(t,"Stand still beside the chair")
            end
            if t.item and not Serving.ready(ped,t.item) then return finish(t,"Wait until the item is ready") end
            return request(t,now)
        end
        if t.stage=="wait" then
            if seated and call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==true
                and (p.x-a.x)^2+(p.y-a.y)^2<.8^2 then
                t.stage,t.at="sit",now
                if t.item then
                    log(string.format("Chair %d seated, item %08X still active=%s",a.slot,t.item,tostring(Serving.chairItem(ped)==t.item)))
                end
                if t.changed then
                    t.changed=false
                    cache[t.key]={side=t.side,height=t.height}
                    local ok,saved=pcall(function() return vise.storage.set(t.key,cache[t.key]) end)
                    if not ok or saved~=true then note("Chair aligned for this session") end
                end
            elseif age>4 then return finish(t,"Chair position not confirmed") end
            return
        end
        if not seated then return finish(t) end
        -- Alignment restarts the scenario. Keep the native item task intact
        -- and leave the right shoulder and normal drop controls to the game.
        if campBusy(ped) then
            t.edit=false
            return upOnly
        end
        if press(75,"SQUARE") then t.edit=not t.edit end
        if not t.edit then return seatedRows end
        sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,phone,true)
        local dx=(press(39,"DPAD_RIGHT") and 1 or 0)-(press(37,"DPAD_LEFT") and 1 or 0)
        local dz=(press(38,"DPAD_UP") and 1 or 0)-(press(40,"DPAD_DOWN") and 1 or 0)
        if math.abs(dx)+math.abs(dz)==1 then
            local x,z=t.side+dx*.05,t.height+dz*.05
            if math.abs(x)>.201 or math.abs(z)>.551 then note("Chair adjustment limit")
            else
                t.side,t.height,t.changed=x,z,true
                t.stage,t.at,t.black="cover",now,nil
                return
            end
        end
        return editing
    end
    function M.hud(line,now)
        local t=M.active
        if not t then return end
        if t.stage=="sit" and t.edit then
            line(string.format("Height %+.0f cm   |   Side %+.0f cm   |   D-pad or arrows  5 cm",100*t.height,100*t.side),3,true)
        end
        local age=now-t.at
        local alpha=t.stage=="cover" and math.min(1,age/.18)
            or math.max(0,1-(now-t.fadeAt-.14)/.35)
        if alpha>0 then
            local w,h=vise.ui.viewport_size()
            if finite(w) and finite(h) and w>0 and h>0 then
                vise.ui.draw_rect(0,0,w,h,0,0,0,math.min(1,alpha),0)
                if t.stage=="cover" and alpha>=1 then t.black=now end
            end
        end
    end
    return M
end)()

local function current(target,marking)
    if vise.story.is_mission_active()~=false then return end
    local ped=call("PLAYER::PLAYER_PED_ID","->h")
    if not same(ped) or call("PED::IS_PED_ON_FOOT","h->b",ped)~=true
        or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
        or call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)~=false
        or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false
        or call("PED::IS_PED_RAGDOLL","h->b",ped)~=false
        or call("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return end
    local p=pos(ped)
    if not p then return end
    if marking then
        if Cook.handsFree(ped) and not atStation(ped,p,true) and not atStation(ped,p,false) then
            return {ped=ped,p=p}
        end
        return
    end
    local excluded=camp and camp.grill and camp.grill.h
    if target and target.home then return Home.find(ped,p,target,excluded) end
    if not target then
        local station=atStation(ped,p,false) or (Cook and atStation(ped,p,true))
        local fire=Cook and Brew.near(ped,p)
        if fire and (not station or (p.x-fire.q.x)^2+(p.y-fire.q.y)^2<
            (p.x-station.q.x)^2+(p.y-station.q.y)^2) then station=fire end
        station=Seat.nearest(ped,p,station)
        if station then return station end
    elseif target.fire then
        if target.ped==ped and dist(target.p,p)<.40 and stopped(ped) then return Brew.near(ped,p) end
        return
    elseif target.chair then
        local r=Seat.nearest(ped,p,atStation(ped,p,false))
        if r and r.chair==target.chair and r.h==target.h and target.ped==ped and dist(target.p,p)<.45 then return r end
        return
    elseif target.cooler or target.grill then
        local station=atStation(ped,p,target.grill)
        if station and target.h==station.h and target.ped==ped and dist(target.p,p)<.85 then return station end
        return
    end
    if target then
        if target.ped==ped and dist(p,target.p)<.85 then
            local r=frame(target.h,ped,p,target.choices~=nil)
            if r and r.profile==target.profile and (r.profile~=Journey or r.side==target.side) then return r end
        end
        return
    end
    local trunk=frame(call("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h"),ped,p)
        or Fleet.nearby(p,function(h) return frame(h,ped,p) end,true)
    if trunk then return trunk end
    local ok,rv=pcall(call,"VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",
        p.x,p.y,p.z,Journey.rear.radius,Journey.model,0)
    if ok and rv and same(rv,Journey.model) then
        local found=frame(rv,ped,p)
        if found then return found end
    end
    -- A restored motorhome can be absent from both native vehicle queries.
    if vise.exports and vise.exports.call then
        local linked,h=pcall(vise.exports.call,"off_the_grid.motorhome.v1","journey")
        if linked and h~=rv and same(h,Journey.model) then
            local found=frame(h,ped,p)
            if found then return found end
        end
    end
    -- Reuse the door survey handle for trailers omitted by the vehicle filters.
    local seen,v=pcall(vise.exports.call,"rolling_home.voyager.near.v1")
    if seen and same(v,Voyager.model) then
        local found=frame(v,ped,p)
        if found then return found end
    else
        local foundOk,near=pcall(call,"VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",
            p.x,p.y,p.z,8.0,Voyager.model,0)
        if foundOk and same(near,Voyager.model) then
            local found=frame(near,ped,p)
            if found then return found end
        end
    end
    if Home then return Home.find(ped,p,nil,excluded) end
end
-- A spawn is asynchronous and has no returned handle. Reserve an empty point,
-- accept only the requested model there, then keep the full handle for cleanup.
local function find(a,radius)
    for _,mission in ipairs({true,false}) do
        local h,err=call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",
            a.x,a.y,a.z,radius,a.model,0,mission)
        if err or type(h)~="string" then error("camp object lookup unavailable") end
        if same(h,a.model) then return h end
    end
end
-- Hand the object to the game's item task. Off the Grid never simulates a sip,
-- overrides the hand bone, or adds a second copy. Undercooking is handled separately.
Serving=(function()
    local M={}
    local current,late
    local list={
        ["Sandwich"]={"eat_sandwich_sub_01a","sandwich_01a","sandwich_03a"},
        ["Apple"]={"eat_apple_01a","food_apple_01a","fruit_apple_01a","apple_01a","produce_apple_01a"},
        ["Empanada"]={"eat_empanada_01a","food_empanada_01a","empanada_01a","snack_empanada_01a"},
        ["Granola Bar"]={"eat_granola_bar_01a","snack_granola_bar_01a","food_granola_bar_01a","granola_bar_01a"},
        ["Phat Chips"]={"snack_chips_phat_bag_01a_open","snack_chips_phat_bag_01a"},
        ["Bottled Water"]={"water_raine_bottle_open_01a","water_raine_bottle_01a"},
        ["Sprunk"]={"drinkable_sprunk_can_02a_open","soda_sprunk_can_01a_open","soda_sprunk_can_01a"},
        ["Blitz Berry Smoothie"]={"drink_smoothie_01a"},
        ["Logger Beer"]={"beer_logger_bottle_01a_open","beer_logger_can_01a_open"},

        burger={"food_burger_01a"},["hot dog"]={"food_hotdog_01b"}
    }
    local function read(name,sig,...)
        local ok,value=pcall(call,name,sig,...)
        if ok then return value end
        return nil
    end
    local function active(ped)
        return Deck.occupied(ped) or read("PED::_IS_PED_USING_HAND_ITEM","h->b",ped)==true
    end
    local function held(ped,h)
        return read("PED::_GET_CURRENTLY_HELD_ENTITY","h->h",ped)==h
            or read("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","h->h",ped)==h
            or read("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",h,ped)==true
    end
    local function inUse(h)
        return read("ENTITY::_IS_ENTITY_IN_ITEM_INTERACTION","h->b",h)==true
            or read("OBJECT::_IS_WORLD_ITEM_IN_USE","h->b",h)==true
    end
    local function pickupInfo(h)
        return "item="..tostring(read("ENTITY::_GET_OBJECT_ITEM_HASH","h->u32",h))..
            " used="..tostring(read("OBJECT::_GET_ENTITY_ITEM_USE_COUNT","h->u32",h))..
            " limit="..tostring(read("OBJECT::_GET_ENTITY_ITEM_USE_LIMIT","h->u32",h))
    end
    local function sample(ped)
        local a=read("TASK::GET_ITEM_INTERACTION_ITEM_ID","h,b->u32",ped,false)
        local b=read("TASK::GET_ITEM_INTERACTION_ITEM_ID","h,b->u32",ped,true)
        local state=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
        local n=read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",ped,true)
        local line=string.format("%08X/%08X state=%08X count=%s",a or 0,b or 0,state or 0,tostring(n))
        if b and b~=0 then
            -- Key 0 selects the main interaction prop, independently of its item ID.
            local h=read("TASK::_GET_ITEM_INTERACTION_PROP_ENTITY","h,u32->h",ped,0)
            if h and same(h) and read("ENTITY::IS_ENTITY_AN_OBJECT","h->b",h)==true then
                line=line.." "..pickupInfo(h)
            else line=line.." no prop yet" end
        end
        return line
    end
    local function collect(t)
        local h=find(t,.095)
        local p=h and pos(h)
        if not p or dist(t,p)>.095 then return false end
        t.h=h;t.asked=nil
        return true
    end
    local function discard(t)
        if not t.h or not same(t.h,t.model) then return end
        -- Only clean a failed pickup still at its private spawn point.
        if read("ENTITY::IS_ENTITY_ATTACHED","h->b",t.h)~=false or inUse(t.h) then return end
        if same(t.ped) and held(t.ped,t.h) then return end
        local p=pos(t.h)
        if p and dist(t,p)<.30 then call("OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(t.h)) end
    end
    function M.close(msg)
        local t=current
        current=nil
        if t and t.asked then late=t;t.next=0
        elseif t and not t.accepted then pcall(discard,t) end
        if msg then note(msg) end
    end
    function M.cleanup(now)
        if late and now>=late.next then
            late.next=now+.2
            if collect(late) then local t=late;late=nil;pcall(discard,t)
            elseif now-late.asked>10 then late=nil end
        end
    end
    local function free(ped)
        return vise.story.is_mission_active()==false and call("PLAYER::PLAYER_PED_ID","->h")==ped
            and same(ped) and call("PED::IS_PED_ON_FOOT","h->b",ped)==true
            and call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)==false
            and call("ENTITY::IS_ENTITY_DEAD","h->b",ped)==false
            and call("PED::IS_PED_RAGDOLL","h->b",ped)==false
    end
    -- The deck and camp beers both returned here between actual R1 sips.
    -- The other entries must pass the game's own check before starting.
    local BEER,BAR,WATER,CAN=0x65D42F41,0xB3BE1DD7,0xA74F8640,0xD98F7809
    -- Jason's Fuel Tank bar uses the catalog item itself. These are item
    -- interaction parameters only, never inventory grants or use counters.
    local coffeeCup="0X5E0D05F1FA64E09B" -- vise-validate: model-hash
    local ids={Coffee=0xF6F998E4,Pindayho=0x82C50F74,eCola=0x547DC52A,
        ["Fuel Tank Protein Bar"]=0x2BEDA44A,["Granola Bar"]=0x9ACF60DC,
        ["Phat Chips"]=0x1BFBEE46,Apple=0xF7680B7A,Empanada=0x835296DD,
        Sandwich=0xB34B51F9,["Logger Beer"]=0x1B00D542,
        ["Bottled Water"]=0x69BC5388,Sprunk=0x3F9C09B6,["Blitz Berry Smoothie"]=0x24E8FFC5}
    local ready={Coffee=0xE556960D,Pindayho=BEER,["Logger Beer"]=BEER,eCola=CAN,
        ["Bottled Water"]=WATER,Sprunk=CAN,["Blitz Berry Smoothie"]=WATER}
    -- The item ID selects the food. The interaction state also determines
    -- the model in hand. Keep working R1 effects until a matching capture.
    local barVisual={Sandwich=true,Apple=true,Empanada=true,["Phat Chips"]=true}
    local function rest(name)
        if name=="burger" or name=="hot dog" then return ready[name] end
        return ready[name] or BAR
    end
    local function item(ped)
        return read("TASK::GET_ITEM_INTERACTION_ITEM_ID","h,b->u32",ped,true)
    end
    local function isId(v)
        return finite(v) and v>0 and v<0xFFFFFFFF and v%1==0
    end
    -- Learn a missing ready state only from a matching, naturally held
    -- item outside our own pickup. Require a use-count increase and a
    -- return to the same stable state. No input interception or save edits.
    local learned,byId={},{}
    local function storageKey(id) return string.format("camp_food_ready_1021_%08X",id) end
    for name,id in pairs(ids) do
        if name~="Coffee" and name~="Pindayho" and name~="Bottled Water" and name~="Fuel Tank Protein Bar" and name~="eCola" then
            byId[id]=name
        end
    end
    local function objectKey(h)
        return read("ENTITY::_GET_OBJECT_ITEM_HASH","h->u32",h)
    end
    local function mainProp(ped)
        local h=read("TASK::_GET_ITEM_INTERACTION_PROP_ENTITY","h,u32->h",ped,0)
        if h and same(h) and read("ENTITY::IS_ENTITY_AN_OBJECT","h->b",h)==true then return h end
    end
    -- Voyager: task flags alone can persist in a crouch with no item.
    -- Never clear a game task. Preserve the actual handoff and check again
    -- immediately before asking the game to start an item interaction.
    local lastHand
    local function cabinHands(ped)
        if read("PLAYER::PLAYER_PED_ID","->h")~=ped or not same(ped) then return "actor" end
        local carried=read("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","h->h",ped)
        local heldNow=read("PED::_GET_CURRENTLY_HELD_ENTITY","h->h",ped)
        local id=item(ped)
        local task=Deck.occupied(ped)
        local hand=read("PED::_IS_PED_USING_HAND_ITEM","h->b",ped)
        local state="free"
        if carried==nil or heldNow==nil or not finite(id) then state="unknown"
        elseif carried~=ped and same(carried) then state="carrying"
        elseif heldNow~=ped and same(heldNow) then state="held"
        elseif isId(id) and (task or hand==true) then state="item"
        elseif (task or hand==true) and mainProp(ped) then state="prop"
        end
        local key=state.." id="..tostring(id).." task="..tostring(task).." hand="..tostring(hand)
        if key~=lastHand then lastHand=key;log((camp and camp.fixed and "Backcountry hands " or "Cabin hands ")..key) end
        return state
    end
    function M.cabinState(ped)
        if current or late then return "serving" end
        return cabinHands(ped)
    end
    local function blocked(ped,cabin)
        if not cabin then return active(ped) or not Cook.handsFree(ped) end
        return cabinHands(ped)~="free" or read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)~=false
    end
    -- Restaurant interaction IDs can differ from the inventory catalog.
    -- Accept a new pair only from the player's actual food prop and bite.
    local dishes,byModel,observed={},{},{}
    local lastSample
    for _,name in ipairs({"burger","hot dog","Sandwich"}) do
        for _,suffix in ipairs(list[name]) do
            local model=vise.mm3_64("prop_am_"..suffix)
            if type(model)=="string" then byModel[model:upper()]=name end
        end
    end
    -- Observed in hand before R1 and again after the bite animation.
    -- These are native interaction IDs, separate from pantry entries.
    local restaurant={
        -- The fridge apple shares the restaurant model and pose but uses its own item ID.
        Apple={id=0xF7680B7A,state=0x7DACC751,model="0X69E30E7FA7364863"}, -- vise-validate: model-hash
        burger={id=0x79F84220,state=0xDB11CD61,model="0X84569C3C656ED4E6"}, -- vise-validate: model-hash
        Sandwich={id=0xBCC97AB7,state=0xDB11CD61,model="0X4F341E90BF8CBB20"}, -- vise-validate: model-hash
        ["hot dog"]={id=0x58C85228,state=0xE165D627,model="0XEE442765FB725D3E"} -- vise-validate: model-hash
    }
    for name,v in pairs(restaurant) do byModel[v.model]=name end
    -- The burger model varies across pickups and even between bites.
    -- These extra visuals are valid only for confirming a requested meal.
    local burgerVariants={
        ["0XD4ADFC63BE1D5C7E"]=true, -- vise-validate: model-hash
        ["0X73ED8132D592444C"]=true, -- vise-validate: model-hash
        ["0XC589CAF3F7530589"]=true, -- vise-validate: model-hash
    }
    local function dishModel(ped)
        local h=mainProp(ped)
        local model=h and read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
        local primary=type(model)=="string" and model:upper() or nil
        if primary and byModel[primary] then return primary end
        local held=read("PED::_GET_CURRENTLY_HELD_ENTITY","h->h",ped)
        if held and held~=h and same(held) then
            model=read("ENTITY::GET_ENTITY_MODEL","h->u64",held)
            if type(model)=="string" and (byModel[model:upper()] or model:upper()==coffeeCup) then return model:upper() end
            if not primary and type(model)=="string" then primary=model:upper() end
        end
        return primary
    end
    local function dishKey(name) return "rh_native_dish_1021_"..(name=="hot dog" and "hotdog" or name) end
    local function rememberDish(name,id,state,model,save)
        if not isId(id) or not isId(state) or type(model)~="string" or byModel[model]~=name
            or state==BAR or state==BEER or state==CAN or state==WATER or id==0x84648FA4 then return end
        local record={id=id,state=state,model=model}
        dishes[name],ids[name],ready[name],learned[name]=record,id,state,true
        if save then
            local ok,result=pcall(function() return vise.storage.set(dishKey(name),record) end)
            log(string.format("Learned dish %s %08X/%08X model=%s saved=%s",name,id,state,model,tostring(ok and result==true)))
            note(name=="Sandwich" and "Fridge updated: Sandwich" or "Grill updated: "..name)
        end
    end
    local watch,nextWatch,loaded=nil,0,false
    local function learn(name,id,state,save)
        -- An old fallback or an unrelated animation must never prevent
        -- learning a matching food action on a later natural pickup.
        if barVisual[name] and (state==BAR or state==WATER or state==CAN or state==BEER) then return end
        learned[name]=true
        ids[name],ready[name]=id,state
        if save then
            local ok,v=pcall(function() return vise.storage.set(storageKey(id),{state=state}) end)
            log(string.format("Learned %s %08X/%08X stored=%s",name,id,state,tostring(ok and v==true)))
        end
    end
    local function load()
        if loaded then return end
        loaded=true
        -- Let an existing validated local capture take precedence.
        for name,v in pairs(restaurant) do rememberDish(name,v.id,v.state,v.model,false) end
        if not vise.storage then return end
        for _,dish in ipairs({"burger","hot dog","Sandwich"}) do
            local ok,v=pcall(function() return vise.storage.get(dishKey(dish)) end)
            if ok and type(v)=="table" then rememberDish(dish,v.id,v.state,v.model,false) end
        end
        for id,name in pairs(byId) do
            local ok,v=pcall(function() return vise.storage.get(storageKey(id)) end)
            if not dishes[name] and ok and type(v)=="table" and isId(v.state) then learn(name,id,v.state,false) end
        end
    end
    function M.models()
        load()
        local names={"|"}
        for name in pairs(barVisual) do
            if rest(name)==BAR then names[#names+1]=name.."|" end
        end
        return table.concat(names)
    end
    function M.observe(now)
        if current or Seat.active then watch=nil;return end
        if now<nextWatch then return end
        nextWatch=now+.15
        if vise.story.is_mission_active()~=false then watch=nil;return end
        local ped=call("PLAYER::PLAYER_PED_ID","->h")
        if not same(ped) or not Deck.occupied(ped) then watch=nil;return end
        load()
        local id=item(ped)
        if not isId(id) or id==0x84648FA4 then watch=nil;return end
        local model=dishModel(ped)
        local dish=model and byModel[model]
        if model then
            local state=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
            local used=read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",ped,true)
            local key=table.concat({tostring(id),model,tostring(used)},"/")
            if key~=lastSample and isId(state) and finite(used) then
                lastSample=key
                log(string.format("Food sample id=%08X model=%s state=%08X uses=%d ",id,model,state,used)..Fleet.meters(ped))
            end
        end
        if model and observed[id]~=model then
            observed[id]=model
            log(string.format("Native item %08X model=%s dish=%s",id,model,dish or "unmatched"))
        end
        -- A prop may briefly disappear on the way to the mouth. Only
        -- bridge that gap for the same actor and item, never confirm it
        -- until the observed model returns with the incremented count.
        if not model and watch and watch.model and watch.ped==ped and watch.id==id and now-watch.at<60 then
            local phase=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
            if isId(phase) and phase~=watch.state and now-watch.at>=.25 then watch.changed=true end
            watch.back=nil
            return
        end
        local name=dish or byId[id]
        if not name or learned[name] or (name=="Sandwich" and not dish) then watch=nil;return end
        -- A single tap can finish between observer ticks. Sample the short
        -- transition more often only while holding an unlearned food.
        nextWatch=now+.05
        local state=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
        local used=read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",ped,true)
        if not isId(state) or not finite(used) or used<0 then watch=nil;return end
        local w=watch
        -- One R1 animation can increment the counter twice for food.
        -- Require a known dish model and the same idle state on return.
        local maxUses=dish and 2 or 1
        if not w or w.id~=id or w.ped~=ped or w.name~=name or w.model~=model or used<w.used or now-w.at>60 then
            watch={ped=ped,id=id,state=state,used=used,at=now,name=name,model=model}
            if dish then log("Watching native "..dish.." for a bite") end
        elseif state~=w.state then
            if now-w.at<.25 then watch=nil;return end
            if used>w.used+maxUses then watch=nil;return end
            w.changed=true;w.back=nil
        elseif w.changed and used>w.used and used<=w.used+maxUses then
            w.back=w.back or now
            if now-w.back>.3 then
                if dish then rememberDish(name,id,state,model,true)
                else
                    learn(name,id,state,true)
                    if learned[name] and barVisual[name] then note("Fridge updated: "..name) end
                end
                watch=nil
            end
        elseif w.changed or used~=w.used then watch=nil end
    end
    -- A model's interaction key and a pantry entry are different identifiers.
    -- Prefer a read-only query on an existing matching object. Otherwise make
    -- one temporary static sample below the scene and retire it before use.
    local function resolve(t,now)
        local key
        if t.asked then
            if not collect(t) then
                if now-t.asked>3 then M.close("Item lookup timed out") end
                return
            end
            key=objectKey(t.h)
            discard(t)
            t.h=nil
        else
            local choices=list[t.kind]
            while not t.model do
                t.index=t.index+1
                local suffix=choices[t.index]
                if not suffix then
                    log("No usable item key for "..t.kind)
                    return M.close(t.kind.." unavailable. Nothing taken")
                end
                local m=vise.mm3_64("prop_am_"..suffix)
                if read("STREAMING::IS_MODEL_VALID","u64->b",m)==true then
                    t.model=m
                end
            end
            local p=t.origin
            local h=find({x=p.x,y=p.y,z=p.z,model=t.model},2.5)
            if h then
                key=objectKey(h)
            else
                t.x,t.y,t.z=p.x,p.y,p.z-4.25
                if find(t,.60) or read("VISE::_CREATE_OBJECT","u64,v3,b->i32",t.model,t.x,t.y,t.z,false)~=1 then
                    t.model=nil
                    return
                end
                t.asked=now
                return
            end
        end
        log("Item lookup "..t.kind.." "..list[t.kind][t.index].." key="..tostring(key))
        t.model=nil
        if isId(key) then
            for label,known in pairs(ids) do
                if label~=t.kind and known==key then return end
            end
            t.id=key
        end
    end
    local function params(t)
        local b=buffer.create(256)
        buffer.writeu32(b,0,t.id)
        buffer.writeu32(b,4,rest(t.kind))
        return b
    end
    local function mealDelivered(t,id,state)
        local match=dishes[t.kind]
        if not match or id~=match.id then return false end
        local model=dishModel(t.ped)
        local named=model and byModel[model]
        if named and named~=t.kind then return false end
        local count=read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",t.ped,true)
        if state==match.state then
            if model==match.model or named==t.kind then return true end
            if t.kind=="burger" and id==restaurant.burger.id and state==restaurant.burger.state
                and burgerVariants[model] then return true end
            -- A new visual can still identify itself by its native item key.
            local prop=mainProp(t.ped)
            if prop and objectKey(prop)==id then return true end
            if not t.initialCount and finite(count) and count>=0 then t.initialCount=count end
        end
        -- The prop can disappear during a bite. A real use of this exact
        -- interaction after its ready phase also proves delivery.
        return t.initialCount~=nil and finite(count) and count>t.initialCount
    end
    local function confirm(t,now)
        local ped=t.ped
        if Deck.occupied(ped) then
            local id=item(ped)
            if isId(id) and id~=t.id then
                log("Unrelated task during "..t.kind.." setup "..sample(ped))
                return M.close()
            end
            local state=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
            if id==t.id and isId(state) then
                local trail=type(t.token)=="table"
                if t.token and not (t.kind=="Coffee" and state==ready.Coffee and dishModel(ped)==coffeeCup)
                    and not mealDelivered(t,id,state) then
                    if now-t.sent>=4 then return M.close(trail and "Campfire pickup unconfirmed" or "Pickup unconfirmed. Meal saved at the grill") end
                    return
                end
                if t.undercooked then
                    t.bites=t.initialCount or read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",ped,true)
                    t.character=read("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
                end
                t.accepted=true;t.poll=now;t.lines=0
                if t.kind~="eCola" then ids[t.kind]=id end
                log(t.kind.." task confirmed "..sample(ped).." "..Fleet.meters(ped))
                if trail then
                    local ok,changed=pcall(t.token.commit)
                    if not ok or not changed then note("Meal delivered. Check ingredient save")
                    else log("Campfire serving confirmed and ingredient used") end
                elseif t.token and not Cook.handed(ped,t.token) then note("Check cooked meal save") end
                return
            end
        end
        if now-t.sent>=4 then return M.close(t.kind.." pickup unconfirmed") end
    end
    function M.start(ped,name,token,now,source,undercooked,fromGrill,cabin)
        load()
        if (not ids[name] and not list[name]) or current or late or not Cook
            or not free(ped) or (not fromGrill and blocked(ped,cabin))
            or ((name=="burger" or name=="hot dog") and not token) then
            return false,"Finish the current action first"
        end
        local p=pos(ped)
        if not p then return false,"Stand still to take "..name end
        log(name.." request from "..(name=="Coffee" and "campfire" or source and "camp cooler" or token and "cookout" or "fridge"))
        -- The safehouse fridge and deck cooler use different eCola items.
        -- Both return to CAN when held alone. Keep the choice local to this pickup.
        local id=name=="eCola" and not source and 0x74D97430 or ids[name]
        current={id=id,index=0,ped=ped,kind=name,cabin=cabin,source=source,token=token,at=now,origin=p,
            undercooked=token~=nil and undercooked==true,fromGrill=token and fromGrill}
        return true
    end
    function M.cup(ped)
        if not current or current.kind~="Coffee" or current.ped~=ped then return "gone" end
        if current.accepted and item(ped)==current.id and dishModel(ped)==coffeeCup then return "held" end
        if current.sent then return "sent" end
        return "pending"
    end
    function M.busy() return current~=nil end
    function M.occupied(ped) return current~=nil or active(ped) end
    function M.chairItem(ped)
        if not Deck.occupied(ped) then return end
        local id=item(ped)
        if not isId(id) then return end
        if current and current.accepted and current.ped==ped and current.id==id then return id end
        for _,known in pairs(ids) do if known==id then return id end end
    end
    function M.ready(ped,id)
        if not id or M.chairItem(ped)~=id then return false end
        local state=read("TASK::GET_ITEM_INTERACTION_STATE","h->u32",ped)
        for name,key in pairs(ids) do if key==id then return state==rest(name) end end
        return false
    end
    local function firstBite(t,ped)
        if not t.undercooked or not finite(t.bites) or t.bites<0 then return end
        local n=read("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT","h,b->i32",ped,true)
        if not finite(n) or n<=t.bites then return end
        t.undercooked=false
        if not free(ped) or not t.character or read("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)~=t.character then return end
        local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
        local max=read("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",ped,false)
        if not finite(hp) or not finite(max) or max<=0 or hp<=0 or hp>max then return end
        local target=math.max(math.ceil(max*.15),hp-math.floor(max*.1+.5))
        if target>=hp then return end
        local zero="0x0000000000000000"
        if sent("ENTITY::SET_ENTITY_HEALTH","h,i32,u64,u64,b,b->",ped,target,zero,zero,false,false) then
            note("Undercooked "..t.kind.."  |  Health lost")
        end
    end
    function M.tick(now)
        local t=current
        if not t then return end
        local ped=t.ped
        local sitting=t.accepted and Seat.active and Seat.active.ped==ped
        if now<t.at or (not sitting and not free(ped)) then return M.close() end
        if t.accepted then
            local pressed=vise.input.pad_just_pressed("R1")
            if now>=t.poll or pressed then
                t.poll=now+.12
                if not Deck.occupied(ped) or item(ped)~=t.id then
                    t.undercooked=false
                    t.ended=t.ended or now
                    if now-t.ended>.35 then log("Item interaction ended: "..t.kind.." "..Fleet.meters(ped));return M.close() end
                else
                    t.ended=nil
                    firstBite(t,ped)
                    if t.lines<60 then
                        local s=sample(ped)
                        if pressed or s~=t.last then
                            t.last=s;t.lines=t.lines+1
                            local phase=Seat.active and Seat.active.stage=="sit" and " seated " or " "
                            log((pressed and "R1" or "Native use")..phase..t.kind.." "..s.." "..Fleet.meters(ped))
                        end
                    end
                end
            end
            return true
        end
        if type(t.token)=="table" then
            if t.sent then return confirm(t,now) end
            if not t.token.valid() then return M.close("Check campfire ingredients") end
        elseif t.token then
            local _,token=Cook.fridge(ped)
            if token~=t.token then return M.close() end
        end
        if t.token and t.kind~="Coffee" and not dishes[t.kind] then
            return M.close("Meal saved. Take one bite of a restaurant "..t.kind.." first")
        end
        if t.sent then return confirm(t,now) end
        if now-t.at>=6 then return M.close(t.fromGrill and "Meal saved at the grill" or t.kind.." unavailable right now") end
        -- Let the cooking task and its utensils disappear before testing
        -- for free hands. Never start a second interaction after a successful call.
        if now-t.at<.20 or read("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)~=false
            or read("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)~=false
            or read("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",ped)~=false then return end
        if blocked(ped,t.cabin) or (not t.cabin and read("PED::_GET_CURRENTLY_HELD_ENTITY","h->h",ped)~=ZERO) then
            if t.fromGrill and now-t.at<1.5 then return end
            return M.close("Free your hands first")
        end
        local p=pos(ped)
        if not p or dist(p,t.origin)>.85 then return M.close() end
        if t.source then
            local box=camp and camp.cooler
            local q=box and box.h==t.source and same(box.h,box.model) and pos(box.h)
            if not q or camp.packing or not camp.ready or dist(p,q)>2.2 then return M.close() end
            Food.block()
        end
        if t.kind~="Coffee" and vise.input.pad_is_down("SQUARE") then return end
        if not t.id then return resolve(t,now) end
        if t.nextCheck and now<t.nextCheck then return end
        local ok,can,why=pcall(call,"TASK::CAN_START_ITEM_INTERACTION","h,buf->b",ped,params(t))
        if not ok or can==nil or why then
            log("Item check unavailable: "..tostring(why or can))
            return M.close("Item interaction unavailable")
        end
        if can~=true then
            t.checks=(t.checks or 0)+1;t.nextCheck=now+.30
            if t.checks>=(t.fromGrill and 10 or 3) then
                log(string.format("%s declined %08X/%08X",t.kind,t.id,rest(t.kind)))
                if not dishes[t.kind] and list[t.kind] and t.index<#list[t.kind] then t.id=nil;t.checks=0
                else return M.close("Can't take "..t.kind.." right now") end
            end
            return
        end
        t.sent=now
        local ran,result,err=pcall(call,"TASK::_START_ITEM_INTERACTION","h,buf->b",ped,params(t))
        log(t.kind.." start after check: "..tostring(result).." error="..tostring(err))
        if not ran or result~=true or err then return M.close("Item interaction didn't start") end
    end

    return M
end)()
if Cook then Cook.serve=Serving.start end

local function ground(x,y,z)
    local out=buffer.create(4)
    -- Only the height is needed. The optional aligned normal output is null.
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,u64->b",x,y,z,out,0)==true then
        local height=buffer.readf32(out,0)
        if finite(height) then return height end
    end
end
-- The broad occupancy query can include the parking surface or the RV's
-- bounding box. Resolve positive results with short collision probes over
-- the footprint. A missing or incomplete probe never means "clear".
local hitBuf,endBuf,normalBuf,entityBuf
local function scan(a)
    if not hitBuf then
        hitBuf,endBuf,normalBuf,entityBuf=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
    end
    local function ray(dx,dy,z,ex,ey,ez)
        local id=call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
            "v3,v3,i32,h,i32->i32",a.x+dx,a.y+dy,a.floor+z,a.x+ex,a.y+ey,a.floor+ez,511,a.rv,7)
        if not finite(id) or id==0 then return nil end
        buffer.writei32(hitBuf,0,-1)
        if call("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",
            id,hitBuf,endBuf,normalBuf,entityBuf,false)~=2 then return nil end
        local hit=buffer.readu8(hitBuf,0)
        if hit==255 then return nil end
        return hit==0
    end
    local high=a.kind=="grill" and 1.65 or 1.32
    for _,v in ipairs({{0,0},{.34,.34},{.34,-.34},{-.34,.34},{-.34,-.34}}) do
        local pass=ray(v[1],v[2],high,v[1],v[2],.14)
        if pass~=true then return pass end
    end
    for _,z in ipairs({.32,.84}) do
        local pass=ray(-.63,0,z,.63,0,z)
        if pass~=true then return pass end
        pass=ray(0,-.63,z,0,.63,z)
        if pass~=true then return pass end
    end
    return true
end
local function clear(a)
    if find(a,1.05) then return false,"existing "..a.kind end
    local occupied,err=call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",
        a.x,a.y,a.floor+.92,.68,false,true,true,true,false,a.rv,false)
    if err or type(occupied)~="boolean" then return false,"occupancy check unavailable" end
    if not occupied then return true end
    local ok,free=pcall(scan,a)
    if not ok or free==nil then return false,"collision check unavailable" end
    if not free then return false,"solid obstruction" end
    if not a.checked then log("Footprint clear after broad hit: "..a.kind);a.checked=true end
    return true
end
local stones="prop_am_orn_stones_01b"
-- Match the observed 10-piece layout of prop_am_orn_stones_01b
-- (0.218 by 0.172 m). The first stone anchors the flame and coffee prompt.
local ring={count=10,radius=.52,turn=math.pi/2}
-- Captured on the Key Lento back deck. Ignore legacy closed-cooler preferences.
Deck.name="prop_am_coolbox_04c" -- 0x1298A64D57D6D425, 0.440 x 0.666 x 0.426 m
local function addRing(items,center,hdg)
    for i=1,ring.count do
        local angle=hdg+2*math.pi*(i-1)/ring.count
        local x,y=center.x+ring.radius*math.cos(angle),center.y+ring.radius*math.sin(angle)
        local floor=ground(x,y,center.floor+1)
        if not floor or math.abs(floor-center.floor)>.10 then return false end
        table.insert(items,{x=x,y=y,z=floor+.66,floor=floor,model=center.model,rv=center.rv,
            heading=angle+ring.turn,kind="stone",center=center,first=i==1})
    end
    return true
end
local function deploy(r,now,restore)
    local hdg=call("ENTITY::GET_ENTITY_HEADING","h->f32",r.h)
    local base=ground(r.p.x,r.p.y,r.p.z+.65)
    if not finite(hdg) or not base then
        if not restore then note("No solid ground behind the RV") end
        return
    end
    local names={cooler=Deck.name,fire=stones,grill="prop_am_bbq_02a"}
    log("Stone ring pieces: "..ring.count)
    -- Reflect in vehicle space for fresh setups and saved layouts alike.
    -- Keep the shared Trotter offsets intact for all other vehicles.
    local side=r.profile==Journey and -1 or 1
    local function layout(shift,along)
        local items,chairs,cooler,fire,grill={},{}
        for _,s in ipairs(r.profile.camp) do
            local name=names[s.kind] or s.model
            local model=vise.mm3_64(name)
            if call("STREAMING::IS_MODEL_VALID","u64->b",model)~=true then
                log("Model unavailable: "..name)
                if s.kind=="fire" then return nil,"Stone ring unavailable. Try again later" end
                if s.kind=="grill" then return nil,"Campsite grill unavailable. Try again later" end
                return nil,"Camp equipment unavailable"
            end
            local right,forward=side*(s.x+shift),s.y+along
            local x=r.o.x+right*r.d.y+forward*r.d.x
            local y=r.o.y-right*r.d.x+forward*r.d.y
            local floor=ground(x,y,r.o.z+.55)
            if not floor or math.abs(floor-base)>.46 then return nil,"Find level ground on the door side",true end
            local a={x=x,y=y,z=floor+.66,floor=floor,model=model,heading=hdg+side*s.heading,rv=r.h,kind=s.kind}
            if s.kind=="grill" then
                -- Keep clear of a neighbouring gas grill or a Fish Basket spot.
                -- Fish Basket can remove its own matching props within 2.5 m.
                for _,name in ipairs({"prop_am_bbq_08a","prop_am_bbq_08b","prop_am_charcoal_bbq_fireking_01a"}) do
                    if find({x=x,y=y,z=a.z,model=vise.mm3_64(name)},3.4) then
                        return nil,"Move farther from the existing grill"
                    end
                end
            end
            local free,reason=clear(a)
            if not free then
                log(string.format("Blocked %s at %.1f right, %.1f forward (%s)",s.kind,right,forward,reason))
                if reason=="solid obstruction" then return nil,"No clear spot for the "..s.kind.." on the door side",true end
                return nil,"Camp: "..reason
            end
            if s.kind=="chair" then a.slot=#chairs+1;chairs[a.slot]=a end
            if s.kind=="fire" then
                if not addRing(items,a,hdg) then return nil,"Find level ground for the stone ring",true end
            else table.insert(items,a) end
            if s.kind=="cooler" then a.deck=name==Deck.name;cooler=a elseif s.kind=="fire" then fire=a elseif s.kind=="grill" then grill=a end
        end
        -- The striped folding chair's forward axis is its back. Derive it from
        -- the actual fire position, so an older profile cannot reverse it.
        if fire then
            for _,chair in ipairs(chairs) do
                if chair.model==vise.mm3_64("prop_am_chair_fold_01a") then
                    chair.heading=math.atan2(chair.x-fire.x,fire.y-chair.y)+math.pi
                end
            end
        end
        return {rv=r.h,profile=r.profile,cooler=cooler,fire=fire,grill=grill,origin=r.o,dir=r.d,items=items,chairs=chairs,index=1,next=now}
    end
    local plan,msg,retry
    local offsets={{0,0},{1.3,0},{0,1.65},{1.3,1.65},{0,-1.45}}
    for i,v in ipairs(offsets) do
        if not restore or i==restore.layout then
        plan,msg,retry=layout(v[1],v[2])
        if plan then
            plan.layout=i
            plan.rvSite=restore
            plan.rebuilding=restore~=nil
            camp=plan
            log(string.format("Camp offset R=%.2f F=%.2f | %s | %s | %s",side*v[1],v[2],tostring(names.fire),tostring(names.grill),tostring(names.cooler)))
            if not restore then note("Setting up camp") end
            return
        end
        if not retry then break end
        end
    end
    if not restore then note(msg) else log("Saved RV campsite waiting: "..tostring(msg)) end
end
-- The ambient bonfire is a particle loop, never a gameplay fire. Keep its own
-- handle and stop only that effect when the pit disappears or camp is packed.
local core=vise.joaat("core")
local bonfire=vise.joaat("ent_amb_fire_bonfire")
local function stopFire(c)
    local fx=c.fx
    if fx then
        pcall(call,"GRAPHICS::STOP_PARTICLE_FX_LOOPED","i32,b->",fx,false)
        pcall(call,"GRAPHICS::REMOVE_PARTICLE_FX","i32,b->",fx,false)
        c.fx=nil
    end
end
local function glow(c,now)
    if not c.ready or c.packing or c.out then return end
    local a=c.fire
    if not a then return end
    if not same(a.h,a.model) then stopFire(c);return end
    if c.fx and now>=(c.checkFx or 0) then
        c.checkFx=now+2
        if call("GRAPHICS::DOES_PARTICLE_FX_LOOPED_EXIST","i32->b",c.fx)==false then c.fx=nil end
    end
    if not c.fx and now>=(c.retry or 0) and (c.attempts or 0)<6 then
        c.retry=now+1
        c.attempts=(c.attempts or 0)+1
        if call("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED","u32->b",core)==true then
            call("GRAPHICS::USE_PARTICLE_FX_ASSET","u32->",core)
            local fx=call("GRAPHICS::_START_PTFX_LOOPED_AT_COORD","u32,v3,v3,f32,b,b,b,b,i32->i32",
                bonfire,a.x,a.y,a.floor+(a.ring and .025 or .18),0,0,0,.48,false,false,false,false,0)
            if finite(fx) and fx>0 then c.fx=fx;log("Ambient bonfire started") end
        else call("STREAMING::REQUEST_NAMED_PTFX_ASSET","u32->",core) end
    end
    local flicker=18+math.sin(now*7.3)*2+math.sin(now*15.9)*1.2+math.sin(now*21.8)*.7
    call("GRAPHICS::DRAW_LIGHT_WITH_RANGE","v3,i32,i32,i32,f32,f32->",a.x,a.y,a.floor+.57,255,126,49,4.2,flicker)
end
local function pack(message,manual)
    if not camp or camp.packing then return end
    if manual and camp.rvSite and not BC.erase(camp.rvSite) then
        return note("Could not save pack-up. Try again")
    end
    if manual and camp.fixed and camp.record and not BC.erase(camp.record) then
        return note("Camp save unavailable. Try packing again")
    end
    stopFire(camp)
    camp.packing=true;camp.next=0
    if camp.rvSite and not manual then
        BC.retrySite=clock()+5
        log("Clearing RV props | "..message)
    elseif camp.fixed and camp.record and not manual then
        BC.retrySite=clock()+4
        log((camp.gear and "Equipment retained | " or "Tent site retained | ")..message)
    else note(message) end
end
local function claim(a)
    local h=find(a,a.display and .045 or .19)
    if not h then return end
    local p=pos(h)
    if not p or dist(a,p)>.20 then return end
    a.h=h;a.asked=nil
    return h
end
-- The deck can returned a distinct entity from the ice box. Use local
-- offsets on our own box only, with no physics or grants on the display.
do
    local layout={
        {"prop_am_soda_ecola_can_01a", .04,-.13,.35},
        {"prop_am_soda_ecola_can_01a",-.10, .16,.35},
        {"prop_am_soda_ecola_can_01a", .11, .12,.34},
        {"prop_am_beer_pindayho_bottle_02a",-.09,-.22,.265},
        {"prop_am_water_raine_bottle_01a",-.07,-.01,.27}
    }
    function Deck.stock(c,now)
        local box=c.cooler
        if not box or not box.anchored or not same(box.h,box.model) then return end
        if c.hull and not (c.display and c.display.wait) and not BC.gear.stationary(c) then return end
        local s=c.display
        if not s then
            local p=pos(box.h)
            if not p or dist(box,p)>1.45 then c.stockDone=true;return end
            -- Some versions may already stream the loose props with the box.
            if find({x=p.x,y=p.y,z=p.z+.36,model=vise.mm3_64(layout[1][1])},.5) then
                log("Cooler already contains eCola");c.stockDone=true;return
            end
            s={i=1,items={}}
            c.display=s
        end
        local entry=layout[s.i]
        if not entry then c.stockDone=true;log("Cooler display placed: "..#s.items);return end
        if s.wait then
            local a=s.wait
            if claim(a) then
                s.wait=nil
                s.i=s.i+1
                if c.hull then
                    if BC.gear.link(a.h,box.h,{x=entry[2],y=entry[3],z=entry[4]},0) then a.anchored=true
                    else call("OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(a.h));a.h=nil end
                elseif sent("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",a.h,false,false,false)
                    and sent("ENTITY::FREEZE_ENTITY_POSITION","h,b->",a.h,true) then a.anchored=true
                else call("OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(a.h)) end
            elseif now-a.asked>4 then c.stockDone=true;log("Cooler display timed out") end
            return
        end
        local m=vise.mm3_64(entry[1])
        if call("STREAMING::IS_MODEL_VALID","u64->b",m)~=true then s.i=s.i+1;return end
        local a=vec(call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",box.h,entry[2],entry[3],entry[4]))
        local p=pos(box.h)
        if not a or not p or dist(a,p)>.56 or a.z-p.z<.15 then c.stockDone=true;return end
        a.model=m;a.display=true
        if find(a,.10) or call("VISE::_CREATE_OBJECT","u64,v3,b->i32",m,a.x,a.y,a.z,false)~=1 then
            s.i=s.i+1;return
        end
        a.asked=now
        s.wait=a
        table.insert(s.items,a)
    end
end

local function cleanup(c,now,unloading)
    if c.display then
        for _,a in ipairs(c.display.items) do table.insert(c.items,a) end
        c.display=nil
    end
    local pending=false
    for _,a in ipairs(c.items) do
        if a.asked and not claim(a) then
            if now-a.asked<90 then pending=true else a.asked=nil;log("Expired unreturned equipment request") end
        end
        if a.h then
            if not same(a.h,a.model) then a.h=nil
            elseif (a.tries or 0)<5 or unloading then
                if a.anchored then
                    pcall(sent,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",a.h,false)
                    a.anchored=nil
                end
                call("OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(a.h))
                a.tries=(a.tries or 0)+1
                pending=true
            else
                note("Some equipment could not be cleared")
                a.h=nil
            end
        end
    end
    if not pending then camp=nil;log("Camp cleanup finished") end
    c.next=now+.35
end
local function campTick(now)
    local c=camp
    if not c or now<c.next then return end
    if c.packing then
        if Seat.active then return end
        return cleanup(c,now,false)
    end
    local rv=c.rv
    if c.fixed then
        if vise.story.is_mission_active()~=false then return pack("Packing camp") end
        if c.hull and not BC.gear.follow(c) then return pack("Deck cooler unavailable") end
        if c.ready and c.gear and not anchoredCamp(c) then return pack("Equipment moved") end
        if c.tent and c.tent.anchor and not anchoredCamp(c) then return pack("Tent moved. Packing camp") end
        if not c.ready then
            if c.gear then
                if not BC.gear.builder(c) then return pack("Equipment setup interrupted") end
            elseif c.restoring then
                if not BC.canReturn(c.origin,85,c.builder) then return pack("Return interrupted") end
            elseif not BC.builder(c) then return pack("Setup cancelled") end
        end
    else
    local p=same(rv,c.profile.model) and pos(rv)
    local d=p and vec(call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",rv))
    if c.rvSite and p and d and (dist(p,c.origin)>.6 or dist(d,c.dir)>.12) then
        BC.erase(c.rvSite)
    end
    if not p or not d or dist(p,c.origin)>.6 or dist(d,c.dir)>.12 or vise.story.is_mission_active()~=false then
        return pack("Packing camp")
    end
    end
    local a=c.items[c.index]
    if not a then
        for _,placed in ipairs(c.items) do
            if not same(placed.h,placed.model) then return pack("Camp equipment missing. Packing up") end
        end
        if c.ready and not c.stockDone then
            local ok,err=pcall(Deck.stock,c,now)
            if not ok then c.stockDone=true;log("Cooler display unavailable: "..tostring(err)) end
        end
        c.ready=true;c.next=now+(c.stockDone and .40 or .055);return
    end
    if not c.fixed and not parked(rv,c.rebuilding) then return pack("Setup cancelled") end
    c.next=now+.035
    if not a.asked then
        -- Recheck the whole footprint once. Neighbouring stones would trip
        -- the normal 1.05 m exclusion radius after the first one is placed.
        if not c.hull and (not a.center or a.first) then
            if c.fixed and not BC.dry(a.center or a) then return pack("Ground no longer dry") end
            local free,reason=clear(a.center or a)
            if not free then return pack("Setup stopped: "..a.kind.." / "..reason) end
        end
        if a.center and find(a,.21) then return pack("Stone position blocked") end
        local queued=call("VISE::_CREATE_OBJECT","u64,v3,b->i32",a.model,a.x,a.y,a.z,false)
        if queued~=1 then return pack("Equipment request failed") end
        a.asked=now
    elseif claim(a) then
        if c.hull then
            if not BC.gear.link(a.h,c.hull,c.gear[1],a.heading) then return pack("Could not secure deck cooler") end
            a.anchored=true
        elseif not sent("ENTITY::SET_ENTITY_HEADING","h,f32->",a.h,a.heading)
            or call("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY","h,b,b->b",a.h,false,false)~=true then
            return pack("Could not place equipment")
        end
        if not c.hull and (c.gear or a.kind=="cooler" or a.kind=="tent") then
            local ok,frozen=pcall(sent,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",a.h,true)
            a.anchored=ok and frozen
            if not a.anchored then log("Cooler anchor unavailable") end
        end
        if a.slot or a.kind=="tent" or c.gear then a.anchor=pos(a.h) end
        if c.gear and (not a.anchor or not a.anchored) then return pack("Equipment could not be secured") end
        if a.kind=="tent" and (not a.anchor or not a.anchored) then return pack("Tent could not be secured") end
        if a.first then a.center.h=a.h;a.center.ring=true end
        c.index=c.index+1
        if c.index>#c.items then
            c.ready=true
            if c.gear then
                c.setup=nil
                if c.hull and not BC.gear.follow(c) then return pack("Check cooler attachment") end
                return BC.gear.done(c)
            elseif not c.fixed then
                if c.rebuilding then
                    c.rebuilding=nil
                    log("Saved RV campsite restored")
                else
                    local ok,why=pcall(BC.rememberRV,c)
                    if not ok then log("Camp save error "..tostring(why)) end
                    note(c.rvSite and "Campsite deployed and saved" or "Campsite deployed for this session")
                end
            elseif c.restoring then
                c.restoring=nil
                log("Tent site restored")
            elseif BC.remember(c) then
                note(c.fire and "Campsite ready" or "Tent pitched")
            else note("Camp ready but not saved. Stay nearby") end
        end
    elseif now-a.asked>10 then
        return pack("Setup timed out. Clearing equipment")
    end
end
-- A slot hash cannot establish a tow joint. Only a native, exact pair counts.
local job
local Tow=(function()
    local M={}
    local names={"trailercar","trailermotorbike","trailersmall","trailerbox","trailerboats1","voyager"}
    local function paired(rv)
        local buf=buffer.create(16)
        if call("VEHICLE::GET_VEHICLE_TRAILER_VEHICLE","h,buf->b",rv,buf)==true then
            local h=buffer.tostring(buf)
            if same(h) then return h end
        end
    end
    local function extent(model,front)
        local lo,hi=buffer.create(16),buffer.create(16)
        if not sent("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",model,lo,hi) then return end
        local y=front and buffer.readf32(hi,4) or -buffer.readf32(lo,4)
        if finite(y) and y>.5 and y<13 then return y end
    end
    local function aligned(r,h,model)
        local p,d=pos(h),vec(call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
        if not p or not d or math.abs(d.z)>.15 or math.abs(p.z-r.o.z)>1.25
            or d.x*r.d.x+d.y*r.d.y<.965 then return false end
        local a,b=extent(r.profile.model,false),extent(model,true)
        if not a or not b then return false end
        local dx,dy=p.x+d.x*b-r.o.x,p.y+d.y*b-r.o.y
        local gap=-(dx*r.d.x+dy*r.d.y)-a
        local lateral=dx*r.d.y-dy*r.d.x
        log(string.format("Trailer tongue gap %.2fm offset %.2fm",gap,lateral))
        return gap>=-.65 and gap<=1.35 and math.abs(lateral)<=.68
    end
    local function clear(h)
        local up=call("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)
        return stopped(h) and finite(up) and up>.965
            and call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
            and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO
    end
    function M.choice(r)
        if not r.profile.features.hitch then return "Hitch unavailable" end
        local connected=call("VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER","h->b",r.h)
        if connected==true then
            local h=paired(r.h)
            if not h or not clear(h) or call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)~=true then
                return "Check trailer connection"
            end
            return "Uncouple trailer",{h=h,model=call("ENTITY::GET_ENTITY_MODEL","h->u64",h),remove=true}
        end
        if connected~=false then return "Towing unavailable" end
        local target
        for _,name in ipairs(names) do
            local model=vise.mm3_64(name)
            local h=call("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",r.p.x,r.p.y,r.p.z,15,model,0)
            if h~=r.h and same(h,model) and clear(h) and call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)==false
                and aligned(r,h,model) then
                if target then return "Multiple trailers nearby" end
                target={h=h,model=model,remove=false}
            end
        end
        if target then return "Couple trailer",target end
        return "Align trailer behind RV"
    end
    function M.start(r,action,now)
        local _,fresh=M.choice(r)
        if not fresh or fresh.h~=action.h or fresh.model~=action.model or fresh.remove~=action.remove then
            return note("Trailer changed. Check alignment")
        end
        local side=(r.p.x-r.o.x)*r.d.y-(r.p.y-r.o.y)*r.d.x
        if math.abs(side)<.85 or not stopped(r.ped) then return note("Stand still at a rear corner") end
        local ok
        if fresh.remove then ok=sent("VEHICLE::DETACH_VEHICLE_FROM_TRAILER","h->",r.h)
        else ok=sent("VEHICLE::ATTACH_VEHICLE_TO_TRAILER","h,h,f32->",r.h,fresh.h,1.6) end
        if not ok then return note("Trailer command unavailable") end
        job={h=r.h,profile=r.profile,ped=r.ped,p=r.p,target=fresh,deadline=now+3,next=now+.15}
        note(fresh.remove and "Checking release" or "Checking trailer connection")
    end
    function M.tick(now)
        local j=job
        if not j or now<j.next then return end
        j.next=now+.12
        local t=j.target
        if not same(j.h,j.profile.model) or not same(t.h,t.model) then
            job=nil;return note("Trailer connection unknown")
        end
        local a=call("VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER","h->b",j.h)
        local b=call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",t.h)
        if (t.remove and a==false and b==false) or (not t.remove and a==true and b==true and paired(j.h)==t.h) then
            if j.matched then job=nil;return note(t.remove and "Trailer released" or "Trailer connected") end
            j.matched=true
        else j.matched=nil end
        if now>=j.deadline then
            job=nil
            log("Trailer readback rv="..tostring(a).." trailer="..tostring(b))
            note(t.remove and "Release unconfirmed" or "Coupling unconfirmed. Check hitch")
        end
    end
    return M
end)()

local menu,door,armed,scanAt=nil,nil,nil,0
local openRows={{"tri","Open trunk"}}
local gearRows={{"tri","Trunk options"}}
Voyager.rows={{"tri","Campsite options"}}
local rearRows={{"tri","Rear options"}}
local function close()
    if menu then pcall(Menu.close);menu=nil end
end
-- Deliberate one-shot panel control from behind the RV. Never hold the
-- door by force, timer or repeated commands while someone is in the steps.
local function sideChoice(r)
    local h,id=r.h,r.profile.doors.side
    if not r.profile.features.side or not id or id==r.profile.doors.rear
        or call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)~=1
        or call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,id)~=true
        or call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",h,id)~=false then return end
    local a=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,id)
    if not finite(a) or a<0 or a>1.02 then return end
    if a<=.001 then return "sideOpen" end
    return "sideClose"
end
local function sideDoor(r,action)
    if sideChoice(r)~=action or not stopped(r.ped) or not parked(r.h) then return note("Check the side door") end
    local n=call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",r.h)
    if not finite(n) or n<0 or n>15 or n%1~=0 then return note("Check the seats") end
    for seat=-1,n-1 do
        if call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",r.h,seat)~=true then return note("Empty the RV first") end
    end
    local e=r.profile.entry.anchor
    for _,right in ipairs({e.x-.65,e.x+.15}) do
        local x=r.o.x+r.d.y*right+r.d.x*e.y
        local y=r.o.y-r.d.x*right+r.d.y*e.y
        if call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",x,y,r.o.z+e.z+1,.94,
            false,true,true,true,false,r.h,false)~=false then return note("Clear the side steps") end
    end
    local id=r.profile.doors.side
    if action=="sideOpen" then
        if sent("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",r.h,id,false,false) then
            return note("Opening side door. Walk in when clear")
        end
    elseif sent("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",r.h,id,false) then
        return note("Closing side door")
    end
    note("Check the side door")
end
function Journey.begin(r,action,now)
    if Journey.fade or not stopped(r.ped) or not parked(r.h) or not Cook or not Cook.handsFree(r.ped)
        or Serving.occupied(r.ped) then return note("Stop and free your hands first") end
    Journey.fade={ped=r.ped,h=r.h,p=r.p,o=r.o,profile=Journey,side=true,at=now,action=action,
        check=Fleet.restStart(r.ped,action=="wash" and "wash" or "sleep")}
end
function Journey.draw(now)
    local t=Journey.fade
    if not t or now<t.at or now-t.at>2 then return end
    local alpha=t.done and math.max(0,1-math.max(0,now-t.done-.20)/.36) or math.min(1,(now-t.at)/.32)
    local w,h=vise.ui.viewport_size()
    if finite(w) and finite(h) and w>0 and h>0 then
        vise.ui.draw_rect(0,0,w,h,0,0,0,alpha,0)
        if alpha==1 then t.black=now end
    end
end
function Journey.tick(now)
    local t=Journey.fade
    if t.done then
        if t.back and not BC.restValid(t) then Journey.fade=nil;return note("Camp action interrupted") end
        if now-t.done>=.6 or now<t.done then
            Journey.fade=nil
            if now<t.done or now-t.done>=2 then return note("Journey action unconfirmed") end
            if t.hour then
                local h=call("CLOCK::GET_CLOCK_HOURS","->i32")
                local m=call("CLOCK::GET_CLOCK_MINUTES","->i32")
                if finite(h) and finite(m) and (h*60+m-t.hour*60-t.minute)%1440<=3 then
                    Fleet.restFinish(t.check)
                    note(string.format("Woke at %02d:%02d",t.hour,t.minute))
                else note("Wake time unconfirmed") end
            elseif t.clean then Fleet.restFinish(t.check);note("Freshened up") end
        end
        return
    end
    local r
    if t.back then
        if not BC.restValid(t) or now<t.at or now-t.at>1.2 then
            Journey.fade=nil;return note("Camp action cancelled")
        end
    else
    r=current(t)
    if not r or r.profile~=Journey or not stopped(t.ped) or dist(t.p,r.p)>.20 or dist(t.o,r.o)>.10
        or not Cook.handsFree(t.ped) or Serving.occupied(t.ped) or now<t.at or now-t.at>1.2 then
        Journey.fade=nil;return note("Journey action cancelled")
    end
    end
    if not t.black or now-t.black>.2 then return end
    t.done=now
    if t.action=="wash" then
        local a=sent("PED::CLEAR_PED_BLOOD_DAMAGE","h->",t.ped)
        local b=sent("PED::CLEAR_PED_ENV_DIRT","h->",t.ped)
        t.clean=a and b
        if not t.clean then note("Cleaning unconfirmed") end
        return
    end
    local h=call("CLOCK::GET_CLOCK_HOURS","->i32")
    local m=call("CLOCK::GET_CLOCK_MINUTES","->i32")
    if not finite(h) or not finite(m) or h<0 or h>=24 or m<0 or m>=60
        or call("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return note("Sleep unavailable") end
    local dest,minute=7,0
    if t.action=="six" or t.action=="eight" then
        dest,minute=(h+(t.action=="six" and 6 or 8))%24,m
    elseif t.action=="noon" then dest=12
    elseif t.wakeHour then
        dest,minute=t.wakeHour,t.wakeMinute
        if t.contextWake and (h>=3 and h<12 and 12 or 7)~=dest then return note("Choose the new wake time") end
    end
    if dest==h and minute==m then return note("Already at wake time") end
    if sent("CLOCK::ADVANCE_CLOCK_TIME_TO","i32,i32,i32->",dest,minute,0) then
        t.hour,t.minute=dest,minute
    else note("Sleep time unconfirmed") end
end
local function show(r,now)
    if not okMenu then return note("Rear menu unavailable") end
    if r.side and r.profile==Journey then
        local rows={"Sleep","Freshen up"}
        local choices={"sleep","wash"}
        if r.panel and r.angle>.04 then rows[3],choices[3]="Close side door","journeyClose" end
        if Menu.open(rows,{stay_open=false})~=true then return note("Journey menu unavailable") end
        menu={profile=Journey,h=r.h,ped=r.ped,p=r.p,side=true,at=now,choices=choices}
        return
    end
    local valid,label,action=true,"Hatch",nil
    if r.profile~=Voyager then valid,label,action=pcall(Tow.choice,r) end
    if not valid then log(label);label,action="Towing unavailable",nil end
    local campText,choice="Deploy campsite","deploy"
    if not r.profile.features.camp then campText,choice="Campsite unavailable",nil
    elseif not camp and BC.rvPending then
        if BC.rvPending.rvId==r.profile.id then
            campText,choice="Pack up saved RV camp",{savedCamp=BC.rvPending}
        else campText,choice="Camp in use",nil end
    elseif not camp and BC.savedSite then campText,choice="Pack up tent first",nil
    elseif camp then
        if camp.rv~=r.h then campText,choice="Camp in use",nil
        elseif camp.packing then campText,choice="Packing camp",nil
        elseif camp.ready then campText,choice="Pack up campsite","pack"
        else campText,choice="Cancel setup","pack" end
    end
    local rows={{text=campText,enabled=choice~=nil},{text=label,enabled=action~=nil}}
    local choices={[1]=choice,[2]=action}
    if r.profile==Journey or r.profile==Voyager then
        rows[2],choices[2]=nil,nil
    end
    if not r.direct then
        rows[3]="Close trunk"
        choices[3]="shut"
    end
    local ok,side=pcall(sideChoice,r)
    if ok and side then
        rows[#rows+1]=side=="sideOpen" and "Open side door" or "Close side door"
        choices[#rows]=side
    end
    if Menu.open(rows,{stay_open=false})~=true then return note("Rear menu unavailable") end
    menu={profile=r.profile,h=r.h,ped=r.ped,p=r.p,at=now,choices=choices}
    log((r.direct and "Rear options: " or "Trunk menu: ")..campText.." | "..label)
end
local function choose(r,action,now)
    if r.profile==Journey and r.side then
        if action=="journeyClose" then
            if r.panel and r.angle>.04 and parked(r.h) and stopped(r.ped) then
                sent("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",r.h,r.panel,false)
            end
            return
        elseif action=="sleep" then
            local rows={"Until 7 AM","Until noon","Sleep for 6 hours","Sleep for 8 hours","Back"}
            if Menu.open(rows,{stay_open=false})==true then
                menu={profile=Journey,h=r.h,ped=r.ped,p=r.p,at=now,
                    choices={"morning","noon","six","eight","rear"},sleep=true,side=true}
            else note("Sleep menu unavailable") end
            return
        elseif action=="rear" then return show(r,now)
        elseif action=="wash" or action=="six" or action=="eight" or action=="morning" or action=="noon" then
            return Journey.begin(r,action,now)
        end
    end
    if action=="sideOpen" or action=="sideClose" then
        sideDoor(r,action)
    elseif action=="shut" and not r.direct then
        local check=frame(r.h,r.ped,r.p)
        if not check or check.direct or check.angle<=.03 then return end
        if sent("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",r.h,r.profile.doors.rear,false) then
            door={profile=r.profile,h=r.h,p=r.p,ped=r.ped,at=now,closing=true}
        else note("Trunk would not close") end
    elseif action=="deploy" and r.profile.features.camp and not camp then
        if r.profile==Voyager and not frame(r.h,r.ped,r.p) then return note("Face the storage hatch to set up camp") end
        if BC.savedSite then return note("Pack up your tent first") end
        deploy(r,now)
    elseif action=="pack" and camp and camp.rv==r.h then pack("Packing camp",true)
    elseif type(action)=="table" and action.savedCamp and not camp then
        if BC.erase(action.savedCamp) then note("RV campsite packed") else note("Check campsite again") end
    elseif type(action)=="table" then
        Tow.start(r,action,now)
    end
end
if vise.exports and vise.exports.provide then
    vise.exports.provide("rolling_home.fridge.models.v1",function() return Serving.models() end)
    vise.exports.provide("rolling_home.fridge.hand.v1",function(ped,name,source)
        local cabin=source=="voyager"
        if cabin and name=="status" then return Serving.cabinState(ped) end
        if not name then return Serving.occupied(ped) end
        if not Cook or Cook.active() or Seat.active or menu or job or door or Deck.open() then
            return false,"Finish the current action first"
        end
        return Serving.start(ped,name,nil,clock(),nil,nil,nil,cabin)
    end)
end
function Brew.draw(now)
    local b=Brew.fade
    if not b or now<b.at or now-b.at>3.25 then return end
    local a=b.out and b.opacity*math.max(0,1-(now-b.out)/.35) or math.min(1,(now-b.at)/.30)
    local w,h=vise.ui.viewport_size()
    if finite(w) and finite(h) and w>0 and h>0 then
        vise.ui.draw_rect(0,0,w,h,0,0,0,a,0)
        if a==1 then b.black=now end
    end
end
if Cook then
    function Cook.brew(r,now,receipt)
        Brew.fade={h=r.h,ped=r.ped,p=r.p,at=now,receipt=receipt}
    end
end
function Brew.tick(now)
    local b=Brew.fade
    if b.out then
        if now<b.out or now-b.out>.36 then Brew.fade=nil end
        return
    end
    local function reveal(msg)
        b.out,b.opacity=now,math.max(0,math.min(1,(now-b.at)/.30))
        if b.requested and Serving.cup(b.ped)=="pending" then Serving.close() end
        if msg then note(msg) end
    end
    if now<b.at or now-b.at>2.7 then return reveal() end
    if b.requested and Serving.cup(b.ped)~="pending" then
        if not b.check then b.check=now end
        if Serving.cup(b.ped)=="held" or now-b.check>.65 then return reveal() end
        return
    end
    local p=call("PLAYER::PLAYER_PED_ID","->h")==b.ped and same(b.ped) and pos(b.ped)
    local r=p and Brew.near(b.ped,p)
    if not r or r.h~=b.h or dist(p,b.p)>.25 or not stopped(b.ped)
        or vise.story.is_mission_active()~=false or not Cook.handsFree(b.ped)
        or call("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return reveal("Coffee cancelled") end
    Food.block()
    if not b.black or now-b.black>.2 then
        if now-b.at>1 or b.requested then return reveal("Coffee fade unavailable") end
        return
    end
    if not b.requested then
        if campBusy(b.ped) then return reveal("Free your hands first") end
        local ok,why=Serving.start(b.ped,"Coffee",b.receipt,now,nil,nil,nil,camp and camp.fixed)
        if not ok then return reveal(why) end
        b.requested=true
    end
end
-- Backcountry: one fixed tent site per story save. RV deployments remain vehicle-bound.
local function initBackcountry()
    local function read(n,s,...)
        local ok,a,b,c=pcall(call,n,s,...)
        if ok then return a,b,c end
        return nil
    end
    -- One purchase per story save. Inventory registration is optional.
    BC.offer={label="Camp Kit",price=250,spec="weaponspec_tool_rh_kit_default"}
    local KIT=BC.offer.spec
    local kit=vise.joaat(KIT)
    -- Use the single shared identity used by the installed test_custom_weapon_mod.
    -- 0x4158F427 may have an orphaned UI row from a failed named registration.
    local toolName=KIT
    local toolId=vise.joaat(toolName)
    BC.reserveName="weaponspec_tool_otg_tent_default"
    BC.reserveId=0x469780CC
    local function isKit(id) return id==toolId or (BC.reserveReady==true and id==BC.reserveId) end
    local binoculars="weaponspec_tool_binoculars_default"
    local function kitLog(msg) log("Camp Kit | "..msg) end
    local rod=0xCCCA787D
    local function selected(ped) return read("WEAPON::GET_SELECTED_PED_WEAPON","h->u32",ped) end
    local function phone()
        local api=vise.gameui and vise.gameui.phone
        return api and api.is_open and api.is_open()
    end
    local function actor()
        if vise.story.is_mission_active()~=false or phone() then return end
        local ped=read("PLAYER::PLAYER_PED_ID","->h")
        if not same(ped) or read("PED::IS_PED_ON_FOOT","h->b",ped)~=true
            or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false
            or read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)~=false
            or read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)~=false
            or read("PED::IS_PED_SWIMMING","h->b",ped)~=false
            or read("PED::IS_PED_FALLING","h->b",ped)~=false
            or read("PED::IS_PED_RAGDOLL","h->b",ped)~=false
            or read("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
            or read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true
            or read("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)~=false
            or read("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)~=false
            or not BC.gear.still(ped) or selected(ped)==rod then return end
        local p=pos(ped)
        if not p then return end
        return {ped=ped,p=p}
    end
    local function free(r)
        if not r or not Cook or Serving.busy() then return false end
        local state=Serving.cabinState(r.ped)
        if state=="free" then return Cook.handsFree(r.ped) end
        -- The equipped tool itself may be reported as a held entity. A separate
        -- carried object, active sip, or different tool still blocks setup.
        if not BC.registered or (state~="held" and state~="carrying")
            or not isKit(selected(r.ped)) or Deck.occupied(r.ped) then return false end
        local tool=read("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX","h,i32->h",r.ped,0)
        if not same(tool) then return false end
        local held=read("PED::_GET_CURRENTLY_HELD_ENTITY","h->h",r.ped)
        local carried=read("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","h->h",r.ped)
        return (held==ZERO or held==tool) and (carried==ZERO or carried==tool)
            and (held==tool or carried==tool)
    end
    local function wet(x,y,z)
        local out=buffer.create(4)
        local w=read("WATER::GET_WATER_HEIGHT_NO_WAVES","v3,buf->b",x,y,z+2,out)
        if w==false then return false end
        if w==true then
            local level=buffer.readf32(out,0)
            if finite(level) then return level end
        end
    end
    local function shallow(r)
        if read("ENTITY::IS_ENTITY_IN_WATER","h->b",r.ped)~=true then return false end
        local p=r.p
        local z=ground(p.x,p.y,p.z+.65)
        local w=wet(p.x,p.y,p.z)
        return finite(z) and finite(w) and w-z>=.025 and w-z<=.83 and p.z>=w-.10 and p.z-z<1.55
    end
    function BC.dry(a)
        local w=wet(a.x,a.y,a.floor)
        return w==false or finite(w) and w<a.floor-.08
    end
    local function dryPed(r)
        if read("ENTITY::IS_ENTITY_IN_WATER","h->b",r.ped)~=false
            or read("ENTITY::IS_ENTITY_IN_AIR","h->b",r.ped)~=false then return false end
        local z=ground(r.p.x,r.p.y,r.p.z+.6)
        return z and r.p.z-z>=.25 and r.p.z-z<1.5 and BC.dry({x=r.p.x,y=r.p.y,floor=z})
    end
    -- Only the last vehicle used can supply equipment. No nearby-boat scan.
    local smallCraft={["0X590417B30B283C70"]=true} -- vise-validate: model-hash
    for _,name in ipairs({"kayak","seashark","inflatableflamingo","inflatabletowring"}) do
        local ok,key=pcall(vise.mm3_64,name)
        if ok and type(key)=="string" then smallCraft[key:upper()]=true end
    end
    local function boatReady(h,m)
        if read("VEHICLE::_IS_THIS_MODEL_A_JETSKI","u64->b",m)~=false
            or read("ENTITY::IS_ENTITY_DEAD","h->b",h)~=false
            or read("ENTITY::IS_ENTITY_ATTACHED","h->b",h)~=false
            or read("VEHICLE::GET_IS_BOAT_CAPSIZED","h->b",h)==true
            or read("VEHICLE::_IS_BOAT_SINKING","h->b",h)==true then return false end
        local up=read("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)
        if not finite(up) or up<.75 then return false end
        -- Anchored craft can bob. Measure travel along the surface, not heave.
        local x,y=read("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",h,-1)
        if not finite(x) or not finite(y) then return stopped(h) end
        local maxSpeed=read("VEHICLE::IS_BOAT_ANCHORED","h->b",h)==true and .95 or .35
        return x*x+y*y<=maxSpeed*maxSpeed
    end
    local function vehicle(r,trace,loose)
        local h=read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
        if not same(h) then return end
        local q=pos(h)
        if not q then return end
        if loose then
            if (q.x-r.p.x)^2+(q.y-r.p.y)^2>400 or math.abs(q.z-r.p.z)>8 then return end
        elseif dist(q,r.p)>20 then return end
        local m=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
        if type(m)~="string" or smallCraft[m:upper()] then return end
        if read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)~=ZERO then return end
        if read("VEHICLE::IS_THIS_MODEL_A_BOAT","u64->b",m)==true then
            local ok=boatReady(h,m)
            if trace then kitLog(string.format("Shore boat %s %.1fm ready=%s",m,dist(q,r.p),tostring(ok))) end
            if ok then return {h=h,m=m,boat=true,x=q.x,y=q.y} end
            return
        end
        if (loose or dist(q,r.p)<=12) and stopped(h)
            and read("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)==true
            and read("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
            and read("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",m)==true then
            return {h=h,m=m}
        end
    end
    local function supplied(r,v)
        local live=v and vehicle(r)
        if not live or live.h~=v.h or live.m~=v.m or live.boat~=v.boat then return false end
        return not v.boat or (live.x-v.x)^2+(live.y-v.y)^2<=2.5^2
    end
    function BC.builder(c)
        local r=actor()
        return r and r.ped==c.builder and dist(r.p,c.origin)<.80 and free(r)
            and (not c.supply or supplied(r,c.supply))
    end
    local function size(name)
        local hash=vise.mm3_64(name)
        if read("STREAMING::IS_MODEL_VALID","u64->b",hash)~=true then return end
        local lo,hi=buffer.create(16),buffer.create(16)
        read("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",hash,lo,hi)
        local function length(i)
            local a,b=buffer.readf32(hi,i),buffer.readf32(lo,i)
            if finite(a) and finite(b) and a>b and a-b<10 then return a-b end
        end
        return length(0),length(4),length(8)
    end
    local chairs={"prop_am_chair_camping_01a","prop_am_chair_camping_02a","prop_am_chair_fold_01a"}
    local function compact()
        local best,area
        for i=1,2 do
            local w,d,h=size(chairs[i])
            if w and d and h then
                log(string.format("Backcountry chair %d %.2f x %.2f x %.2f",i,w,d,h))
                if not area or w*d<area then best,area=i,w*d end
            elseif not best and read("STREAMING::IS_MODEL_VALID","u64->b",vise.mm3_64(chairs[i]))==true then best=i end
        end
        return best or 3
    end
    -- Only numbers and flags cross the save boundary. Never persist object,
    -- player or supply vehicle handles, or grant provisions during restoration.
    local siteKey="Off the Grid tent site v1"
    local function encode(c)
        local o=c.origin
        return string.format("1,%.4f,%.4f,%.4f,%.7f,%.7f,%d,%d,%d,%d",
            o.x,o.y,o.z,c.dx,c.dy,c.chairStyle or 0,c.cooler and 1 or 0,
            c.grill and 1 or 0,c.out and 1 or 0)..(c.record and c.record.rack or "")
    end
    local function snapshot()
        local api=vise.gameui
        if not api or not api.save_get or not api.save_set then return end
        local ok,g,v,err=pcall(api.save_get,siteKey)
        if not ok or err or not finite(g) or (v~=nil and type(v)~="string") then return end
        if not v or v=="" or v=="none" then return {gen=g,token=v or ""} end
        if #v>320 then return end
        if v:sub(1,3)=="G1," then return BC.gear.decode(g,v) end
        -- Share the one campsite slot. Never change a dealer receipt or tent stash.
        if v:sub(1,3)=="R1," then
            local id,receipt,layout,x,y,z,dx,dy=v:match(
                "^R1,([a-z]+),(%d+),([1-5]),([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+)$")
            local p=vec(tonumber(x),tonumber(y),tonumber(z))
            local d=vec(tonumber(dx),tonumber(dy),0)
            if not p or not d or math.abs(d.x*d.x+d.y*d.y-1)>.08 or #receipt>9
                or (id~="journey" and id~="trotter" and id~="moocher") then return end
            return {gen=g,token=v,p=p,dir=d,rvId=id,receipt=tonumber(receipt),layout=tonumber(layout)}
        end
        local layout,rack=v:match("^([^|]+)(.*)$")
        if not layout or #layout>120 then return end
        if rack~="" and not (Cook and Cook.kit and Cook.kit.validRack and Cook.kit.validRack(rack)) then return end
        local x,y,z,u,w,style,box,grill,out=layout:match(
            "^1,([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+),([%d.%-]+),([0-3]),([01]),([01]),([01])$")
        local p=vec(tonumber(x),tonumber(y),tonumber(z))
        local dx,dy=tonumber(u),tonumber(w)
        if not p or math.abs(p.x)>50000 or math.abs(p.y)>50000 or math.abs(p.z)>5000
            or not finite(dx) or not finite(dy) or math.abs(dx*dx+dy*dy-1)>.12 then return end
        return {gen=g,token=v,rack=rack,p=p,dx=dx,dy=dy,style=tonumber(style),box=box=="1",grill=grill=="1",out=out=="1"}
    end
    BC.siteSnapshot=snapshot
    if vise.exports and vise.exports.provide then
        vise.exports.provide("off_the_grid.camp_clear.v1",function(id,h,gen)
            local st=snapshot()
            if not st or st.gen~=gen then return false end
            return st.rvId~=id and not (camp and camp.rv==h) and not (BC.rvPending and BC.rvPending.rvId==id)
        end)
    end
    local function matches(a,b)
        return a and b and a.gen==b.gen and a.token==b.token
    end
    local function update(old,value)
        if not matches(old,snapshot()) then return false end
        local ok,saved=pcall(vise.gameui.save_set,siteKey,old.gen,value)
        return ok and saved==true
    end
    function BC.remember(c)
        local value=encode(c)
        local expected=c.record or c.initial
        if not update(expected,value) then return false end
        c.record={gen=expected.gen,token=value,rack=expected.rack or ""}
        BC.rack=c.record.rack
        c.initial=nil
        BC.savedSite=true
        kitLog("Tent site saved "..value)
        return true
    end
    function BC.erase(record)
        if not update(record,"none") then return false end
        BC.savedSite=false;BC.rack=nil;BC.rvPending=nil
        kitLog(record.rvId and "RV site cleared" or "Tent site cleared by player")
        return true
    end
    local function ownedRV(id,pin,g)
        if not vise.exports or not vise.exports.call then return end
        local ok,h,receipt,gen=pcall(vise.exports.call,"off_the_grid.motorhome.v1",id,pin)
        if ok and gen==g and finite(receipt) and same(h) then return h,receipt end
    end
    function BC.rememberRV(c)
        if c.profile==Voyager then return end
        local old=snapshot()
        if not old or old.p then return end
        local id=c.profile.id
        local h,receipt=ownedRV(id,c.rv,old.gen)
        if h~=c.rv then return end
        local o,d=c.origin,c.dir
        local v=string.format("R1,%s,%d,%d,%.4f,%.4f,%.4f,%.7f,%.7f",id,receipt,c.layout,o.x,o.y,o.z,d.x,d.y)
        if not update(old,v) then return end
        c.rvSite={gen=old.gen,token=v,rvId=id,receipt=receipt}
        BC.savedSite=true;BC.rvPending=nil
        log("Saved RV campsite "..v)
    end
    function BC.canReturn(origin,radius,builder)
        if vise.story.is_mission_active()~=false or read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return end
        local ped=read("PLAYER::PLAYER_PED_ID","->h")
        if (builder and ped~=builder) or not same(ped)
            or read("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
            or read("INTERIOR::GET_INTERIOR_FROM_ENTITY","h->i32",ped)~=0 then return end
        local p=pos(ped)
        if p and dist(p,origin)<=radius and math.abs(p.z-origin.z)<25 then return ped,p end
    end
    local function pitch(r,full,box,grill,source,record)
        local function reject(reason)
            if not record then return note(reason) end
            if BC.lastBlock~=reason then kitLog("Waiting for saved site | "..reason);BC.lastBlock=reason end
        end
        if camp then return note("Pack your current camp first") end
        local initial=record or snapshot()
        if not initial then return note("Wait for your story save before pitching") end
        if not record and initial.p then return note("Pack your existing tent first") end
        if not record and (not free(r) or not dryPed(r) or read("INTERIOR::GET_INTERIOR_FROM_ENTITY","h->i32",r.ped)~=0) then return note("Stand outside on dry ground with free hands") end
        if not record and (box or grill) then
            if not supplied(r,source) then
                return note(source and source.boat and "Return to your stopped boat" or "Return to your parked vehicle")
            end
            if source.boat and (not full or not box or grill) then return note("Boats supply a campsite cooler only") end
        end
        local dx,dy=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
        if record then dx,dy=record.dx,record.dy end
        if not finite(dx) or not finite(dy) or dx*dx+dy*dy<.9 then return reject("Stand upright to pitch a tent") end
        local hdg=math.atan2(-dx,dy)
        local c={fixed=true,builder=r.ped,profile=BC.profile,origin=r.p,items={},chairs={},index=1,next=clock(),
            dx=dx,dy=dy,initial=initial,record=record,restoring=record~=nil,out=record and record.out or false,
            supply=(box or grill) and source or nil,stockDone=not box}
        local base=ground(r.p.x,r.p.y,r.p.z+.60)
        if not base or (record and (r.p.z-base<.20 or r.p.z-base>1.55)) then return reject("Find level ground") end
        local function point(x,y)
            local wx,wy=r.p.x+dy*x+dx*y,r.p.y-dx*x+dy*y
            local z=ground(wx,wy,base+1.8)
            if not z or math.abs(z-base)>.46 then return end
            local a={x=wx,y=wy,z=z+.66,floor=z,rv=r.ped}
            if BC.dry(a) then return a end
        end
        local function piece(kind,name,x,y,angle)
            local a=point(x,y)
            if not a then return nil,"Find dry, level ground for the "..kind end
            a.model,a.kind,a.heading=vise.mm3_64(name),kind,angle
            if read("STREAMING::IS_MODEL_VALID","u64->b",a.model)~=true then return nil,"Model unavailable for "..kind end
            local ok,reason=clear(a)
            if not ok then return nil,"Move to a clear spot for the "..kind.." ("..reason..")" end
            if kind=="tent" then
                local w,d=size(name)
                local sx,sy=math.max(1.0,(w or 2.3)/2),math.max(1.1,(d or 2.5)/2)
                log(string.format("Tent footprint %.2f x %.2f",2*sx,2*sy))
                if sx>2.3 or sy>2.1 then return nil,"Small tent dimensions unexpected" end
                -- Test the actual rotated footprint in the setup frame.
                local co,si=math.cos(angle-hdg),math.sin(angle-hdg)
                for _,u in ipairs({-1,0,1}) do for _,v in ipairs({-1,0,1}) do
                    if u~=0 or v~=0 then
                        local rx,fy=u*sx*.82,v*sy*.82
                        local q=point(x+rx*co-fy*si,y+rx*si+fy*co)
                        if not q or math.abs(q.floor-a.floor)>.18 then return nil,"Tent needs a flatter dry spot" end
                        q.kind,q.model=kind,a.model
                        if not clear(q) then return nil,"Clear the tent footprint" end
                    end
                end end
            end
            if kind=="fire" then
                if not addRing(c.items,a,hdg) then return nil,"Find level ground for the fire" end
                for _,stone in ipairs(c.items) do if stone.center and not BC.dry(stone) then return nil,"Move the fire farther from water" end end
            else c.items[#c.items+1]=a end
            return a
        end
        local why
        local tentX,tentY=0,full and 4.25 or 3.1
        local fireX,fireY=1.50,.90
        -- The small yellow tent has a side entrance on its local -X face.
        -- Keep the old pitch direction for a standalone tent.
        local turn=full and math.atan2(fireY-tentY,fireX-tentX) or 0
        c.tent,why=piece("tent","prop_am_camping_tent_s_01a",tentX,tentY,hdg+math.pi+turn)
        if not c.tent then return reject(why) end
        if full then
            c.fire,why=piece("fire",stones,fireX,fireY,hdg)
            if not c.fire then return reject(why) end
            local style=record and record.style or BC.style or compact()
            c.chairStyle=style
            local a
            a,why=piece("chair",chairs[style],fireX-2.40,fireY,hdg+math.pi/2)
            if not a then return reject(why) end
            a.slot,a.style=1,"trail_"..style
            c.chairs[1]=a
            log("Backcountry chair "..chairs[style])
        end
        if box then
            c.cooler,why=piece("cooler",Deck.name,-3.35,2.90,hdg)
            if not c.cooler then return reject(why) end
            c.cooler.deck=true
        end
        if grill then
            c.grill,why=piece("grill","prop_am_bbq_02a",3.85,3.20,hdg)
            if not c.grill then return reject(why) end
            for _,name in ipairs({"prop_am_bbq_08a","prop_am_bbq_08b","prop_am_charcoal_bbq_fireking_01a"}) do
                if find({x=c.grill.x,y=c.grill.y,z=c.grill.z,model=vise.mm3_64(name)},3.4) then
                    return reject("Move away from the existing grill")
                end
            end
        end
        if record then
            -- The setup rays ignore the builder. Keep a returning player clear.
            local here=pos(r.ped)
            if not here then return end
            for _,item in ipairs(c.items) do
                if dist(here,item)<(item.kind=="tent" and 2.15 or .95) then return reject("Player in footprint") end
            end
            BC.lastBlock=nil
            kitLog("Restoring saved tent site")
        else note("Pitching tent. Stand still") end
        camp=c
    end
    local function atTent(r)
        if not camp or not camp.fixed or not camp.tent or not camp.ready or not anchoredCamp(camp) then return false end
        local a=camp.tent
        local dx,dy=a.x-r.p.x,a.y-r.p.y
        local x,y=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
        local d=math.sqrt(dx*dx+dy*dy)
        return finite(x) and finite(y) and d<2.40 and math.abs(a.floor-r.p.z)<1.6 and (d<.80 or x*dx+y*dy>.42*d)
    end
    function BC.restValid(t)
        local r=actor()
        if not free(r) or r.ped~=t.ped or dist(t.p,r.p)>.22 then return false end
        if t.action=="wash" then return shallow(r) end
        return camp==t.site and atTent(r) and dryPed(r)
    end
    local function rest(r,act)
        local action=act.wash and "wash" or act.hours==6 and "six" or act.hours==8 and "eight" or "alarm"
        Journey.fade={back=true,ped=r.ped,p=r.p,site=camp,at=clock(),action=action,wakeHour=act.wakeHour,
            wakeMinute=act.wakeMinute,contextWake=act.contextWake,check=Fleet.restStart(r.ped,act.wash and "wash" or "sleep")}
    end
    function BC.close()
        if BC.page then pcall(Menu.close) end
        BC.page,BC.hold,BC.tap=nil,nil,nil
    end
    local function openMenu(kind,rows,actions,r)
        BC.close()
        if not okMenu or Menu.open(rows,{stay_open=false})~=true then return note("Camp menu unavailable") end
        BC.page={kind=kind,actions=actions,ped=r.ped,p=r.p,at=clock(),site=camp}
    end
    -- Loose equipment shares the active site slot. Only serialized layouts
    -- cross story saves. Never record script handles or create a vehicle.
    do
        local G={}
        BC.gear=G
        local labels={chair="Chair",cooler="Cooler",grill="Grill"}
        local function relative(h,p)
            return vec(read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",h,p.x,p.y,p.z))
        end
        local function world(h,p)
            return vec(read("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",h,p.x,p.y,p.z))
        end
        local function vehicleId(h)
            local id=read("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE","h->i32",h)
            if finite(id) and id%1==0 and id~=0 and id~=-1 and math.abs(id)<=2147483648
                and read("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)==true
                and read("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",id)==h then return id end
        end
        local function ray(ped,x,y,top,bottom)
            local id=read("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
                "v3,v3,i32,h,i32->i32",x,y,top,x,y,bottom,31,ped,7)
            if not finite(id) or id==0 then return end
            local hit,pt,norm,ent=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
            buffer.writei32(hit,0,-1)
            if read("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",id,hit,pt,norm,ent,false)~=2
                or buffer.readu8(hit,0)~=1 then return end
            return buffer.readstring(ent,0,16),buffer.readf32(pt,8),buffer.readf32(norm,8)
        end
        local function onDeck(ped,h)
            return same(h) and read("PED::IS_PED_ON_SPECIFIC_VEHICLE","h,h->b",ped,h)==true
        end
        local function boatModel(m)
            return type(m)=="string" and read("VEHICLE::IS_THIS_MODEL_A_BOAT","u64->b",m)==true
        end
        local function eligible(h,m)
            return boatModel(m) and not smallCraft[m:upper()] and boatReady(h,m)
                and read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO
        end
        -- Look underfoot only on opening or confirming a placement. This also
        -- works when the last vehicle was a truck and the player walked aboard.
        local function supply(r)
            local h=read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
            if not onDeck(r.ped,h) then
                local ok,under=pcall(ray,r.ped,r.p.x,r.p.y,r.p.z+.1,r.p.z-1.7)
                if ok and onDeck(r.ped,under) then h=under end
            end
            if onDeck(r.ped,h) then
                local m=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
                if eligible(h,m) then return {boat=true,deck=true,h=h,m=m} end
                return nil,true
            end
            return vehicle(r,false,true)
        end
        function G.still(ped)
            if stopped(ped) then return true end
            local h=camp and camp.hull or read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
            if not onDeck(ped,h) then return false end
            local m=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
            if not eligible(h,m) then return false end
            local vx,vy=read("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",ped,-1)
            local hx,hy=read("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",h,-1)
            return finite(vx) and finite(vy) and finite(hx) and finite(hy) and (vx-hx)^2+(vy-hy)^2<.12^2
        end
        local function validPose(p)
            return p and finite(p.x) and finite(p.y) and finite(p.z) and finite(p.angle)
                and math.abs(p.x)<50000 and math.abs(p.y)<50000 and math.abs(p.z)<5000 and math.abs(p.angle)<13
        end
        local function validOffset(p)
            return validPose(p) and math.abs(p.x)<10 and math.abs(p.y)<35 and math.abs(p.z)<18
        end
        function G.decode(gen,s)
            local header,tail=s:match("^G1,([^;]+)(;.*)$")
            if not header then return end
            local st={gen=gen,token=s,gear={}}
            if header~="land" then
                local m,id=header:match("^(0[xX]%x+),(%-?%d+)$")
                id=tonumber(id)
                if not m or #m~=18 or not id or id==0 or id==-1 or math.abs(id)>2147483648 then return end
                st.model,st.id=m,id
            end
            while #tail>0 do
                local k,x,y,z,a,style,rest=tail:match("^;(%a+),([%d%.%-]+),([%d%.%-]+),([%d%.%-]+),([%d%.%-]+),([0-3])(.*)$")
                if not k or not labels[k] or (st.model and k~="cooler") then return end
                local p={kind=k,x=tonumber(x),y=tonumber(y),z=tonumber(z),angle=tonumber(a),style=tonumber(style)}
                if not validPose(p) or (k=="chair")~=(p.style>0) or (st.model and not validOffset(p)) then return end
                for _,prev in ipairs(st.gear) do
                    if prev.kind==k or dist(prev,p)<1.35 or dist(prev,p)>25 then return end
                end
                table.insert(st.gear,p)
                st.p=st.p or p
                tail=rest
            end
            if st.p then return st end
        end
        function G.save(c)
            local header="land"
            if c.hull then
                local id=vehicleId(c.hull)
                if not id or #c.model~=18 then return false end
                header=c.model..","..id
            end
            local s="G1,"..header
            for _,p in ipairs(c.gear) do
                s=s..string.format(";%s,%.4f,%.4f,%.4f,%.6f,%d",p.kind,p.x,p.y,p.z,p.angle,p.style or 0)
            end
            local record=G.decode(c.initial.gen,s)
            if not record or not update(c.initial,s) then return false end
            c.record,c.initial,BC.savedSite=record,nil,true
            return true
        end
        local function fitKey(model) return "otg_deck_fit_"..model:lower() end
        function G.done(c)
            if c.restoring then c.restoring=nil;return end
            if c.hull then pcall(function() vise.storage.set(fitKey(c.model),c.gear[1]) end) end
            if G.save(c) then return note("Equipment placed and saved") end
            if c.initial.p then return pack("Could not save changes. Restoring equipment") end
            note(c.hull and "Cooler secured for this session" or "Equipment placed for this session")
        end
        function G.link(h,parent,p,angle)
            return sent("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,false,false,false)
                and sent("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
                and sent("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
                    h,parent,-1,p.x,p.y,p.z,0,0,angle,false,false,false,false,2)
                and read("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",h,parent)==true
        end
        function G.stationary(c) return same(c.hull,c.model) and boatReady(c.hull,c.model) end
        function G.follow(c)
            if not same(c.hull,c.model) or read("ENTITY::IS_ENTITY_DEAD","h->b",c.hull)~=false
                or read("VEHICLE::_IS_BOAT_SINKING","h->b",c.hull)==true
                or read("VEHICLE::GET_IS_BOAT_CAPSIZED","h->b",c.hull)==true then return false end
            local a=c.cooler
            if c.ready and (not same(a.h,a.model) or read("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",a.h,c.hull)~=true) then return false end
            local q=c.ready and pos(a.h) or world(c.hull,c.gear[1])
            if not q then return false end
            c.origin=q
            a.x,a.y,a.floor,a.z=q.x,q.y,q.z,q.z+(c.ready and 0 or .55)
            return true
        end
        local function deckSpot(r,h,x,y,z,angle,check)
            local hit,floor,nz=ray(r.ped,x,y,z+.75,z-1.8)
            if hit~=h or not finite(floor) or not finite(nz) or nz<.88 or math.abs(z-floor)>1.55 then return end
            if check then
                local co,si=math.cos(angle),math.sin(angle)
                for _,u in ipairs({-.22,.22}) do for _,v in ipairs({-.33,.33}) do
                    local e,f,n=ray(r.ped,x+u*co-v*si,y+u*si+v*co,floor+.65,floor-.25)
                    if e~=h or not finite(f) or math.abs(f-floor)>.105 or not finite(n) or n<.88 then return end
                end end
            end
            local p=relative(h,{x=x,y=y,z=floor+.015})
            local yaw=read("ENTITY::GET_ENTITY_HEADING","h->f32",h)
            if not p or not finite(yaw) then return end
            p.angle,p.kind,p.style=angle-yaw,"cooler",0
            if validOffset(p) then return p end
        end
        local function item(p,h,ped)
            local k=p.kind
            local name=k=="cooler" and Deck.name or k=="chair" and chairs[p.style] or "prop_am_bbq_02a"
            local m=vise.mm3_64(name)
            if read("STREAMING::IS_MODEL_VALID","u64->b",m)~=true then return end
            local q=h and world(h,p) or (not h and p)
            if not q then return end
            local a={x=q.x,y=q.y,z=q.z+(h and .55 or .66),floor=q.z,rv=ped,model=m,
                heading=p.angle,kind=k,deck=k=="cooler"}
            if k=="chair" then a.slot,a.style=1,"trail_"..p.style end
            if not h then
                local f=ground(q.x,q.y,q.z+1.25)
                if not f or math.abs(f-q.z)>.16 or not BC.dry(a) then return end
            end
            return a
        end
        local function available(r,t)
            if t.restoring then return true end
            if not r or not free(r) or r.ped~=t.ped or dist(r.p,t.start)>1.1 then return false end
            if not t.source then return true end
            local v=supply(r)
            return v and v.h==t.source.h and v.m==t.source.m and v.deck==t.source.deck
        end
        function G.build(t)
            local r=actor()
            if not available(r,t) or not matches(t.old,snapshot()) then return note("Setup interrupted") end
            local here=pos(t.ped)
            if not here then return end
            local c={fixed=true,profile=BC.profile,builder=t.ped,items={},chairs={},gear=t.parts,hull=t.h,model=t.m,
                next=0,index=1,initial=t.old,restoring=t.restoring,record=t.restoring and t.old or nil,setup=t,stockDone=true}
            for _,p in ipairs(t.parts) do
                local a=item(p,t.h,t.ped)
                if not a or (here.x-a.x)^2+(here.y-a.y)^2<.68^2 and math.abs(here.z-a.floor)<1.65 then
                    if not t.restoring then note("Stand clear of the equipment") end
                    return
                end
                if t.h then
                    if not eligible(t.h,t.m) then return end
                    local yaw=read("ENTITY::GET_ENTITY_HEADING","h->f32",t.h)
                    local verified=finite(yaw) and deckSpot({ped=t.ped},t.h,a.x,a.y,a.floor,a.heading+yaw,true)
                    if not verified or dist(verified,p)>.13 or find(a,.85) then
                        if not t.restoring then note("Clear a flat spot on deck") end
                        return
                    end
                elseif not clear(a) then
                    if not t.restoring then note("Clear the spot for the "..p.kind) end
                    return
                end
                c.origin=c.origin or {x=a.x,y=a.y,z=a.floor}
                table.insert(c.items,a)
                if p.kind=="chair" then c.chairs[1]=a else c[p.kind]=a end
                if p.kind=="cooler" then c.stockDone=false end
            end
            camp=c
        end
        function G.recover(st,now)
            local p,h=st.p,nil
            if st.model then
                h=read("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",st.id)
                if not same(h,st.model) or vehicleId(h)~=st.id or not eligible(h,st.model) then return end
                p=world(h,st.p)
                if not p then return end
            end
            local ped,me=BC.canReturn(p,60)
            if not ped or dist(me,p)<1.2 then return end
            BC.retrySite=now+5
            G.build({ped=ped,parts=st.gear,old=st,h=h,m=st.model,restoring=true})
        end
        function G.builder(c)
            return c.restoring and BC.canReturn(c.origin,85,c.builder) or
                (not c.restoring and available(actor(),c.setup))
        end
        function G.pending()
            local t=G.wait
            G.wait=nil
            G.build(t)
        end
        local function commit(r,k,p,v)
            local old=snapshot()
            if not old or (camp and not matches(camp.record or camp.initial,old)) or (not camp and old.p) then
                return note("Reopen Camp Kit after loading")
            end
            local parts={}
            if camp then
                if not camp.gear or not camp.ready or camp.packing then return end
                for _,prev in ipairs(camp.gear) do
                    if prev.kind~=k then
                        if p and (dist(prev,p)<1.4 or dist(prev,p)>24) then return note("Leave space between items and stay within 24 m") end
                        table.insert(parts,prev)
                    end
                end
            end
            if p then table.insert(parts,p) end
            if #parts==0 then return pack("Packing equipment",true) end
            local t={ped=r.ped,start=r.p,old=old,parts=parts,source=v,h=v and v.deck and v.h or nil,m=v and v.m}
            if not available(r,t) then return note("Return to your parked vehicle or stopped boat") end
            if not camp then return G.build(t) end
            G.wait=t
            pack("Moving equipment")
        end
        local function preview(r,t)
            local dx,dy=t.dx,t.dy
            local x,y=t.start.x+t.forward*dx+t.side*dy,t.start.y+t.forward*dy-t.side*dx
            local a=math.atan2(-dx,dy)+t.turn*math.pi/4
            local h=t.v and t.v.deck and t.v.h
            if h then
                local p=deckSpot(r,h,x,y,t.start.z,a,false)
                if p then return p,world(h,p),a end
            else
                local z=ground(x,y,t.start.z+.8)
                local base=ground(t.start.x,t.start.y,t.start.z+.6)
                if z and base and math.abs(z-base)<.36 and BC.dry({x=x,y=y,floor=z}) then
                    local p={kind=t.kind,x=x,y=y,z=z,angle=a,style=t.style}
                    return p,p,a
                end
            end
        end
        local function adjust(r,t)
            local p,q,a=preview(r,t)
            local rows={p and "Place "..labels[t.kind] or "Find a level spot","Rotate 45 degrees","Move left","Move right","Farther","Closer","Cancel"}
            local acts={}
            for i=1,6 do acts[i]={gear=true,edit=t,step=i} end
            openMenu("gear",rows,acts,r)
            if BC.page and q then BC.page.marker={x=q.x,y=q.y,z=q.z+.10,angle=a,chair=t.kind=="chair"} end
        end
        function G.choose(r,action)
            if action.pack then return pack("Packing equipment",true) end
            if action.fit then return commit(r,"cooler",action.fit,action.v) end
            if action.remove then return commit(r,action.remove) end
            local t=action.edit
            if not t then
                local dx,dy=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
                if not finite(dx) or not finite(dy) or dx*dx+dy*dy<.90 then return end
                t={dx=dx,dy=dy,start=r.p,turn=0,side=0,forward=1.4,kind=action.kind,v=action.v,
                    style=action.kind=="chair" and (BC.style or compact()) or 0}
                if not (t.v and t.v.deck) and (not dryPed(r) or read("INTERIOR::GET_INTERIOR_FROM_ENTITY","h->i32",r.ped)~=0) then
                    return note("Stand outside on dry ground")
                end
                return adjust(r,t)
            end
            if dist(t.start,r.p)>.65 then return note("Stand still to position equipment") end
            local step=action.step
            if step==1 then
                local p=preview(r,t)
                if not p then return adjust(r,t) end
                return commit(r,t.kind,p,t.v)
            elseif step==2 then t.turn=(t.turn+1)%8
            elseif step==3 or step==4 then t.side=math.max(-1.6,math.min(1.6,t.side+(step==3 and -.2 or .2)))
            elseif step==5 or step==6 then t.forward=math.max(.9,math.min(2.6,t.forward+(step==5 and .2 or -.2))) end
            return adjust(r,t)
        end
        function G.menu(r,rows,acts)
            local v,blocked=supply(r)
            local deck=v and v.deck
            if deck and not camp then rows,acts={},{} end
            local function add(s,action)
                rows[#rows+1]=s;action.gear=true;acts[#rows]=action
            end
            if camp and camp.gear then
                if camp.packing or not camp.ready then return note("Wait for equipment") end
                local near=dist(r.p,camp.origin)<20 and (not camp.hull or deck and v.h==camp.hull)
                if near and not blocked and (not deck or camp.hull) then
                    for _,p in ipairs(camp.gear) do
                        add("Reposition "..labels[p.kind],{kind=p.kind,v=camp.hull and v or nil})
                        if #camp.gear>1 then add("Pack "..labels[p.kind],{remove=p.kind}) end
                    end
                else blocked=true end
            end
            if not blocked then
                if v and (not camp or not camp.cooler) then
                    add("Place Cooler",{kind="cooler",v=v})
                    if deck then
                        local ok,last=pcall(function() return vise.storage.get(fitKey(v.m)) end)
                        if ok and type(last)=="table" and validOffset(last) and last.kind=="cooler" then
                            add("Use previous deck position",{v=v,fit=last})
                        end
                    end
                end
                if v and not v.boat and (not camp or not camp.grill) then add("Place Grill",{kind="grill",v=v}) end
                if not deck and (not camp or not camp.chairs[1]) then add("Place Chair",{kind="chair"}) end
            end
            if camp then add("Pack Up Equipment",{pack=true}) end
            rows[#rows+1]="Cancel"
            return openMenu("camp",rows,acts,r)
        end
        function G.draw(t)
            local w,h=vise.ui.viewport_size()
            local bx,by=buffer.create(4),buffer.create(4)
            local function dot(u,v,s)
                local cs,sn=math.cos(t.angle),math.sin(t.angle)
                if read("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",
                    t.x+cs*u-sn*v,t.y+sn*u+cs*v,t.z,bx,by)==true then
                    local x,y=buffer.readf32(bx,0),buffer.readf32(by,0)
                    if finite(x) and finite(y) and x>=0 and x<=1 and y>=0 and y<=1 then
                        vise.ui.draw_rect(math.floor(w*x)-2,math.floor(h*y)-2,s,s,.98,.83,.42,.96,0)
                    end
                end
            end
            for _,i in ipairs({-1,1}) do dot(i*.25,.33,5);dot(i*.25,-.33,5) end
            dot(0,0,6);dot(0,.18,5);dot(0,.47,8)
        end
    end

    -- Shop prompts use a surface hit. The retail interiors stream the wall
    -- merchandise even when the nearest-object query returns no results.
    local Store=(function()
        local S={nextAt=0}
        local loaded,P=pcall(require,"prompt_helpers")
        local key="Rolling Home tent v1"
        local api=vise.gameui
        local types={}
        local function add(name,kind)
            local h=vise.mm3_64(name)
            if type(h)=="string" then types[h:upper()]=kind end
        end
        add("prop_am_camping_packed_tent_01a","bag")
        add("prop_am_camping_tent_s_01a","tent")
        add("prop_am_camping_tent_l_01b","tent")
        add("prop_am_fish_rod_display_01a","retail")
        add("prop_am_display_gun_acc_05a","retail")
        for _,name in ipairs({
            "prop_am_grocery_chips_display_01a","prop_am_grocery_chips_display_02a",
            "prop_am_grocery_chips_display_02b","prop_am_grocery_cakes_row_01a",
            "prop_am_grocery_row_01a","prop_am_grocery_row_2m_01a",
            "prop_am_grocery_row_sandwich_01a","prop_am_grocery_row_sodabottle_01a",
            "prop_am_grocery_soda_display_01a","prop_am_shelf_1m_grocery_01a",
            "prop_am_shelf_2m_grocery_01a","prop_am_shelf_2m_grocery_01b",
            "prop_am_shelf_2m_grocery_01c","prop_am_stock_grocery_01a","prop_am_stock_grocery_02a"
        }) do add(name,"grocery") end
        local function state()
            if not api or not api.save_get or not api.save_set then return end
            local ok,g,v,err=pcall(api.save_get,key)
            if not ok or type(g)~="number" or err then return end
            if v==nil or v=="" then return "new",g end
            if v=="owned" or v=="billing" then return v,g end
        end
        function S.purchase()
            local status,gen=state()
            return status,gen,read("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
        end
        function S.access()
            local v=state()
            if v=="owned" then return true end
            if v=="new" then note("Buy a Camp Kit at a tent display ($250)")
            elseif v=="billing" then note("Check Camp Kit payment before retrying")
            else note("Camp Kit save unavailable") end
            return false
        end
        local function save(g,v)
            local ok,saved=pcall(api.save_set,key,g,v)
            return ok and saved==true
        end
        local function character()
            local ch=read("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
            if ch==0x072B3FF4 or ch==0xD058819F then return ch end
        end
        local function bank(n)
            local b=read("VISE::_ADD_CASH","u32,i64->i64",0x545AA73A,n)
            if finite(b) and b>=-1 and b<=999999999 and b%1==0 then return b end
        end
        local function room(h,streamed)
            local n=read("INTERIOR::GET_INTERIOR_FROM_ENTITY","h->i32",h)
            if finite(n) and (n>0 or (streamed and n==0)) then return n end
        end
        -- Do not treat individual food props as retail displays in home kitchens.
        add("prop_am_canned_beans_01b","can")
        add("prop_am_canned_tuna_01a","can")
        local hit,pt,norm,entity
        local function cast(r,dx,dy,level,side,survey)
            if not hit then
                hit,pt,norm,entity=buffer.create(16),buffer.create(16),buffer.create(16),buffer.create(16)
            end
            local x,y,z=r.p.x+side*dy,r.p.y-side*dx,r.p.z+level
            local id=read("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE","v3,v3,i32,h,i32->i32",
                x,y,z,x+dx*1.8,y+dy*1.8,z,511,r.ped,7)
            if not id or id==0 then return end
            buffer.fill(entity,0,0,16)
            buffer.writei32(hit,0,0)
            local code=read("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",id,hit,pt,norm,entity,false)
            if code~=2 or buffer.readu8(hit,0)~=1 then return end
            local h=buffer.tostring(entity)
            if h==r.ped or not same(h) or (camp and camp.tent and camp.tent.h==h) then return end
            local model=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
            local kind=type(model)=="string" and types[model:upper()]
            if not kind and not survey then return end
            local p=vec(buffer.readf32(pt,0),buffer.readf32(pt,4),buffer.readf32(pt,8))
            if not p or dist(p,r.p)>2.25 then return end
            return {h=h,kind=kind,p=p,model=model}
        end
        -- Saved positions are local display settings. Never store entity handles.
        local shelfKey="otg_provision_shelves_v1"
        local shelves,streamed={},false
        local function validSpot(m)
            return type(m)=="table" and finite(m.room) and m.room>=0
                and finite(m.x) and finite(m.y) and finite(m.z)
                and finite(m.dx) and finite(m.dy) and math.abs(m.dx*m.dx+m.dy*m.dy-1)<.01
        end
        local function loadShelves()
            local ok,v=pcall(function() return vise.storage.get(shelfKey) end)
            if not ok or (v~=nil and type(v)~="table") then return false end
            if v then
                for id,m in pairs(v) do
                    if type(id)~="string" or not validSpot(m) then return false end
                end
                shelves=v
                for _,m in pairs(v) do if m.room==0 then streamed=true end end
            end
            return true
        end
        local ready=loadShelves()
        local function nearest(p,interior,limit)
            local id
            for k,m in pairs(shelves) do
                if m.room==interior and math.abs(m.z-p.z)<.85 then
                    local d=dist(m,p)
                    if d<limit then id,limit=k,d end
                end
            end
            return id
        end
        local function mapped(r,interior,dx,dy)
            local id=nearest(r.p,interior,1.30)
            local m=id and shelves[id]
            if not m then return end
            local p=vec(m.x+.92*m.dx,m.y+.92*m.dy,m.z+.65)
            local x,y=p.x-r.p.x,p.y-r.p.y
            local d=x*x+y*y
            if d>3.24 or x*m.dx+y*m.dy<.12 or dx*x+dy*y<.58*math.sqrt(d)
                or dx*m.dx+dy*m.dy<.25 then return end
            return {h="otg.grocery."..id,kind="grocery",p=p}
        end
        local function markMenu(now)
            S.clear()
            local r=actor()
            if not free(r) then return note("Stand still with empty hands at the grocery shelf") end
            if not ready then ready=loadShelves() end
            if not ready then return note("Grocery display settings unavailable") end
            local interior=room(r.ped,true)
            local dx,dy=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
            if not interior or not finite(dx) or not finite(dy) or dx*dx+dy*dy<.6 then
                return note("Cannot read shelf position")
            end
            local len=math.sqrt(dx*dx+dy*dy)
            dx,dy=dx/len,dy/len
            local id=nearest(r.p,interior,1.85)
            local m={x=r.p.x,y=r.p.y,z=r.p.z,room=interior,dx=dx,dy=dy}
            local a=cast(r,dx,dy,.70,0,true) or cast(r,dx,dy,.36,0,true)
            kitLog(string.format("grocery survey room=%d position=%.3f,%.3f,%.3f facing=%.4f,%.4f model=%s",
                interior,m.x,m.y,m.z,dx,dy,tostring(a and a.model)))
            if id then
                openMenu("shelf",{"Move Camping Provisions here","Remove this display","Cancel"},{"save","remove"},r)
            else
                openMenu("shelf",{"Set Camping Provisions here","Cancel"},{"save"},r)
            end
            if BC.page then BC.page.spot=m;BC.page.slot=id end
            S.nextAt=now+.4
        end
        function S.mark(r,page,action,now)
            local m,id=page.spot,page.slot
            if not action or now-page.at<.25 or not validSpot(m) or room(r.ped,true)~=m.room then return end
            local nextMap={}
            for k,v in pairs(shelves) do nextMap[k]=v end
            if action=="save" then
                if not id then
                    for i=1,64 do
                        if not nextMap["s"..i] then id="s"..i;break end
                    end
                end
                if not id then return note("Grocery display limit reached") end
                nextMap[id]=m
            elseif action=="remove" and id then nextMap[id]=nil
            else return end
            local ok,saved=pcall(function() return vise.storage.set(shelfKey,nextMap) end)
            if not ok or saved~=true then return note("Could not save grocery display") end
            shelves,streamed=nextMap,false
            for _,v in pairs(shelves) do if v.room==0 then streamed=true end end
            S.nextAt=now+.35
            note(action=="save" and "Provisions display saved" or "Custom display removed")
        end
        local function find(r,interior)
            local dx,dy=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
            if not finite(dx) or not finite(dy) or dx*dx+dy*dy<.6 then return end
            if Cook and Cook.kit then
                local mark=mapped(r,interior,dx,dy)
                if mark then return mark,"saved shelf" end
            end
            if interior==0 then return end
            local first,can
            for _,height in ipairs({.70,.36,1.12}) do
                local a=cast(r,dx,dy,height,0)
                if a then
                    if a.kind=="grocery" and Cook and Cook.kit then return a,"provisions" end
                    if a.kind=="can" then can=can or a end
                    if a.kind=="retail" then S.marker={p=r.p,room=interior} end
                    if a.kind=="bag" or a.kind=="tent" then
                        if first and first.kind=="bag" and a.kind=="bag" and a.h~=first.h then
                            return first,"stacked bags"
                        end
                        first=first or a
                        if interior==289281 then return first,"Chuck's" end
                    end
                end
            end
            if can and not first and Cook and Cook.kit then
                for _,offset in ipairs({-.48,.48}) do
                    local side=cast(r,dx,dy,.70,offset)
                    if side and side.kind=="grocery" then
                        can.kind="grocery"
                        return can,"canned goods"
                    end
                end
            end
            if not first then return end
            if S.marker and S.marker.room==interior and dist(S.marker.p,r.p)<9 then return first,"shop fixture" end
            for _,offset in ipairs({-.64,.64}) do
                local other=cast(r,dx,dy,.70,offset)
                if other and other.kind=="retail" then return first,"near display" end
                if other and other.kind=="bag" and first.kind=="bag" and first.h~=other.h then return first,"paired bags" end
            end
        end
        function S.clear()
            if S.id then pcall(P.remove,S.id) end
            S.id,S.target,S.owner,S.loc=nil,nil,nil,nil
        end
        function S.tick(now)
            if not loaded or not P or BC.pending or BC.page or BC.check then S.clear();return end
            if vise.input.just_pressed(80) and vise.input.is_down("CTRL") and vise.input.is_down("SHIFT") then
                markMenu(now)
                return true
            end
            if now<S.nextAt and not S.id then return end
            if now>=S.nextAt then
                S.nextAt=now+.32
                local ped=read("PLAYER::PLAYER_PED_ID","->h")
                local interior=same(ped) and room(ped,streamed)
                if not interior or interior==0 then
                    S.marker=nil
                    if not interior then S.clear();return end
                    local p=pos(ped)
                    if not p or not nearest(p,0,1.30) then S.clear();return end
                end
                local r=actor()
                if not free(r) then S.clear();return end
                local a,reason=find(r,interior)
                if not a then S.clear();return end
                if S.id and (a.h~=S.target or S.owner~=ped or dist(a.p,S.loc)>.45 or not P.exists(S.id)) then S.clear() end
                if not S.id then
                    local v=state()
                    local id,err=P.at(a.p.x,a.p.y,a.p.z,a.kind=="grocery" and "CAMPING PROVISIONS" or v=="owned" and "CAMP KIT (OWNED)" or "CAMP KIT")
                    if not id then S.nextAt=now+3;kitLog("display prompt refused "..tostring(err));return end
                    S.id,S.target,S.owner,S.loc,S.since=id,a.h,ped,a.p,now
                    kitLog("display "..a.kind.." "..reason.." room="..tostring(interior).." status="..tostring(v))
                end
            end
            if not S.id then return end
            if phone() or vise.story.is_mission_active()~=false then S.clear();return end
            local pressed=P.pressed(S.id)
            if now-S.since<.25 or (not pressed and not vise.input.just_pressed("T")) then return end
            local target,owner=S.target,S.owner
            S.clear();S.nextAt=now+.7
            local r=actor()
            if not free(r) or r.ped~=owner then return true end
            local interior=room(owner,streamed)
            local a=interior and find(r,interior)
            if not a or a.h~=target then return true end
            if a.kind=="grocery" then
                local st=Cook.kit.stock(owner)
                if not st then note("Check provisions save or pending payment");return true end
                openMenu("provisions",{"Buy Camping Provisions   $25",
                    {text="6 hot dogs and 6 coffees",enabled=false},
                    {text="4 beans and 12 marshmallows (storage only)",enabled=false},
                    "Cancel"},{"buy"},r)
                if BC.page then BC.page.purchase={target=target,room=interior,st=st} end
                return true
            end
            local v,g=state()
            if v=="owned" then
                openMenu("shop",{"Add Camp Kit to wheel (free)","Cancel"},{"equip"},r)
                return true
            end
            local buyer=character()
            if v~="new" or not buyer then note("Camp Kit purchase unavailable");return true end
            openMenu("shop",{"Buy Camp Kit   $250 (bank)","Test wheel support (free)","Cancel"},{"buy","test"},r)
            if BC.page then BC.page.purchase={gen=g,buyer=buyer,room=interior,target=target} end
            return true
        end
        function S.provisions(r,page,now)
            S.nextAt=now+1
            local order=page.purchase
            if not order or now-page.at<.25 or room(r.ped,streamed)~=order.room or order.st.ped~=r.ped then return end
            local a=find(r,order.room)
            if not a or a.kind~="grocery" or a.h~=order.target then return note("Face the same grocery shelf") end
            Cook.kit.buy(order.st,bank)
        end
        function S.pay(r,page,now)
            S.nextAt=now+1.25
            local order=page.purchase
            if not order or now-page.at<.25 or order.buyer~=character() or room(r.ped)~=order.room then return end
            local a=find(r,order.room)
            if not a or a.h~=order.target then return note("Face the same tent display") end
            local status,g=state()
            if status~="new" or g~=order.gen then return note("Camp Kit order expired") end
            local price=BC.offer.price
            local before=bank(0)
            if not before or before<0 then return note("Bank unavailable") end
            if before<price then return note("Not enough in bank") end
            if not save(g,"billing") then return note("Could not save order") end
            local pending,gen=state()
            if pending~="billing" or gen~=g or character()~=order.buyer then return note("Order interrupted") end
            local after=bank(-price)
            if after==before-price then
                if save(g,"owned") then
                    kitLog("Camp Kit purchased for $"..price)
                    return note("Camp Kit owned. Use Backcountry on your phone")
                end
                local still,latest=state()
                if still=="billing" and latest==g and character()==order.buyer and bank(0)==after and bank(price)==before then
                    save(g,"");return note("Payment returned. Save unavailable")
                end
            elseif after==-1 or after==before then
                save(g,"");return note("Payment declined")
            end
            kitLog("Unresolved transaction. No repeat debit")
            note("Check Camp Kit payment before retrying")
        end
        return S
    end)()
    BC.clearShop=Store.clear

    local function clockLabel(h,m)
    return string.format("%d:%02d %s",(h%12==0 and 12 or h%12),m,h<12 and "AM" or "PM")
end
local function nextPreset(h)
    -- Switch around 3 AM, as the stock interaction does; return to morning after noon.
    return h>=3 and h<12 and 12 or 7
end
local function sleepMenu(r)
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false then return note("Sleep unavailable during mission or unknown story state") end
    if read("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return note("Unpause game clock before sleeping") end
    local h=read("CLOCK::GET_CLOCK_HOURS","->i32")
    if not finite(h) or h%1~=0 or h<0 or h>23 then return note("Clock read unavailable") end
    local target=nextPreset(h)
    local rows={target==12 and "Sleep until noon (12:00 PM)" or "Sleep until morning (7:00 AM)","Set alarm"}
    local actions={[1]={wakeHour=target,wakeMinute=0,contextWake=true},[2]={alarm="period"}}
    if not r.lying then
        rows[3],rows[4]="Sleep for 6 hours","Sleep for 8 hours"
        actions[3],actions[4]={hours=6},{hours=8}
    end
    rows[#rows+1]="Cancel"
    openMenu("bed",rows,actions,r)
end
local function alarmPeriods(r)
    openMenu("bed",{
        "Morning (6 AM - 11 AM)",
        "Afternoon (12 PM - 5 PM)",
        "Evening (6 PM - 11 PM)",
        "Overnight (12 AM - 5 AM)",
        "Back"
    },{[1]={alarm="hour",start=6},[2]={alarm="hour",start=12},
        [3]={alarm="hour",start=18},[4]={alarm="hour",start=0},[5]={alarm="main"}},r)
end
local function alarmHours(r,start)
    local rows,actions={},{}
    for h=start,start+5 do
        rows[#rows+1]=clockLabel(h,0)
        actions[#rows]={alarm="minute",hour=h,start=start}
    end
    rows[#rows+1]="Back"
    actions[#rows]={alarm="period"}
    openMenu("bed",rows,actions,r)
end
local function alarmMinutes(r,h,start)
    local rows,actions={},{}
    for m=0,45,15 do
        rows[#rows+1]="Wake at "..clockLabel(h,m)
        actions[#rows]={wakeHour=h,wakeMinute=m}
    end
    rows[#rows+1]="Back"
    actions[#rows]={alarm="hour",start=start}
    openMenu("bed",rows,actions,r)
end
local function bedChoice(r,act)
    if not act then return end
    if act.hours or act.wakeHour~=nil then return rest(r,act) end
    if act.alarm=="main" then return sleepMenu(r)
    elseif act.alarm=="period" then return alarmPeriods(r)
    elseif act.alarm=="hour" then return alarmHours(r,act.start)
    elseif act.alarm=="minute" then return alarmMinutes(r,act.hour,act.start) end
end

    -- Retire live props before world streaming can take them one by one.
    -- Keep distance hysteresis and retry only after the area is clear.
    local function restoreRV(st,now)
        BC.rvPending=st
        if BC.page or now<(BC.retrySite or 0) or vise.story.is_mission_active()~=false then return end
        local h,receipt=ownedRV(st.rvId,nil,st.gen)
        local profile=st.rvId=="journey" and Journey or Fleet.byId[st.rvId]
        if not h or receipt~=st.receipt or not profile or not same(h,profile.model) then return end
        local o=pos(h)
        local d=vec(read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
        if not o or not d then return end
        if dist(o,st.p)>1.75 or dist(d,st.dir)>.18 then
            if stopped(h) then BC.erase(st) end
            return
        end
        local ped,here=BC.canReturn(o,60)
        if not ped or not parked(h,true) or read("ENTITY::IS_ENTITY_DEAD","h->b",h)~=false then return end
        BC.retrySite=now+6
        deploy({h=h,profile=profile,o=o,p=o,d=d,ped=ped},now,st)
    end
    function BC.recover(now)
        if now<(BC.pollSite or 0) then return end
        BC.pollSite=now+.8
        if camp and camp.packing then return end
        if camp and not camp.fixed then
            if camp.rvSite then
                local st=snapshot()
                if st and not matches(st,camp.rvSite) then return pack("Story save changed") end
                local ped=read("PLAYER::PLAYER_PED_ID","->h")
                local me=same(ped) and pos(ped)
                if me and dist(me,camp.origin)>105 and not Seat.active then return pack("Outside RV streaming range") end
            end
            return
        end
        local st=snapshot()
        BC.rack=st and st.rack
        if not st then return end
        BC.savedSite=st.p~=nil
        BC.rvPending=nil
        if not camp and BC.gear.wait then return BC.gear.pending() end
        if not camp and st.rvId then return restoreRV(st,now) end
        if camp then
            if not matches(camp.record or camp.initial,st) then return pack("Story save changed") end
            if camp.ready and camp.record and not Seat.active then
                local ped=read("PLAYER::PLAYER_PED_ID","->h")
                local p=same(ped) and pos(ped)
                if p and dist(p,camp.origin)>105 then return pack("Outside tent streaming range") end
            end
            return
        end
        if not st.p or BC.page or now<(BC.retrySite or 0) then return end
        if st.gear then
            if Store.purchase()=="owned" then BC.gear.recover(st,now) end
            return
        end
        local ped=BC.canReturn(st.p,60)
        if not ped or Store.purchase()~="owned" then return end
        BC.retrySite=now+5
        pitch({ped=ped,p=st.p},st.style>0,st.box,st.grill,nil,st)
    end
    local function menuFor(r)
        if BC.gear.wait then return note("Moving equipment") end
        if camp and camp.gear then return BC.gear.menu(r,{},{}) end
        if not camp then
            local st=snapshot()
            if st and st.gear then
                return openMenu("camp",{{text=st.model and "Cooler aboard" or "Equipment placed",enabled=false},"Pack Up Equipment","Cancel"},
                    {[2]={release=st}},r)
            end
            if st and st.p then
                local distance=math.floor(dist(st.p,r.p)+.5)
                openMenu("camp",{{text=(st.rvId and "RV site   " or "Tent site   ")..distance.." m",enabled=false},"Pack up saved campsite","Cancel"},
                    {[2]={release=st}},r)
                return
            end
        end
        if camp then
            if not camp.fixed then return note("Pack your RV campsite first") end
            if camp.packing then return note("Packing camp") end
            if dist(r.p,camp.origin)>12 then return note("Return to your campsite") end
            local rows,acts={},{}
            if camp.ready and camp.fire then
                rows[1]=camp.out and "Light campfire" or "Put out campfire"
                acts[1]="fire"
            end
            rows[#rows+1]=camp.ready and "Pack up campsite" or "Cancel setup";acts[#rows]="pack"
            rows[#rows+1]="Cancel"
            return openMenu("camp",rows,acts,r)
        end
        local source=vehicle(r,true)
        if source and source.boat then
            return BC.gear.menu(r,{"Tent","Tent with Campsite","Tent with Campsite and Cooler","Chair style"},
                {"tent","full",{full=true,box=true,v=source},"style"})
        end
        return BC.gear.menu(r,{"Tent","Tent with Campsite","Chair style"},{"tent","full","style"})
    end
    local function chooseCamp(r,action)
        if not action then return end
        if type(action)=="table" and action.gear then return BC.gear.choose(r,action) end
        if type(action)=="table" and action.release and not camp then
            if not action.confirm then
                return openMenu("camp",{"Cancel","Confirm pack up"}, {[2]={release=action.release,confirm=true}},r)
            end
            if BC.erase(action.release) then return note("Campsite packed") end
            return note("Camp changed. Reopen the kit")
        end
        if action=="pack" and camp and camp.fixed then return pack("Packing camp",true) end
        if action=="fire" and camp and camp.fire then
            camp.out=not camp.out
            if camp.record and not BC.remember(camp) then
                camp.out=not camp.out
                return note("Camp save unavailable. Try again")
            end
            if camp.out then stopFire(camp);note("Campfire out")
            else camp.retry,camp.attempts,camp.noLight=0,0,nil;note("Campfire lit") end
            return
        end
        if action=="style" then
            return openMenu("style",{"Compact (automatic)","Camping chair 1","Camping chair 2","Folding chair","Back"},{0,1,2,3,"back"},r)
        end
        if type(action)=="number" then
            BC.style=action>0 and action or nil
            return menuFor(r)
        end
        if action=="back" then return menuFor(r) end
        if action=="tent" or action=="full" then
            local v=vehicle(r)
            local full=action=="full"
            if not v or v.boat then return pitch(r,full) end
            return openMenu("extras",{"No extras","Cooler","Grill","Cooler and grill","Back"},
                {{full=full},{full=full,box=true,v=v},{full=full,grill=true,v=v},{full=full,box=true,grill=true,v=v},"back"},r)
        end
        if type(action)=="table" then return pitch(r,action.full,action.box,action.grill,action.v) end
    end
    -- Only the new kit may use this image. The underlying binocular asset,
    -- its labels and the other tools are never swapped or renamed globally.
    -- The loaded picture stays in the process cache like the registered row.
    local function tentIcon()
        local ui=vise.gameui
        if not ui or type(ui.picture_load)~="function" then return end
        -- Match the kit's own spec key even if the native template has no
        -- embedded icon reference. Do not alias a stock tool or its card.
        local name=KIT
        local expected=vise.mm3_64(name)
        if type(expected)~="string" or not expected:match("^0[xX]%x+$")
            or expected:upper()==vise.mm3_64(binoculars):upper() then return end
        local pic,err=ui.picture_load("off_the_grid_tent_256.png",name)
        if type(pic)=="string" and pic:upper()==expected:upper() then
            if type(ui.picture_bind)=="function" then
                for _,card in ipairs({"grid_sml_l_wpn_rh_kit","grid_sml_l_wpn_tool_rh_kit"}) do
                    local id=vise.mm3_64(card)
                    if type(id)=="string" and id:match("^0[xX]%x+$") and id:upper()~=pic:upper() then
                        local ok,bound=pcall(ui.picture_bind,id,pic)
                        kitLog("card "..card.." bound="..tostring(ok and bound or false))
                    end
                end
            end
            kitLog("256px art available as "..name.." "..pic)
            return pic
        end
        kitLog("tent PNG unavailable "..tostring(err).." key="..tostring(pic))
    end
    local function tentName()
        -- Attempt naming only after validation. A failure here must never
        -- invalidate the weapon row or prevent a previously owned kit working.
        local words=buffer.create(5)
        buffer.writestring(words,0,"Tent")
        local result=read("VISE::_ITEM_SET_NAME","u64,buf->i32",kit,words)
        kitLog("Tent item name result="..tostring(result))
        if result==1 then return end
        -- Scope the alternative text-label service to private Camp Kit keys.
        -- Never override label_text from a template or a global binocular key.
        local label=vise.joaat("vise_item_0d6b43bd")
        for _,id in ipairs({kit,label}) do
            if type(id)=="number" and id>0 and id~=0x9B1C613C and id~=0x3387F7C9 and id~=rod then
                local applied=read("VISE::_SET_TEXT_LABEL","u32,buf->b",id,words)
                kitLog("Tent private label "..tostring(id).." applied="..tostring(applied))
            end
        end
    end
    -- VISE 0.9.8 reports two different stock IDs for the binoculars.
    -- The kit itself has one shared ID across both catalogs. Apply this
    -- check identically to a live registration and a reused session row.
    local binoWeapon,binoSpec=0x9B1C613C,0x3387F7C9
    local function acceptKit(row,source)
        local w,s,i=row.weapon_hash,row.spec_hash,row.item_hash
        local tw,ts=row.template_weapon_hash,row.template_spec_hash
        kitLog(source.." weapon="..tostring(w).." spec="..tostring(s).." item="..tostring(i)
            .." template_weapon="..tostring(tw).." template_spec="..tostring(ts))
        if w~=toolId or (s==nil and i==nil) or (s~=nil and s~=kit) or (i~=nil and i~=kit) then
            return false,"registration ID conflict"
        end
        if (tw==nil and ts==nil) or (tw~=nil and tw~=binoWeapon) or (ts~=nil and ts~=binoSpec) then
            return false,"binocular template mismatch"
        end
        BC.registered=true
        kitLog("art "..source.." swapped="..tostring(row.icon_swapped).." key="..tostring(row.icon_key))
        if source=="reused" then
            -- Registration rows are session-scoped. Do not replace an active one.
            local ok,key=pcall(tentIcon)
            kitLog("session row retained, PNG="..tostring(ok and key or false))
        end
        local named,why=pcall(tentName)
        if not named then kitLog("optional item name unavailable") end
        return true
    end
    local function registerKit()
        if BC.registered then return true end
        if BC.registerFailed then return false,BC.registerFailed end
        local api=vise.weapon
        if not api or type(api.register)~="function" then return false,"no standalone API" end
        if type(api.can_register)=="function" then
            local ready,why=api.can_register()
            if not ready then return false,"waiting",why end
        end
        if vise.joaat(binoculars)~=binoWeapon or kit~=0x0D6B43BD or toolId~=kit
            or kit==rod or kit==binoWeapon or kit==binoSpec then
            return false,"template or kit ID mismatch"
        end
        if type(api.list_registered)=="function" then
            local ok,rows=pcall(api.list_registered)
            if ok and type(rows)=="table" then
                for _,row in pairs(rows) do
                    if type(row)=="table" and (row.weapon_hash==toolId or row.spec_hash==kit or row.item_hash==kit) then
                        return acceptKit(row,"reused")
                    end
                end
            end
        end
        local have,pic=pcall(tentIcon)
        local options={name=toolName,spec=KIT,template=binoculars}
        if have and pic then
            options.icon=pic
            options.template_icon=binoculars
        end
        kitLog("register 0D6B43BD tent icon="..tostring(options.icon))
        local called,ok,info=pcall(api.register,options)
        if options.icon and (not called or not ok) then
            kitLog("tent icon refused, retrying plain kit "..tostring(called and info or "API refused icon"))
            called,ok,info=pcall(api.register,{name=toolName,spec=KIT,template=binoculars})
        end
        if not called then return false,"registration error" end
        if not ok or type(info)~="table" then
            BC.registerFailed="register refused "..tostring(info)
            return false,BC.registerFailed
        end
        return acceptKit(info,"new")
    end
    -- A saved item may outlive its weapon. Keep the paid receipt and
    -- existing inventory untouched. Use only one fixed alternate identity.
    function BC.registerReserve()
        if BC.reserveReady then return true end
        local api=vise.weapon
        local id,name=BC.reserveId,BC.reserveName
        if not BC.registered or vise.joaat(name)~=id or id==toolId or not api or not api.register then return false end
        if api.can_register and not api.can_register() then return false end
        local function accept(row)
            if type(row)~="table" or row.weapon_hash~=id or (not row.item_hash and not row.spec_hash)
                or (row.spec_hash and row.spec_hash~=id) or (row.item_hash and row.item_hash~=id)
                or (not row.template_weapon_hash and not row.template_spec_hash)
                or (row.template_weapon_hash and row.template_weapon_hash~=binoWeapon)
                or (row.template_spec_hash and row.template_spec_hash~=binoSpec) then
                kitLog("alternate catalog conflict")
                return false
            end
            BC.reserveReady=true
            kitLog("alternate catalog ready 469780CC")
            return true
        end
        if api.list_registered then
            local rows=api.list_registered()
            if type(rows)~="table" then return false end
            for _,row in pairs(rows) do
                if type(row)=="table" and (row.weapon_hash==id or row.spec_hash==id or row.item_hash==id) then
                    return accept(row)
                end
            end
        end
        local ok,info=api.register({name=name,spec=name,template=binoculars})
        if not ok then kitLog("alternate registration refused "..tostring(info));return false end
        return accept(info)
    end
    local function countKit(ped,key)
        local id=inventory(ped)
        if not id then return end
        local n=read("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID","i32,u32,b->u64",id,key or kit,false)
        if type(n)=="string" and n:match("^0[xX]%x+$") then n=tonumber(n:sub(3),16) end
        if finite(n) and n>=0 and n<10000 then return n end
    end
    -- Checking the spare must not add a catalog row to a normal load.
    function BC.reserveState(ped)
        local q=countKit(ped,BC.reserveId)
        local a=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",ped,BC.reserveId,0,true)
        local b=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",ped,BC.reserveId,0,false)
        local current=selected(ped)
        if current==toolId then return "primary" end
        if a==true or b==true or current==BC.reserveId then return "ready" end
        if a==false and b==false and q==0 and finite(current) then return "empty" end
        return "unconfirmed"
    end
    function BC.checkSpare(ped)
        local state=BC.reserveState(ped)
        if state=="ready" and not BC.reserveReady then
            local ok,ready=pcall(BC.registerReserve)
            if not ok or not ready then return "unconfirmed" end
            state=BC.reserveState(ped)
            if state=="empty" then return "unconfirmed" end
        end
        return state
    end
    local function wheel(r,req)
        local ok,done,reason,detail=pcall(registerKit)
        if not ok or not done then
            if ok and reason=="waiting" and clock()-req.at<12 then
                req.next=clock()+.50;BC.pending=req
                if not req.wait then kitLog("waiting for catalog "..tostring(detail));req.wait=true end
                return
            end
            kitLog("stage=register "..tostring(ok and reason or done).." "..tostring(detail))
            BC.restore=false
            return note("Camp Kit registration unavailable. Use Open Camp Kit")
        end
        local purchase,gen,who=Store.purchase()
        if purchase~="owned" then
            if not req.auto then Store.access() end
            return
        end
        if (req.auto or req.repair) and (req.gen~=gen or req.who~=who or req.ped~=r.ped) then return end
        if not finite(gen) or (who~=0x072B3FF4 and who~=0xD058819F) then return end
        if BC.check then return note("Checking Camp Kit") end
        if not req.auto then
            BC.autoOptIn=true
            pcall(function() vise.storage.set("backcountry_tool_v4",true) end)
        end
        local own=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",r.ped,toolId,0,true)
        local n=countKit(r.ped)
        BC.watchUntil=clock()+120;BC.wasTool=nil
        kitLog("before count="..tostring(n).." owned="..tostring(own))
        if own==true then
            if not req.auto then note("Tool detected. Cycle with L2 / R2") end
            return
        end
        local target=kit
        local alternate=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",r.ped,toolId,0,false)
        if alternate~=false then
            if not req.auto then note("Check tent tool. Use Open Camp Kit") end
            return
        end
        do
            local state=BC.checkSpare(r.ped)
            kitLog("alternate before="..tostring(state))
            if state=="ready" then
                if not req.auto then note("Tent tool detected. Cycle with L2 / R2") end
                return
            end
            if state~="empty" then
                if not req.auto then note("Check tent tool. Use Open Camp Kit") end
                return
            end
        end
        if req.repair or n==1 then
            if req.auto and not BC.reserveEnabled then return end
            local current=selected(r.ped)
            local valid,down=pcall(vise.input.pad_is_down,"L1")
            kitLog("repair probe alternate="..tostring(alternate).." selected="..tostring(current))
            if n~=1 or own~=false or alternate~=false or not finite(current) or isKit(current)
                or not valid or down~=false then return note("Check tools with the wheel closed") end
            if BC.repairGen~=gen then BC.repairGen=gen;BC.repairs={} end
            -- Only one manual retry after an accepted auto request that never
            -- appeared. Both identities must pass the full checks again.
            local prior=BC.repairs[who]
            if prior then
                if req.auto or type(prior)~="number" then return note("Use Open Camp Kit") end
                if clock()<prior then return note("Wait a few seconds and try Add again") end
            end
            if not req.repair and not req.auto then
                req.repair=true;req.gen=gen;req.who=who;req.ped=r.ped
                req.next=clock()+1
                BC.pending=req
                return
            end
            if req.next and clock()-req.next>2 then return note("Stay still and try Add again") end
            req.repair=true
            target=BC.reserveId
        elseif n~=0 or own~=false then
            if not req.auto then note("Cannot verify inventory. Use Open Camp Kit") end
            return
        end
        -- An explicit Add request may retry a lost grant after verification.
        if BC.gave and BC.gave.ped==r.ped and BC.gave.gen==gen and BC.gave.who==who
            and (req.auto or clock()-BC.gave.at<10) then
            if not req.auto then note("Already requested. Check the wheel") end
            return
        end
        if req.repair then
            -- Revalidate the existing registration for this save before
            -- making a new request. Reuse the same hash and template.
            if BC.reserveReady and vise.weapon and vise.weapon.list_registered then
                BC.reserveReady=nil
            end
            -- Only a confirmed count-only primary can need the backup.
            -- Registration itself can make a saved tool usable. Read again.
            local valid,ready=pcall(BC.registerReserve)
            if not valid or not ready or BC.reserveState(r.ped)~="empty"
                or countKit(r.ped)~=1
                or read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",r.ped,toolId,0,true)~=false
                or read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",r.ped,toolId,0,false)~=false then
                if not req.auto then note("Check tent tool. Use Open Camp Kit") end
                return
            end
            BC.repairs[who]=true
            -- Remember permission for stale-item recovery, not a second grant.
            BC.reserveEnabled=true
            pcall(function() vise.storage.set("otg_tent_alt_v1",true) end)
        end
        BC.gave={ped=r.ped,gen=gen,who=who,at=clock()}
        if BC.ownerGen~=gen then BC.ownerGen=gen;BC.attempts={} end
        BC.attempts[who]=true
        BC.empty=nil
        local result,why=read("VISE::_GIVE_ITEM_TO_PED","h,u32,i32,i32->i32",r.ped,target,1,2)
        kitLog((req.repair and "alternate grant 469780CC result=" or "one grant request result=")..tostring(result).." detail="..tostring(why))
        BC.check={ped=r.ped,at=clock()+1,untilAt=clock()+5,key=target,auto=req.auto,repair=req.repair,gen=gen,who=who,
            accepted=result==1,first=clock(),emptyOnce=false}
    end
    local ok,restore=pcall(function() return vise.storage.get("backcountry_tool_v4") end)
    BC.restore=ok and restore==true
    BC.autoOptIn=BC.restore
    do
        local success,on=pcall(function() return vise.storage.get("otg_tent_alt_v1") end)
        BC.reserveEnabled=success and on==true
    end
    -- The prior loadout can still be present when the new save becomes
    -- readable. Observe the first minute and recheck after wheel or phone use.
    -- Never write while browsing. One automatic grant per save load and hero.
    local function restoreOwner(now)
        if not BC.autoOptIn or not BC.registered then return end
        local valid,down=pcall(vise.input.pad_is_down,"L1")
        if valid and down then
            BC.browsingKit=true;BC.empty=nil
            return
        end
        if BC.browsingKit then
            BC.browsingKit=nil;BC.ownerProbe=true;BC.ownerAt=now+.4
        end
        if BC.check or BC.page or BC.pending then BC.empty=nil;return end
        if now<(BC.ownerAt or 0) then return end
        BC.ownerAt=now+2
        local status,gen,who=Store.purchase()
        if status~=BC.lastStatus or gen~=BC.lastGeneration or who~=BC.ownerWho then
            kitLog("ownership on load="..tostring(status).." generation="..tostring(gen))
            BC.lastStatus,BC.lastGeneration,BC.ownerWho=status,gen,who
            BC.observeTo=nil;BC.empty=nil;BC.lastKitState=nil
        end
        if status~="owned" or (who~=0x072B3FF4 and who~=0xD058819F) then return end
        if gen~=BC.ownerGen then BC.ownerGen=gen;BC.attempts={};BC.empty=nil end
        if not BC.ownerProbe and not BC.empty and BC.observeTo and now>BC.observeTo then return end
        local r=actor()
        if not free(r) then BC.empty=nil;return end
        if not BC.observeTo then BC.observeTo=now+60 end
        local n=countKit(r.ped)
        local has=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",r.ped,toolId,0,true)
        local state="count="..tostring(n).." owned="..tostring(has)
        if state~=BC.lastKitState or BC.ownerProbe then
            kitLog("wheel check "..state)
            BC.lastKitState=state
        end
        if has==false then
            local spare=BC.checkSpare(r.ped)
            if spare~=BC.lastSpare then kitLog("backup probe="..spare);BC.lastSpare=spare end
            if spare~="empty" then BC.empty=nil;BC.ownerProbe=nil;return end
        end
        if has==true or (n and n>0 and not (n==1 and BC.reserveEnabled)) then
            BC.empty=nil;BC.ownerProbe=nil
            return
        end
        if (n~=0 and n~=1) or has~=false then BC.empty=nil;return end
        if BC.attempts[who] then BC.ownerProbe=nil;BC.empty=nil;return end
        if not BC.empty or BC.empty.who~=who or BC.empty.ped~=r.ped or BC.empty.count~=n or now-BC.empty.at>5 then
            BC.empty={who=who,ped=r.ped,at=now,count=n};return
        end
        -- A saved count can precede the actual wheel loadout. Allow a
        -- third sample for that case, even on the first load of the day.
        if now-BC.empty.at<(n==1 and 3.5 or 1.5) then return end
        BC.empty=nil;BC.ownerProbe=nil
        kitLog("owned kit absent twice, requesting wheel restore")
        wheel(r,{which="wheel",auto=true,at=now,gen=gen,who=who,ped=r.ped})
    end
    if vise.events and vise.events.on then
        pcall(vise.events.on,"rolling_home.backcountry.v1",function(which)
            if which=="open" or which=="wheel" then
                BC.pending={which=which,at=clock()}
                note("Put away the phone and stand still")
            end
        end)
    end
    local sleepRows={{"tri","Sleep"},{"square","Storage"},{"square","Hold to pack up"}}
    local waterRows={{"tri","Freshen up"}}
    local kitRows={{"tri","Camp Kit"}}
    local function station(now,r,kind,rows)
        sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER,true)
        local go=vise.input.just_pressed("T") or vise.input.just_pressed(74)
        if vise.input.pad_just_pressed("TRIANGLE") then BC.hold={at=now,ped=r.ped,kind=kind} end
        local b=BC.hold
        if b then
            if b.ped~=r.ped or b.kind~=kind or now-b.at>1 then BC.hold=nil
            elseif not vise.input.pad_is_down("TRIANGLE") then go=true;BC.hold=nil end
        end
        if kind=="tent" then
            if vise.input.pad_just_pressed("SQUARE") then
                BC.tap={at=now,ped=r.ped,h=camp.tent.h,last=now}
            end
            local tap=BC.tap
            if tap and (tap.ped~=r.ped or tap.h~=camp.tent.h or now<tap.at or now-tap.last>.20) then
                tap=nil;BC.tap=nil
            end
            if tap then tap.last=now end
            local down=vise.input.pad_is_down("SQUARE")
            if Food.hold({h=camp.tent.h,ped=r.ped},now,true) then
                BC.hold=nil;BC.tap=nil;Food.reset();pack("Packing camp",true);return true
            end
            if not down then
                BC.tap=nil
                if (tap and now-tap.at<.60) or vise.input.just_pressed("G") then
                    Cook.kit.storage(r.ped,openMenu,r)
                    return true
                end
            else
                BC.hold=nil
                return true,rows
            end
        end
        if go then
            BC.hold=nil
            if kind=="tent" then sleepMenu(r)
            elseif kind=="water" then rest(r,{wash=true})
            else menuFor(r) end
            return true
        end
        return true,rows
    end
    function BC.tick(now,event,index)
        if BC.restore and now>=(BC.retry or 0) then
            BC.retry=now+4
            local ok1,done,why=pcall(registerKit)
            if not ok1 or done or why~="waiting" then
                BC.restore=false
                if not ok1 or not done then kitLog("restore "..tostring(ok1 and why or done)) end
            end
        end
        restoreOwner(now)
        if BC.check and now>=BC.check.at then
            local check=BC.check
            local p=check.ped
            BC.check=nil
            local currentStatus,currentGen,currentWho=Store.purchase()
            if currentGen==check.gen and currentWho==check.who and currentStatus=="owned"
                and same(p) and read("PLAYER::PLAYER_PED_ID","->h")==p then
                local n=countKit(p,check.key)
                local own=read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",p,check.key,0,true)
                local picked=isKit(selected(p))
                kitLog("after count="..tostring(n).." owned="..tostring(own).." selected="..tostring(picked))
                if n and n>1 then
                    kitLog("extra kit count detected, no further grant")
                    note("Extra kit detected. Use Open Camp Kit")
                elseif own==true or picked then
                    if check.repair then note("Tool detected. Check the wheel")
                    elseif check.auto then kitLog("owned kit restored") else note("Camp Kit received. Check the tools on your wheel") end
                elseif now<check.untilAt then
                    check.emptyOnce=n==0 and own==false and BC.reserveState(p)=="empty"
                    check.at=check.untilAt;BC.check=check
                else
                    if n==0 and own==false then BC.gave=nil end
                    if check.repair and check.auto and check.accepted and check.emptyOnce
                        and n==0 and own==false and BC.reserveState(p)=="empty"
                        and countKit(p)==1 and BC.repairGen==check.gen and BC.repairs
                        and BC.repairs[check.who]==true then
                        BC.repairs[check.who]=check.first+10
                        kitLog("alternate absent at both checks; one manual Add available after cooldown")
                    elseif check.repair then note("Repair unconfirmed. Use Open Camp Kit")
                    elseif check.auto then kitLog("restore unconfirmed, manual retry available")
                    else note("Kit delivery unconfirmed. Use Open Camp Kit") end
                end
            end
        end
        local page=BC.page
        if page then
            local r=actor()
            if not free(r) or r.ped~=page.ped or dist(r.p,page.p)>.40 or now-page.at>45 or now<page.at
                or camp~=page.site or (camp and camp.packing) or ((page.kind=="bed" or page.kind=="storage") and not atTent(r))
                or event=="back" then BC.close();return true end
            sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER,true)
            if event=="picked" then
                local action=page.actions[index]
                BC.close()
                if page.kind=="storage" then
                    if action and action.weapons then
                        if not Cook.kit.weapons then return note("Reload both tent storage scripts") end
                        local previous=camp.record
                        if not previous or not matches(previous,snapshot()) then return note("Reopen saved tent storage") end
                        Cook.kit.weapons(r,action,openMenu,previous,function(rack)
                            local value=previous.token:match("^[^|]+")..rack
                            if not update(previous,value) then return false end
                            camp.record={gen=previous.gen,token=value,rack=rack}
                            BC.rack=rack
                            return true
                        end)
                    else Cook.kit.transfer(action,openMenu,r) end
                elseif page.kind=="shelf" then Store.mark(r,page,action,now)
                elseif page.kind=="provisions" then
                    if action=="buy" then Store.provisions(r,page,now) end
                elseif page.kind=="shop" then
                    if action=="buy" then Store.pay(r,page,now)
                    elseif action=="equip" and now-page.at>=.25 then
                        BC.pending={which="wheel",at=now}
                    elseif action=="test" then
                        local ok,ready,why=pcall(registerKit)
                        kitLog("test only "..tostring(ok and ready).." "..tostring(ok and why or ready))
                        note(ok and ready and "Registered. Check the icon after adding to wheel" or "Wheel unavailable. Phone access only")
                    end
                elseif page.kind=="bed" then bedChoice(r,action) else chooseCamp(r,action) end
            end
            return true
        end
        local req=BC.pending
        if req then
            if now<req.at or now-req.at>18 or vise.story.is_mission_active()~=false then BC.pending=nil;return false end
            if phone() or now-req.at<.35 or (req.next and now<req.next) then return false end
            local who=read("PLAYER::PLAYER_PED_ID","->h")
            if not same(who) or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",who,false,false,false)~=false then
                BC.pending=nil;return false
            end
            local r=actor()
            if not r then return false end
            BC.pending=nil
            if not free(r) then note("Free your hands and try Camp Kit again");return true end
            if req.which=="wheel" then
                wheel(r,req)
            elseif (camp and camp.fixed) or Store.access() then
                if BC.autoOptIn then BC.ownerProbe=true;BC.ownerAt=now+.4 end
                menuFor(r)
            end
            return true
        end
        if Store.tick(now) then BC.shopTicked=true;return true end
        BC.shopTicked=true
        if not BC.hold and not BC.prompt and now<BC.nextProbe then return false end
        BC.nextProbe=now+.15
        BC.prompt=false
        local ped=read("PLAYER::PLAYER_PED_ID","->h")
        if not same(ped) then BC.hold=nil;return false end
        local choice=BC.registered and selected(ped)
        local picked=BC.registered and isKit(choice)
        if BC.watchUntil and now<BC.watchUntil and choice~=BC.wasTool then
            BC.wasTool=choice
            if choice==0x9B1C613C or choice==rod or picked then
                kitLog(picked and "wheel selection=custom" or (choice==rod and "wheel selection=rod" or "wheel selection=stock binoculars"))
            end
        end
        if not picked then BC.selected=nil;BC.selectionAt=nil end
        if not picked and not (camp and camp.fixed and camp.ready and not camp.packing)
            and read("ENTITY::IS_ENTITY_IN_WATER","h->b",ped)~=true then BC.hold=nil;return false end
        local r=actor()
        if picked and BC.selected~=ped then
            if not BC.selectionAt then BC.selectionAt=now;kitLog("selected tent "..tostring(choice)) end
            -- Do not consume L1 or act while browsing other wheel entries.
            local valid,down=pcall(vise.input.pad_is_down,"L1")
            if valid and down then BC.selectionAt=now;return false end
            if now-BC.selectionAt<.22 then return false end
            if not free(r) then
                if now-BC.selectionAt>3 then
                    BC.selected=ped
                    kitLog("selection blocked "..(r and Serving.cabinState(ped) or "not stationary on foot"))
                    if r then note("Stand still with free hands and select Camp Kit") end
                end
                return false
            end
            BC.selected=ped
            if not Store.access() then return true end
            kitLog("opening camp menu")
            menuFor(r)
            return true
        end
        if not free(r) then BC.hold=nil;return false end
        if atTent(r) and dryPed(r) and not Brew.near(r.ped,r.p) then
            BC.prompt=true
            return station(now,r,"tent",sleepRows)
        end
        BC.tap=nil
        if shallow(r) then
            -- Yield the HUD and native Enter control together. Discard any
            -- pending wash so releasing Triangle cannot start it later.
            if vise.exports and vise.exports.call then
                local ok,busy=pcall(vise.exports.call,"off_the_grid.kayak_prompt.v1")
                if ok and busy==true then
                    BC.hold=nil
                    return true
                end
            end
            BC.prompt=true
            return station(now,r,"water",waterRows)
        end
        if picked and (not camp or camp.fixed and not camp.packing and (camp.gear or dist(r.p,camp.origin)>5)) and not (camp and camp.gear and current(nil)) then
            BC.prompt=true
            return station(now,r,"kit",kitRows)
        end
        BC.hold=nil
        return false
    end
end


initBackcountry()

local function tick()
    if not vise.native.available() then
        BC.close();BC.pending=nil
        Brew.fade=nil
        Journey.fade=nil
        if Serving.busy() then Serving.close() end
        Deck.cancel()
        if Cook then Cook.stop() end
        if Home then Home.close() end
        armed=nil;door=nil;job=nil;return
    end
    local now=clock()
    BC.recover(now)
    if BC.rack and BC.rack~="" then
        local ped=call("PLAYER::PLAYER_PED_ID","->h")
        if same(ped) then Cook.kit.guard(ped,now,BC.rack,BC.siteSnapshot) end
    end
    if camp then campTick(now) end
    if camp then guardCamp(camp) end
    if camp and not camp.noLight then
        local ok,msg=pcall(glow,camp,now)
        if not ok then camp.noLight=true;log(msg) end
    end
    Serving.cleanup(now)
    if Journey.fade then return Journey.tick(now) end
    if Brew.fade then
        Brew.tick(now)
        if Serving.busy() then Serving.tick(now) end
        return
    end
    Serving.observe(now)
    -- Observe an active serving while continuing to run the chair scenario.
    -- Other facilities must remain unavailable while holding an item.
    if Seat.active then
        if Serving.busy() then Serving.tick(now) end
        return Seat.tick(now)
    end
    if Serving.busy() then
        if not Serving.tick(now) or not camp or not camp.ready or camp.packing then
            armed=nil;return
        end
        local ped=call("PLAYER::PLAYER_PED_ID","->h")
        local p=pos(ped)
        local r=p and Seat.nearest(ped,p,nil)
        if not r or not stopped(ped) or not Serving.ready(ped,Serving.chairItem(ped)) then
            armed=nil;return
        end
        local held=sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER,true)
        local trigger=vise.input.just_pressed("T")
        if armed then
            if armed.ped~=ped or armed.h~=r.h or dist(armed.p,p)>.45 then armed=nil;return end
            if vise.input.pad_is_down("TRIANGLE") then return end
            armed=nil;trigger=held
        elseif held and vise.input.pad_just_pressed("TRIANGLE") then armed=r;return end
        return Seat.prompt(r,trigger,held,now)
    end
    if Deck.tick(now,current) then return end
    if Cook and Cook.active() then
        return Cook.tick(current(Cook.active()),now)
    end
    local event,index
    if okMenu then event,index=Menu.update() end
    local target=menu or door or job or armed
    if Home and not target and (Home.open() or Home.shortcut()) then
        return Home.mark(current(nil,true),event,index,now)
    end
    if not target and not (Home and Home.open()) then
        if now>=(BC.cooldown or 0) then
            local ok,handled,rows=pcall(BC.tick,now,event,index)
            if not ok then
                BC.close();BC.pending=nil;BC.cooldown=now+3
                log("Backcountry paused: "..tostring(handled))
            elseif handled then return rows end
        end
    end
    if not target and now<scanAt then return end
    local r=current(target)
    if not r or (not r.cooler and not r.fire) then Food.reset() end
    if not r then
        if job then Tow.tick(now) end
        if menu then log("Rear menu closed: player or RV left rear interaction area") end
        close();door=nil;armed=nil;scanAt=now+.16;return
    end
    -- Leave the drop controls alone while carrying another mod's cooler.
    if (r.cooler or r.fridge or r.grill or r.fire) and campBusy(r.ped) then
        armed=nil;Food.reset();return
    end
    if Cook and (r.chair or r.cooler or r.grill or r.fridge or r.fire) and not Cook.handsFree(r.ped) then
        armed=nil;return
    end
    if r.fridge then
        local rows=Cook.cooler(r.ped,now,true)
        return rows
    end
    local held=sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER,true)
    if r.fire then
        armed=nil
        local still=stopped(r.ped)
        if Food.hold(r,now,still) or (still and vise.input.just_pressed("T")) then
            Food.reset()
            Cook.fire(r,now,camp and camp.fixed==true)
            return
        end
        if still then return Brew.hint end
        return
    end
    if r.cooler then armed=nil;return useCooler(r,now) end
    if job then
        Tow.tick(now)
        return
    end
    if menu then
        if now-menu.at>60 then log("Rear menu timed out");return close() end
        -- A one-frame wheel or speed change can occur as the trunk moves.
        -- No action is allowed during this interval, even if Accept was pressed.
        if not parked(r.h) then
            menu.unsettled=menu.unsettled or now
            if event=="back" then return close() end
            if event=="picked" or now-menu.unsettled>=.45 then
                close()
                return note("Park the RV before using rear options")
            end
            return
        end
        menu.unsettled=nil
        if not r.direct and not menu.lidLogged and now>=(menu.nextLid or 0) then
            menu.nextLid=now+.25
            local a=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",r.h,r.profile.doors.rear)
            if not finite(a) or a<.18 or a>=1.2 then
                log("Rear menu kept open: trunk angle "..tostring(a))
                menu.lidLogged=true
            end
        end
        if event=="back" then
            log("Rear menu: back")
            local parent=menu.sleep
            close()
            if parent then show(r,now) end
            return
        end
        if event=="picked" then
            local action=menu.choices[index]
            log("Rear menu selection "..tostring(index).." / "..tostring(action))
            close()
            if action then choose(r,action,now) end
        end
        return
    end
    if door then
        if door.side then
            if r.angle>=.25 or now-door.at>1.75 then
                log("Journey door angle "..tostring(r.angle))
                door=nil;show(r,now)
            end
            return
        end
        if door.closing and r.angle<=.03 then door=nil
        elseif not door.closing and r.angle>=.35 then door=nil;show(r,now)
        elseif now-door.at>3.5 then door=nil;note("Check the rear trunk") end
        return
    end
    if not stopped(r.ped) then armed=nil;return end
    local trigger=vise.input.just_pressed("T")
    if armed then
        if vise.input.pad_is_down("TRIANGLE") then return end
        armed=nil;trigger=held
    elseif held and vise.input.pad_just_pressed("TRIANGLE") then armed=r;return end
    if r.chair then return Seat.prompt(r,trigger,held,now) end
    if r.grill then
        if trigger then untilAt=0 end
        return Cook.grill(r,now,trigger)
    end
    if r.profile==Journey and r.side then
        local canOpen=r.panel and r.angle<=.04
        if trigger then
            if canOpen and parked(r.h) and sent("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",r.h,r.panel,false,false) then
                door={profile=Journey,h=r.h,p=r.p,ped=r.ped,at=now,side=true}
            else show(r,now) end
            return
        end
        if held then return {{"tri",canOpen and "Open side door" or "Cabin options"}} end
        return
    end
    if trigger then
        if r.direct or r.angle>=.35 then show(r,now)
        elseif sent("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",r.h,r.profile.doors.rear,false,false) then
            door={profile=r.profile,h=r.h,p=r.p,ped=r.ped,at=now}
            log("Opening rear trunk")
        else note("Trunk would not open") end
        return
    end
    if held and r.profile==Voyager then return Voyager.rows end
    if held then return r.direct and rearRows or (r.angle>=.35 and gearRows or openRows) end
end
-- Presentation only. All button reads remain in the original gameplay code.
local Hint=(function()
    local ok,D=pcall(require,"ui_kit_draw")
    local found,L=pcall(require,"ui_kit_look")
    local enabled=ok and found and type(D)=="table" and type(L)=="table" and L.hints~=nil
    local white,ink={249,249,249,1},{8,8,10,1}
    local active,usingGame,last,appear=nil,false,nil,0
    local names={tri="Triangle",square="Square",cross="X",circle="Circle",up="D-pad Up",key="Ctrl+Shift+5"}
    local function glyph(k,x,y,d)
        local function disk(r,c) D.shape("circle",x-r,y-r,r*2,r*2,c) end
        local function stroke(a,b,c,e)
            D.line(x+a*d,y+b*d,x+c*d,y+e*d,d*.075,ink)
        end
        disk(d*.5,ink);disk(d*.433,white)
        if k=="tri" then
            stroke(-.266,.185,0,-.268)
            stroke(0,-.268,.266,.185)
            stroke(-.291,.17,.291,.17)
        elseif k=="cross" then
            stroke(-.21,-.21,.21,.21);stroke(-.21,.21,.21,-.21)
        elseif k=="square" then
            D.frame(x-d*.237,y-d*.237,d*.474,d*.474,d*.074,ink)
        elseif k=="circle" then disk(d*.265,ink);disk(d*.19,white)
        elseif k=="up" then
            stroke(0,-.207,0,.24);stroke(-.19,-.018,0,-.223);stroke(0,-.223,.19,-.018)
        end
    end
    local function draw(rows,alpha)
        local H=L.hints
        local edge=D.width()-math.max(H.right,62)
        local x=edge
        local y=math.min(H.cap_top,974)
        local size=D.cap_size(H.cap,"heavy")
        local o=H.outline
        D.set_alpha(alpha)
        for i=#rows,1,-1 do
            local k,label=rows[i][1],string.upper(rows[i][2])
            if k=="key" then label=label.."   [CTRL+SHIFT+5]"
            else
                glyph(k,x-H.button/2,y+H.cap/2,H.button)
                x=x-H.button-H.word_gap
            end
            local opts={size=size,face="heavy",capline=true,tracking=H.tracking,align="right",color=ink}
            D.text(label,x-o,y-o,opts);D.text(label,x+o,y-o,opts)
            D.text(label,x-o,y+o,opts);D.text(label,x+o,y+o,opts)
            opts.color=white;D.text(label,x,y,opts)
            x=x-D.measure(label,size,"heavy",H.tracking)-H.pair_gap
        end
    end
    local function render(rows,now)
        local w,h=vise.ui.viewport_size()
        if type(w)=="number" and type(h)=="number" and w>0 and h>0 then D.set_screen(w,h) end
        D.begin_frame()
        if D.backend()~="game" then D.end_frame();return false end
        local before=D.state and D.state.faults
        local success,why=pcall(draw,rows,math.min(1,.35+math.max(0,now-appear)*6))
        D.set_alpha(1);D.end_frame()
        if not success then error(why) end
        return not before or D.state.faults==before
    end
    local function update(rows)
        active,usingGame=rows,false
        if not rows then last=nil;return end
        local now=vise.time.clock()
        if rows~=last then last,appear=rows,now end
        if enabled then
            local success,result=pcall(render,rows,now)
            if success then usingGame=result
            else
                enabled=false
                vise.log("[RH] HUD text fallback: "..tostring(result))
            end
        end
    end
    local function measure(s)
        if vise.ui.measure_text then
            local pass,a,b=pcall(vise.ui.measure_text,s)
            if pass and type(a)=="number" and a>0 and type(b)=="number" and b>0 then return a,b end
        end
        return #s*9,18
    end
    local function line(s,row,right,warn)
        if not s or s=="" then return end
        local w,h=vise.ui.viewport_size()
        if not w or not h or w<320 or h<200 then return end
        local tw,th=measure(s)
        local count=0
        while tw>w*.87 and #s>9 and count<45 do
            s=string.sub(s,1,-9).."...";tw,th=measure(s);count=count+1
        end
        local x=math.floor(right and (w-.058*h-tw) or (w-tw)*.5)
        local y=math.floor(h*.91-th*.5-row*math.max(th+5,h*.035))
        for _,v in ipairs({{-1,-1},{1,-1},{-1,1},{1,1}}) do
            vise.ui.draw_text(x+v[1],y+v[2],s,0,0,0,.93)
        end
        vise.ui.draw_text(x,y,s,1,warn and .78 or 1,warn and .46 or 1,1)
    end
    local function fallback()
        if usingGame or not active then return end
        local parts={}
        for _,p in ipairs(active) do parts[#parts+1]=string.upper(p[2]).."  ["..names[p[1]].."]" end
        line(table.concat(parts,"      "),0,true)
    end
    return {update=update,fallback=fallback,line=line}
end)()
local errorAt=0
vise.on_tick(function()
    BC.shopTicked=false
    local ok,rows=pcall(tick)
    if not ok then
        pcall(Seat.stop)
        pcall(Serving.close)
        pcall(Deck.cancel)
        if Cook then pcall(Cook.stop) end
        if Home then pcall(Home.close) end
        BC.close();BC.pending=nil
        Journey.fade=nil;Brew.fade=nil;close();door=nil;armed=nil;job=nil
        if camp and not camp.ready and not camp.packing then pack("Setup interrupted") end
        if clock()>=errorAt then log(rows);errorAt=clock()+5 end
    end
    if not ok or not BC.shopTicked then pcall(BC.clearShop) end
    Hint.update(ok and rows or nil)
end)
vise.ui.on_hud(function()
    if Brew.fade then return Brew.draw(clock()) end
    if Journey.fade then return Journey.draw(clock()) end
    Hint.fallback()
    if BC.page and BC.page.marker then pcall(BC.gear.draw,BC.page.marker) end
    if Seat.active then Seat.hud(Hint.line,clock()) end
    if Cook and Cook.active() then return Cook.hud(Hint.line) end
    if clock()<untilAt then Hint.line(notice,1.65,true) end
end)
vise.on_unload(function()
    pcall(BC.clearShop)
    BC.close()
    pcall(Serving.close)
    pcall(Serving.cleanup,clock()+.26)
    pcall(Deck.cancel)
    pcall(Seat.stop)
    if Cook then pcall(Cook.stop) end
    if Home then Home.close() end
    close()
    if camp then stopFire(camp);pcall(cleanup,camp,clock(),true) end
end)
log("1.1.1 ready. Camp Kit equipment and kayak prompt priority enabled.")
