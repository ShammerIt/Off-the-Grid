-- Off the Grid 0.14.34 | profile-aware cabin facilities
-- Timed sink action, food, seating and per-inventory supplies.
local Fleet=require("off_the_grid_profiles")
local P=Fleet.list[1]
local ZERO=string.rep(string.char(0),16)
local okMenu,Menu=pcall(require,"list_menu_helpers")
local names={"cabinet","fridge","bed","sink"}
local marks={}
local bedPose,align,projected,liveBed,bedButton=nil,nil,nil,false,nil
local seatEdit={}
local projectionX,projectionY
local function validPose(q)
    return Fleet.pose(q,P.bed)
end
local initialized=false
local lastRV,stableAt,stablePos,stableRV
local state,armed,menu
local Nap={}
local notice,noticeUntil="",0
local nextRead=0
local reject,nextStatus,lastReject,lastMarkDown= "",0,nil,nil
local function finite(x) return type(x)=="number" and x==x and math.abs(x)<math.huge end
local function vec(x,y,z) if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end end
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function dot(a,b) return a.x*b.x+a.y*b.y end
local function log(s) vise.log("[RHF] "..string.sub(s,1,235)) end
local function note(s) notice,noticeUntil=s,vise.time.clock()+4;log(s) end
local function read(n,s,...) return vise.native.call(n,s,...) end
local function exists(h) return vise.native.handle_valid(h) and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true end
local function clean(h)
    return read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)==false
        and read("ENTITY::_IS_ENTITY_FROZEN","h->b",h)==false
        and read("ENTITY::IS_ENTITY_WAITING_FOR_WORLD_COLLISION","h->b",h)==false
        and read("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
end
local function pos(h) return vec(read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)) end
local function forward(h)
    local d=vec(read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
    if not d then return end
    local n=math.sqrt(d.x*d.x+d.y*d.y)
    if n<.8 or n>1.1 then return end
    return {x=d.x/n,y=d.y/n,z=d.z}
end
local function speed(h)
    local v=read("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    return finite(v) and math.abs(v) or math.huge
end
local function fail(why)
    reject=why
    return nil
end
local function frame(h,p,ped)
    if not exists(h) then return fail("RV handle not valid") end
    local model=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local profile=Fleet.get(model,h)
    if not profile then return fail("RV model mismatch") end
    local o,d=pos(h),forward(h)
    if not o or not d then return fail("RV transform unavailable") end
    if dist(p,o)>profile.cabinRadius then return fail("too far from RV") end
    if speed(h)>.08 then return fail("RV not stationary") end
    if not clean(h) then return fail("RV collision/free state") end
    if read("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)<.993 then return fail("RV not level") end
    if read("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)~=true then return fail("RV wheels not grounded") end
    if read("VEHICLE::_IS_VEHICLE_HANDBRAKE_ON","h->b",h)~=true then return fail("parking brake not confirmed") end
    if read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)~=ZERO then return fail("driver seat not empty") end
    if read("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",ped,h)~=true then return fail("no RV contact") end
    local dx,dy=p.x-o.x,p.y-o.y
    local q=vec(dx*d.y-dy*d.x,dx*d.x+dy*d.y,p.z-o.z)
    if not Fleet.inside(q,profile.cabin.facilities) then return fail("outside facility survey area") end
    return {profile=profile,h=h,ped=ped,p=p,q=q,d=d,o=o}
end
local function current(preferred)
    reject=""
    if not vise.native.available() then return fail("native bridge offline") end
    local ped=read("PLAYER::PLAYER_PED_ID","->h")
    if not exists(ped) then return fail("player unavailable") end
    if read("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false then return fail("player dead/unknown") end
    if read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false then return fail("player seated") end
    if read("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)~=ZERO then return fail("vehicle use handle not empty") end
    if read("PED::IS_PED_ON_FOOT","h->b",ped)~=true then return fail("player not on foot") end
    if read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)~=false then return fail("boarding/unknown") end
    if read("ENTITY::IS_ENTITY_IN_AIR","h->b",ped)~=false then return fail("player airborne/unknown") end
    if read("PED::IS_PED_FALLING","h->b",ped)~=false then return fail("player falling/unknown") end
    if read("PED::IS_PED_RAGDOLL","h->b",ped)~=false then return fail("player ragdoll/unknown") end
    if read("TASK::IS_PED_WALKING","h->b",ped)~=false then return fail("player walking/unknown") end
    if not clean(ped) then return fail("player collision/free state") end
    if speed(ped)>.08 then return fail("player speed > .08") end
    if read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return fail("camera not faded in") end
    local p,f=pos(ped),forward(ped)
    if not p then return fail("player coords unavailable") end
    if not f then return fail("player direction unavailable") end
    local r
    if preferred then
        r=frame(preferred,p,ped)
        if not r then return end
    else r=frame(lastRV,p,ped) end
    if not r then
        local h=read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
        r=frame(h,p,ped)
    end
    if not r then
        local reason=reject
        r=Fleet.nearby(p,function(h) return frame(h,p,ped) end)
        if not r and reject=="RV handle not valid" and reason~="" then reject=reason end
    end
    if not r then return end
    lastRV=r.h
    reject=""
    r.face={x=f.x*r.d.y-f.y*r.d.x,y=f.x*r.d.x+f.y*r.d.y}
    return r
end
local function validMark(m)
    return type(m)=="table" and type(m.q)=="table" and type(m.face)=="table"
        and finite(m.q.x) and finite(m.q.y) and finite(m.q.z)
        and Fleet.inside(m.q,P.cabin.facilities)
        and finite(m.face.x) and finite(m.face.y) and math.abs(dot(m.face,m.face)-1)<.04
end
local function calibration(part)
    local ok,value=pcall(vise.storage.get,Fleet.key(P,part))
    if ok and value==nil and P.seed then
        -- Snapshot placement only. Do not inherit cabinet stock or ownership.
        local seeded,initial=pcall(vise.storage.get,P.seed.."_"..part.."_v1")
        if seeded and type(initial)=="table" then
            local valid=false
            if part=="facilities" then
                local checked={}
                for _,name in ipairs(names) do
                    if validMark(initial[name]) then checked[name]=initial[name];valid=true end
                end
                initial=checked
            elseif part=="bed_pose" then valid=validPose(initial)
            elseif part=="dinette" then valid=Fleet.pose(initial,P.dinette) end
            if valid then
                local saved,result=pcall(vise.storage.set,Fleet.key(P,part),initial)
                log(P.name.." initial "..part..((saved and result==true) and " saved" or " for this session"))
                return true,initial
            end
        end
    end
    return ok,value
end
local function initialize()
    if initialized then return end
    initialized=true
    local ok,value=calibration("facilities")
    if ok and type(value)=="table" then
        for _,n in ipairs(names) do if validMark(value[n]) then marks[n]=value[n] end end
    end
    local got,pose=calibration("bed_pose")
    if got and validPose(pose) then
        bedPose={x=pose.x,y=pose.y,z=pose.z,rot=pose.rot,offset=pose.offset==nil and P.bed.initial.offset or pose.offset}
    end
    local loaded,seat=calibration("dinette")
    if loaded and Fleet.pose(seat,P.dinette) then
        seatEdit.pose=seat
        -- Keep the chosen bench and facing from older installations. Replace
        -- the old floor-height origin once, without touching the bed or sink.
        if P.dinette.seatRoot and seat.heightVersion~=2 then
            seatEdit.pose={x=seat.x,y=seat.y,z=seat.z,rot=seat.rot,offset=P.dinette.seatRoot-seat.z}
            log("Dinette: revised bench height loaded")
        end
        -- Repair the old aisle stop once, preserving the player's bench,
        -- facing, depth and calibrated height. Only save after choosing Sit.
        if P.id=="trotter" and not seat.alignmentVersion and math.abs(seat.x+.45)<.001 then
            seatEdit.pose.x=-.90
            log("Dinette: moved old aisle limit 45 cm toward window")
        end
    end
    log("Facility controls 0.14.34 for "..P.name)
end
local function countMarks()
    local count=0
    for _,n in ipairs(names) do if marks[n] then count=count+1 end end
    return count
end
local function mark(n,r)
    if not P.features[n] then return note("Not available on this RV") end
    if not r or not stableAt or vise.time.clock()-stableAt<.30 then return note("Stand still, then mark "..n) end
    if n~="sink" then
        if r.q.y>P.cabin.wardrobe[4] or r.q.y<P.cabin.wardrobe[3] then return note("Mark cabinet/fridge/bed from the rear access spot") end
        for _,other in ipairs({"cabinet","fridge","bed"}) do
            local m=marks[other]
            if other~=n and m then
                if dist(r.q,m.q)>1.05 then return note("Return near the rear access spot before marking "..n) end
                if dot(r.face,m.face)>.65 then return note("Face "..n.." more distinctly before marking") end
            end
        end
    elseif marks.fridge and dist(r.q,marks.fridge.q)<.25 and dot(r.face,marks.fridge.face)>.65 then
        return note("Move closer to the sink so its access point is distinct from the fridge")
    end
    marks[n]={q=r.q,face=r.face}
    local ok,saved=pcall(vise.storage.set,Fleet.key(P,"facilities"),marks)
    note(string.format("Mapped %s (%d/4) R=%+.3f F=%+.3f Z=%+.3f face=(%+.3f,%+.3f) saved=%s",
        n,countMarks(),r.q.x,r.q.y,r.q.z,r.face.x,r.face.y,tostring(ok and saved==true)))
end
local function facing(r)
    local s=P.dinette
    if P.features.dinette and Fleet.inside(r.q,s.approach) and r.face.x*s.faceX+r.face.y*s.faceY>=s.faceMin then
        return "dinette"
    end
    local best,second,bestKind=-1,-1,nil
    for _,n in ipairs(names) do
        local m=P.features[n] and marks[n]
        if m then
            local range=dist(r.q,m.q)
            local radius=n=="sink" and P.cabin.sinkRadius or P.cabin.useRadius
            local a=dot(r.face,m.face)
            if range<=radius and a>=.78 then
                local score=a-range*.60
                if score>best then second,best,bestKind=best,score,n elseif score>second then second=score end
            end
        end
    end
    if bestKind then return best-second>.10 and bestKind or nil end
    -- The fridge covers a section of the right wall. Keep the exact markers
    -- above authoritative, including a left-facing cabinet across the aisle.
    local m=P.features.fridge and marks.fridge
    if m and math.abs(r.q.z-m.q.z)<=.35 and dot(r.face,m.face)>=.50
        and (r.q.x-m.q.x)^2+(r.q.y-m.q.y)^2<=.88^2 then return "fridge" end
end
local function closeMenu()
    if menu and okMenu then pcall(Menu.close) end
    menu=nil
end
local function openMenu(kind,rows,actions,r)
    if not okMenu or type(Menu)~="table" then return note("Native list menu unavailable") end
    closeMenu()
    -- Keep the fridge list centered in the narrow cabin, independent of camera angle.
    local opts={stay_open=kind=="dinette"}
    if kind~="fridge" then opts.x,opts.y,opts.z=r.p.x,r.p.y,r.p.z end
    local ok,opened,why=pcall(Menu.open,rows,opts)
    if not ok or opened~=true then return note("Menu unavailable: "..tostring(why or opened)) end
    menu={kind=kind,actions=actions or {},h=r.h,ped=r.ped,origin=r.q,at=vise.time.clock(),lying=r.lying==true}
    log("Opened "..kind)
end
-- The real story wardrobe is opened by a separately installed VISE bridge.
-- Never fall back to a fabricated wardrobe or grant/replace clothing.
local bridgeReadyAt,bridgePingAt=-100,-100
local enterAction=vise.joaat("INPUT_ENTER")
local intercepted,interceptFailure=false,false
local wardState="rolling_home.wardrobe.state.v1"
local wardArm="rolling_home.wardrobe.arm.v1"
vise.events.on("rolling_home.wardrobe.status.v1",function(s)
    if s=="ready" then bridgeReadyAt=vise.time.clock()
    elseif s~="closed" and s~="refused" then bridgeReadyAt=-100 end
end)
local function wardrobe(r)
    if P.features.nativeWardrobe==false then return note("Use Square for cabinet storage") end
    local now=vise.time.clock()
    if now-bridgeReadyAt>4 then
        vise.events.emit("rolling_home.wardrobe.ping.v1",true)
        return note("Native wardrobe bridge not ready. Wait, then retry Triangle.")
    end
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false then return note("Wardrobe unavailable during a mission") end
    local called,held=pcall(vise.exports.call,wardArm,r.h,r.ped)
    if not called or held~=true then return note("Cabin not ready for native wardrobe; stand still") end
    closeMenu();state,armed=nil,nil
    bridgeReadyAt=-100
    vise.events.emit("rolling_home.wardrobe.request.v1",true)
    log("Native wardrobe requested; cabin recovery reserved")
end
-- Wake at the next occurrence of the selected game-clock time.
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
local function rest(r,act)
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false or read("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return note("Sleep cancelled; clock or story state changed") end
    if Nap.active then return end
    local h,m=read("CLOCK::GET_CLOCK_HOURS","->i32"),read("CLOCK::GET_CLOCK_MINUTES","->i32")
    if not finite(h) or not finite(m) or h%1~=0 or m%1~=0 or h<0 or h>23 or m<0 or m>59 then return note("Clock read unavailable") end
    if act.contextWake and nextPreset(h)~=act.wakeHour then
        note("Wake-up option changed with the current game time")
        return sleepMenu(r)
    end
    local dest,targetM
    if act.hours==6 or act.hours==8 then
        dest,targetM=(h+act.hours)%24,m
    elseif finite(act.wakeHour) and finite(act.wakeMinute) and act.wakeHour%1==0 and act.wakeMinute%1==0
        and act.wakeHour>=0 and act.wakeHour<=23 and act.wakeMinute>=0 and act.wakeMinute<=59 then
        dest,targetM=act.wakeHour,act.wakeMinute
    else return note("Invalid wake-up time") end
    local minutes=(dest*60+targetM-h*60-m)%1440
    if minutes==0 then return note("Alarm is already at the current time; choose a later time") end
    if r.lying then
        local called,started=pcall(vise.exports.call,"rolling_home.bed.leave.v1",r.h,r.ped,dest,targetM)
        if called and started==true then return note("Sleeping until "..clockLabel(dest,targetM)) end
        return note("Sleep unavailable. Try again from bed")
    end
    -- Standing sleep, including the Trotter alignment menu fallback.
    Nap.active={at=vise.time.clock(),ped=r.ped,h=r.h,q=r.q,o=r.o,profile=r.profile,
        start=h*60+m,minutes=minutes,hour=dest,minute=targetM,check=Fleet.restStart(r.ped,"sleep")}
    armed,state=nil,nil
end
-- The VISE 1.0.2.1 scenario registry lists prop_sink_wash_hands.
-- Use the timed in-place task. No teleport, camera ownership, or task clear.
local WASH_HASH=0xF9EAE62C
local washing
local function freeToWash(ped)
    return read("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",ped)==false
        and read("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==false
        and read("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)==false
        and read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)==false
end
function Nap.draw(now)
    local t=Nap.active
    if not t or now<t.at or now-t.at>2 then return end
    local a=t.done and math.max(0,1-math.max(0,now-t.done-.2)/.36) or math.min(1,(now-t.at)/.32)
    local width,height=vise.ui.viewport_size()
    if finite(width) and finite(height) and width>0 and height>0 then
        vise.ui.draw_rect(0,0,width,height,0,0,0,a,0)
        if a==1 then t.black=now end
    end
end
function Nap.tick(now)
    local t=Nap.active
    if t.done then
        if now>=t.done and now-t.done<.60 then return end
        Nap.active=nil
        local h,m=read("CLOCK::GET_CLOCK_HOURS","->i32"),read("CLOCK::GET_CLOCK_MINUTES","->i32")
        if now>=t.done and now-t.done<2 and finite(h) and finite(m)
            and (h*60+m-t.hour*60-t.minute)%1440<=3 then
            Fleet.restFinish(t.check)
            return note("Rest complete at "..clockLabel(h,m))
        end
        return note("Wake time unconfirmed")
    end
    local ok,stage,h,ped=pcall(vise.exports.call,wardState)
    local story,mission=pcall(vise.story.is_mission_active)
    local r=current(t.h)
    if not ok or stage~="idle" or h~=t.h or ped~=t.ped or not story or mission~=false
        or not r or r.h~=t.h or r.ped~=t.ped or r.profile~=t.profile or facing(r)~="bed"
        or dist(t.q,r.q)>.16 or dist(t.o,r.o)>.10 or not freeToWash(ped)
        or now<t.at or now-t.at>1.2 or read("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then
        Nap.active=nil;return note("Sleep cancelled")
    end
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enterAction,true)
    if not t.black or now<t.black or now-t.black>.20 then return end
    local ch,cm=read("CLOCK::GET_CLOCK_HOURS","->i32"),read("CLOCK::GET_CLOCK_MINUTES","->i32")
    if not finite(ch) or not finite(cm) or (ch*60+cm-t.start)%1440>=math.min(t.minutes,4) then
        Nap.active=nil;return note("Clock changed. Choose another wake time")
    end
    t.done=now
    local sent,result,err=pcall(read,"CLOCK::ADVANCE_CLOCK_TIME_TO","i32,i32,i32->",t.hour,t.minute,0)
    if not sent or result==false or err then Nap.active=nil;return note("Sleep time unconfirmed") end
end
local function wash(r)
    if washing or menu or not freeToWash(r.ped) then return note("Finish the current action first") end
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false then return note("Freshen up unavailable during a mission") end
    washing={h=r.h,ped=r.ped,q=r.q,o=r.o,at=vise.time.clock(),check=Fleet.restStart(r.ped,"wash")}
    armed,state=nil,nil
end
local function washDraw(now)
    local w=washing
    if not w then return false end
    local age=now-w.at
    -- Independent expiry protects the view even if ticks are interrupted.
    if age>2 or age<0 then return false end
    local a=w.started and math.max(0,1-math.max(0,now-w.started-.12)/.38)
        or math.min(1,age/.30)
    if a>0 then
        local width,height=vise.ui.viewport_size()
        if finite(width) and finite(height) and width>0 and height>0 then
            vise.ui.draw_rect(0,0,width,height,0,0,0,a,0)
            if a==1 then w.black=now end
        end
    end
    return true
end
local function stopWash(message)
    washing,armed,state,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil,nil
    if message then note(message) end
end
local function washTick(now)
    local w=washing
    local ok,stage,h,ped=pcall(vise.exports.call,wardState)
    local story,mission=pcall(vise.story.is_mission_active)
    if not ok or stage~="idle" or h~=w.h or ped~=w.ped or not story or mission~=false
        or not vise.native.available() or read("PLAYER::PLAYER_PED_ID","->h")~=ped
        or not exists(h) or not exists(ped) or read("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
        or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false
        or read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)~=false
        or speed(h)>.08 or read("VEHICLE::_IS_VEHICLE_HANDBRAKE_ON","h->b",h)~=true
        or read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true or now<w.at or now-w.at>7 then
        return stopWash("Wash ended")
    end
    local p,o=pos(ped),pos(h)
    if not p or not o or dist(o,w.o)>.10 or dist(p,w.startPos or p)>.65 then
        return stopWash("Left the sink")
    end
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enterAction,true)
    if not w.started then
        local r=current()
        if not r or r.h~=h or r.ped~=ped or facing(r)~="sink" or dist(r.q,w.q)>.12
            or not freeToWash(ped) then return stopWash("Freshen up cancelled") end
        if now-w.at>1.1 then return stopWash("Wash fade unavailable") end
        if not w.black or now-w.black>.20 then return end
        local heading=read("ENTITY::GET_ENTITY_HEADING","h->f32",ped)
        if not finite(heading) then return stopWash("Sink heading unavailable") end
        w.started,w.startPos=now,p
        local called,res,why=pcall(read,"TASK::TASK_START_SCENARIO_IN_PLACE_HASH",
            "h,u32,i32,b,u32,f32,b->",ped,WASH_HASH,3600,true,0,heading,false)
        w.requested=called and res~=false and not why
        if w.requested then vise.events.emit("rolling_home.sink.started.v1",{rv=h,ped=ped}) end
        log("Sink wash scenario requested="..tostring(w.requested))
        return
    end
    local elapsed=now-w.started
    local owned=w.requested and read("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",ped,WASH_HASH)==true
    if owned and not w.seen and read("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==true then
        w.seen=now
        log("In-place sink wash active")
    end
    if not w.cleaned then
        if w.seen then
            if not owned then return stopWash("Wash interrupted") end
            if now-w.seen<.75 then return end
        else
            if elapsed<1.55 then return end
            -- Retain the previously working wash if this build refuses the prop scenario.
            local r=current()
            if not r or r.h~=h or r.ped~=ped or facing(r)~="sink" or not freeToWash(ped) then
                if elapsed<3 then return end
                return stopWash("Wash animation unavailable")
            end
        end
        w.cleaned=true
        local a,b,e=pcall(read,"PED::CLEAR_PED_BLOOD_DAMAGE","h->",ped)
        local c,d,f=pcall(read,"PED::CLEAR_PED_ENV_DIRT","h->",ped)
        if not a or not c or b==false or d==false or e or f then return stopWash("Cleaning unconfirmed") end
        Fleet.restFinish(w.check)
        if not w.seen then return stopWash("Freshened up without animation") end
        note("Freshened up")
    end
    if not owned or elapsed>=5.5 then return stopWash() end
end
-- The first use confirms the bed surface visually. Its proposed anchor is
-- only a starting guess, not an automatic position write.
local function copyPose(q) return {x=q.x,y=q.y,z=q.z,rot=q.rot,offset=q.offset==nil and P.bed.initial.offset or q.offset} end
local function projectPoint(r,x,y,z)
    if not projectionX then projectionX,projectionY=buffer.create(8),buffer.create(8) end
    local ok,on=pcall(read,"GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",
        r.o.x+x*r.d.y+y*r.d.x,r.o.y-x*r.d.x+y*r.d.y,r.o.z+z,projectionX,projectionY)
    if not ok or on~=true then return end
    local a,b=buffer.readf32(projectionX,0),buffer.readf32(projectionY,0)
    if finite(a) and finite(b) and a>=0 and a<=1 and b>=0 and b<=1 then return {x=a,y=b} end
end
local function projectAlignment(r)
    if not align then projected=nil;return end
    local p=projectPoint(r,align.x,align.y,align.z)
    local dir=align.rot==0 and -1 or 1
    if menu and menu.kind=="dinette" then dir=-dir end
    local head=projectPoint(r,align.x,align.y+dir*.70,align.z)
    local feet=projectPoint(r,align.x,align.y-dir*.70,align.z)
    projected=p and {center=p,head=head,feet=feet} or nil
end
local function startBed(r,q)
    if not validPose(q) then return note("Bed alignment required") end
    local called,started=pcall(vise.exports.call,"rolling_home.bed.enter.v1",r.h,r.ped,q)
    if called and started==true then
        state,armed=nil,nil
        return true
    end
    note("Bed not ready; stand still and close game menus")
    return false
end
local function setupBed(r)
    if not align then align=copyPose(bedPose or P.bed.initial) end
    projectAlignment(r)
    local rows={"Confirm center and lie down","Lower body 10 cm","Raise body 10 cm",
        "Move toward rear 10 cm","Move toward front 10 cm","Move left 10 cm","Move right 10 cm",
        "Raise mattress marker 10 cm","Lower mattress marker 10 cm","Reverse pose",
        "Sleep from aisle (no animation)","Cancel"}
    openMenu("bed",rows,{{align="confirm"},{doffset=-.10},{doffset=.10},{dy=-.10},{dy=.10},{dx=-.10},{dx=.10},{dz=.10},{dz=-.10},
        {align="reverse"},{align="fallback"}},r)
    if menu then menu.alignment=true end
end
local function bedChoice(r,act,alignment)
    if not act then return end
    if alignment then
        if act.align=="confirm" then
            if not projected or not projected.center then return note("Mattress marker is off screen; face bed and retry") end
            local q=copyPose(align)
            if startBed(r,q) then
                bedPose=q
                pcall(vise.storage.set,Fleet.key(P,"bed_pose"),q)
                align,projected=nil,nil
            end
            return
        elseif act.align=="fallback" then align,projected=nil,nil;return sleepMenu(r)
        elseif act.align=="reverse" then align.rot=1-align.rot
        else
            local clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
            align.x=clamp(align.x+(act.dx or 0),P.bed.limits[1],P.bed.limits[2])
            align.y=clamp(align.y+(act.dy or 0),P.bed.limits[3],P.bed.limits[4])
            align.z=clamp(align.z+(act.dz or 0),P.bed.limits[5],P.bed.limits[6])
            local spec=P.bed
            align.offset=clamp(align.offset+(act.doffset or 0),math.max(spec.low,spec.minRoot-align.z),
                spec.maxRoot and math.min(spec.high,spec.maxRoot-align.z) or spec.high)
        end
        return setupBed(r)
    end
    if act.hours or act.wakeHour~=nil then return rest(r,act) end
    if act.alarm=="main" then return sleepMenu(r)
    elseif act.alarm=="period" then return alarmPeriods(r)
    elseif act.alarm=="hour" then return alarmHours(r,act.start)
    elseif act.alarm=="minute" then return alarmMinutes(r,act.hour,act.start) end
end
-- The native plugin takes a single whitelisted food request. Success is verified
-- separately against the same player's inventory, even after a submitted reply.
local Food=(function()
    local M={}
    local source="F"
    local serial=0
    local result,tag
    local denied={noslot="No room for ",busy="Wait a moment before taking ",changed="Stand still to take ",
        refused="Could not take ",unsupported="Pantry unavailable on this build: ",fault="Pantry stopped: "}
    if vise.events and vise.events.on then
        vise.events.on("rolling_home.food.result.v1",function(s)
            if type(s)~="string" then return end
            local n,status=s:match("^"..source..":(%d+):(%a+)$")
            if n and tonumber(n)==tag then result=status end
        end)
    end
    function M.send(id,hash)
        serial=serial%1000000000+1
        tag=serial;result=nil
        local ok,ret=pcall(function()
            return vise.events.emit("rolling_home.food.request.v1",string.format("%s:%d:%08X:%d",source,id,hash,tag))
        end)
        return ok and ret~=false
    end
    function M.problem(name,expired)
        if result and denied[result] then return denied[result]..name end
        if expired then
            if not result then return "Pantry plugin not responding. Check plugins folder" end
            return "No "..name.." added. Check pocket space"
        end
    end
    local actions={}
    for _,name in ipairs({"INPUT_JUMP","INPUT_RELOAD","INPUT_MELEE_ATTACK","INPUT_MELEE_ATTACK_LIGHT",
        "INPUT_MELEE_ATTACK_HEAVY","INPUT_MELEE_BLOCK","INPUT_MELEE_GRAPPLE","INPUT_MELEE_GRAPPLE_ATTACK"}) do
        actions[#actions+1]=vise.joaat(name)
    end
    function M.block()
        for _,id in ipairs(actions) do
            vise.native.call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,id,true)
        end
    end
    return M
end)()

-- Cabinet stock retains its inventory IDs. Fridge selections go to the game pickup task.
local Fridge=(function()
    -- These catalog entries belong to cabinet storage, including existing saves.
    local stock={
        {"Sandwich",0xB34B51F9},
        {"Apple",0xF7680B7A},
        {"Empanada",0x835296DD},
        {"Granola Bar",0x9ACF60DC},
        {"Phat Chips",0x1BFBEE46},
        {"Bottled Water",0x69BC5388},
        {"eCola",0x74D97430},
        {"Sprunk",0x3F9C09B6},
        {"Blitz Berry Smoothie",0x24E8FFC5},
        {"Logger Beer",0x1B00D542},
    }
    local pending
    local function available(r)
        local ok,active=pcall(vise.story.is_mission_active)
        return ok and active==false and facing(r)=="fridge" and freeToWash(r.ped)
    end
    local inventory,quantity
    local function open(r)
        if pending then return note("Checking inventory") end
        if not available(r) then return note("Fridge unavailable right now") end
        local rows,actions={},{}
        for _,group in ipairs({Fleet.foods,Fleet.drinks}) do
            for _,entry in ipairs(group) do
                rows[#rows+1]=entry[2]
                actions[#actions+1]=entry
            end
        end
        -- The current cookout portion follows the stocked items.
        local ok,label,token=pcall(vise.exports.call,"rolling_home.cookout.v1",r.ped)
        if ok and type(label)=="string" and type(token)=="string" then
            rows[#rows+1]=label
            actions[#rows]={cookout=token}
        end
        armed=nil
        openMenu("fridge",rows,actions,r)
    end
    inventory=function(ped)
        local id=read("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED","h->i32",ped)
        if finite(id) and id~=-1 and read("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)==true then return id end
    end
    quantity=function(id,hash)
        local ok,q=pcall(read,"INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID","i32,u32,b->u64",id,hash,false)
        if not ok then return nil end
        -- The native bridge represents u64 results as hexadecimal strings.
        if type(q)=="string" and q:match("^0[xX]%x+$") then q=tonumber(q:sub(3),16) end
        if finite(q) and q>=0 and q<=999999 and q%1==0 then return q end
    end
    local function take(r,entry,reserve)
        if not entry then return end
        if pending then return note("Checking inventory") end
        if reserve then
            if facing(r)~="cabinet" or not freeToWash(r.ped) then return end
        elseif not available(r) then return end
        if entry.cookout then
            local ok,msg=pcall(vise.exports.call,"rolling_home.cookout.v1",r.ped,entry.cookout)
            return note(ok and type(msg)=="string" and msg or "Check the fridge again")
        end
        if not reserve then
            local ok,started,msg=pcall(vise.exports.call,"rolling_home.fridge.hand.v1",r.ped,entry[1])
            if not ok or started~=true then
                return note(ok and type(msg)=="string" and msg or "Update the Off the Grid rear script")
            end
            armed,state=nil,nil
            log("Native fridge request: "..entry[1])
            return
        end
        local ok,id=pcall(inventory,r.ped)
        if not ok or not id then return note("Player inventory unavailable") end
        local name,hash=entry[1],entry[2]
        local before=quantity(id,hash)
        if not before then return note("Could not check inventory for "..name) end
        if not Food.send(id,hash) then return note("Pantry plugin unavailable") end
        local now=vise.time.clock()
        pending={ped=r.ped,id=id,name=name,hash=hash,before=before,check=now+.12,deadline=now+3,reserve=reserve}
        log("Cabinet request sent for "..name..", starting quantity "..tostring(before))
    end
    local function tick(now)
        local p=pending
        if not p or now<p.check then return end
        p.check=now+.2
        local ok,player=pcall(read,"PLAYER::PLAYER_PED_ID","->h")
        if not ok or player~=p.ped then pending=nil;return end
        local valid,id=pcall(inventory,player)
        if not valid or id~=p.id then pending=nil;return note("Inventory changed. Check your items.") end
        local count=quantity(id,p.hash)
        if count and p.before and count>p.before then
            pending=nil
            if p.reserve then p.reserve() end
            note("Picked up "..p.name.."  |  In inventory: "..count)
        else
            local why=Food.problem(p.name,now>=p.deadline)
            if why then pending=nil;note(why) end
        end
    end
    return {open=open,take=take,tick=tick,inventory=inventory,quantity=quantity,stock=stock}
end)()
function seatEdit.save(pose)
    seatEdit.pose=copyPose(pose)
    seatEdit.pose.heightVersion=2
    seatEdit.pose.alignmentVersion=1
    local saved,result=pcall(vise.storage.set,Fleet.key(P,"dinette"),seatEdit.pose)
    if not saved or result~=true then log("Seat position retained for this session only") end
end
local function sit(r,pose)
    if not freeToWash(r.ped) then return note("Finish the current action first") end
    local ok,res=pcall(vise.exports.call,"rolling_home.bed.enter.v1",r.h,r.ped,pose,"dinette")
    if not ok or res~=true then return note("Stand in the aisle next to the marked cushion") end
    state,armed,seatEdit.active,seatEdit.pending=nil,nil,false,nil
    seatEdit.save(pose)
end
local function setupSeat(r,act)
    if not align then
        align=copyPose(seatEdit.pose or P.dinette.initial)
    end
    if act then
        if act.confirm then
            if not projected or not projected.center then return note("Turn toward the cushion to see the marker") end
            local q=copyPose(align)
            closeMenu()
            align,projected=nil,nil
            return sit(r,q)
        end
        local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
            align.x=clamp(align.x+(act.dx or 0),P.dinette.limits[1],P.dinette.limits[2])
            align.y=clamp(align.y+(act.dy or 0),P.dinette.limits[3],P.dinette.limits[4])
            align.z=clamp(align.z+(act.dz or 0),P.dinette.limits[5],P.dinette.limits[6])
            local spec=P.dinette
            align.offset=clamp(align.offset+(act.body or 0),math.max(spec.low,spec.minRoot-align.z),
                spec.maxRoot and math.min(spec.high,spec.maxRoot-align.z) or spec.high)
        if act.height then align.offset=(spec.seatRoot or (spec.initial.z+spec.initial.offset))-align.z end
        if act.reset then align=copyPose(P.dinette.initial) end
        if act.flip then align.rot=1-align.rot end
        if act.swap then
            if align.y<P.dinette.mid then align.y,align.rot=P.dinette.seatB,1 else align.y,align.rot=P.dinette.seatA,0 end
        end
    end
    if menu and menu.kind=="dinette" then
        menu.at=vise.time.clock()
        projectAlignment(r)
        return
    end
    openMenu("dinette",{"Confirm cushion and sit","Other bench","Face opposite way",
        "Toward front 10 cm","Toward rear 10 cm","Toward window 5 cm","Toward aisle 5 cm",
        "Raise seat 5 cm","Lower seat 5 cm","Reset height","Reset entire seat","Cancel"},
        {{confirm=true},{swap=true},{flip=true},{dy=.10},{dy=-.10},{dx=-.05},{dx=.05},
        {body=.05},{body=-.05},{height=true},{reset=true}},r)
    if menu then menu.alignment=true;projectAlignment(r) end
end
local Cabinet=(function()
    -- Only query the live catalog. No grant, replacement or removal of guns.
    local labels={
        [0x92F5E3A1]=".357 Magnum",
        [0x88DF12FD]=".44 Magnum",
        [0x3053EF4E]=".50 Cal Pistol",
        [0x534C170A]="Advanced Sniper Rifle",
        [0xA8E92E55]="Assault Machine Gun",
        [0xA13BCF8E]="Assault Rifle",
        [0xB935906B]="Assault Rifle",
        [0xE9203A47]="Assault Rifle",
        [0xDBF16A2E]="Assault SMG",
        [0x886950EC]="Auto Shotgun",
        [0xB6617F6E]="Automatic Pistol",
        [0x433E022D]="Battle Rifle",
        [0xCD64ED9F]="Bullpup Rifle",
        [0xBB05E17E]="Burst Pistol",
        [0xB4CEB6BD]="Carbine Rifle",
        [0xB2051B12]="Combat Machine Gun",
        [0x0A1A9ED3]="Combat Rifle",
        [0x5C8D3FBB]="Combat SMG",
        [0xF83634D3]="Combat Shotgun",
        [0xDE4AFAD0]="Combat Sniper Rifle",
        [0x88996B66]="Compact Assault Rifle",
        [0x23046C43]="Compact Military SMG",
        [0xC911BFE8]="Compact Pistol",
        [0x7351511C]="Compact Revolver",
        [0x820C695B]="Comshot 12 Shotgun",
        [0xF8633A63]="Deever Tech DSG SMG",
        [0x9BADFC50]="Double Action Revolver",
        [0xD5CBE3C6]="Double Barrel Shotgun",
        [0x79ED8F18]="Duke 1922 Pistol",
        [0x54BE4720]="Duke 556 Assault Rifle",
        [0x98FD64C0]="Duke Mustang .357 Revolver",
        [0x9A4E3D8B]="FF-50 Sniper",
        [0xE41ED6A6]="FF-SR Sniper",
        [0xF6850EB5]="FRA Assault Rifle",
        [0xDA8C5BF2]="Girardi AZ1200 Shotgun",
        [0xBA57F42A]="Girardi ES18 Pistol",
        [0x7A06F871]="Girardi ES9 Pistol",
        [0x90617EE6]="Girardi Super400 Shotgun",
        [0x1E83BCDB]="Girardi Verro Shotgun",
        [0x57B99612]="Gorse 425 Shotgun",
        [0x29A36C83]="H&L .38 Revolver",
        [0xFA94B2A7]="H&L Mediator Rifle",
        [0x57F8C9B6]="H&L Morgan Revolver",
        [0xEF095C0C]="Heathen Assault Rifle",
        [0x8FC7EF8A]="Heavy Pistol",
        [0x3058D715]="Heavy Revolver",
        [0x4CAA58EA]="Heavy SMG",
        [0x3FE3E5E2]="Heavy Shotgun",
        [0xBD56DB74]="Heavy Sniper Rifle",
        [0xD9B59571]="Hunting Sniper Rifle",
        [0xA4C79BDE]="KVGA-12 Shotgun",
        [0xE1697765]="KZ-59 Assault Rifle",
        [0x83E01A9B]="Kalinga .50 Pistol",
        [0x5875B5DC]="Klose K17",
        [0x58A6DAA2]="Klose K17 MCD",
        [0xA3A53E1C]="Klose K17 MCD Pistol",
        [0x857A5CD9]="Klose K17 Pistol",
        [0xFE23E55B]="Kozlov Hind Assault Rifle",
        [0x331E81BD]="LMG 6 Machine Gun",
        [0x55230E04]="Laird 350 Sniper",
        [0xFE4F1686]="M306 Rifle",
        [0x260E29A8]="M306 TMR Rifle",
        [0x731A673B]="MK Longshot Shotgun",
        [0xAFA633BB]="MK Shortstraw Shotgun",
        [0xAA6E1BAB]="Machine Gun",
        [0x91565D94]="Machine Pistol",
        [0xEAF37D56]="Magnum Revolver",
        [0x49C9C264]="Marksman Elite Rifle",
        [0x5CDDCF5F]="Marksman Rifle",
        [0x34AF1DB6]="Micro SMG",
        [0x72D1DA9D]="Military Pistol",
        [0xD993F28B]="Military SMG",
        [0x0CFB4649]="Moreland 850 Shotgun",
        [0xBD7738E4]="Nipper .38 Pistol",
        [0xE8200B5D]="PD-90 SMG",
        [0x7F0243FE]="Pistol",
        [0xBA5C92A6]="Pistol",
        [0xF802B279]="Pump Action Shotgun",
        [0x0D8D730A]="Revolver",
        [0x062A5E7F]="SM-69 Sniper",
        [0xBCD8E602]="SMG",
        [0x7B06C824]="SMS-01 Sniper",
        [0x61608186]="Schlamm DRX Pistol",
        [0x457BFA09]="Schlamm DW-9 SMG",
        [0x0905EDB5]="Scorpio Akulus Revolver",
        [0x47DA1DB2]="Semi-Auto Shotgun",
        [0xD75ABF0B]="Semi-Auto Stubby Shotgun",
        [0xC79AFBE5]="Service Pistol",
        [0x4ACFC529]="Shotgun",
        [0xE33BF980]="Shotgun",
        [0xCF54BB17]="Shrewsbury Drifter Shotgun",
        [0x07CF1F5A]="Shrewsbury Hobo Shotgun",
        [0x369B15FB]="Small Game Rifle",
        [0xF31CA13A]="Small Game Rifle",
        [0xC5377222]="Sniper Rifle",
        [0xD25BA34B]="Special Carbine",
        [0x1EA1A5F8]="Special Revolver",
        [0x9FEF19BC]="Sporting Shotgun",
        [0x40A09237]="Sporting Sniper Rifle",
        [0x632318EC]="Stubby Shotgun",
        [0x3AE85D33]="Tactical Pistol",
        [0x0E1E5FB9]="Tactical Rifle",
        [0x8B79A666]="Tactical Rifle",
        [0xD61F5F2D]="Tactical SMG",
        [0x7DA48F3F]="Type 9 SMG",
        [0xAC7C117B]="VF-G1 Assault Rifle",
        [0x4BEF5D10]="VF5 SMG",
        [0x7074FFEF]="VF5C SMG",
        [0x24784CF6]="Vatra SMG",
        [0x243A8090]="W-10 SMG",
        [0x7537DA1A]="W-14 Rifle",
        [0x2B9F448B]="W-22 Small Game Rifle",
        [0xF30B0622]="WCR1 Compact Revolver",
    }
    local groups={GROUP_PISTOL="Pistol",GROUP_REVOLVER="Revolver",GROUP_RIFLE="Rifle",
        GROUP_SMG="SMG",GROUP_MG="MG",GROUP_SHOTGUN="Shotgun",GROUP_SNIPER="Sniper",GROUP_REPEATER="Rifle"}
    local shelves={}
    local selecting
    local function vehicleId(rv)
        if read("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY","h->b",rv)~=true then return end
        local id=read("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE","h->i32",rv)
        if finite(id) and id~=0 and id~=-1 and id%1==0
            and read("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)==true
            and read("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",id)==rv then return id end
    end
    local function shelf(r)
        local ok,id=pcall(vehicleId,r.h)
        local key=ok and id and Fleet.pantry(r.profile,id) or nil
        local found,order,stock=pcall(vise.exports.call,"rolling_home.order.pantry.v1",r.h)
        if not found or type(order)~="string" or type(stock)~="table" then order=nil end
        local cached=shelves[r.h]
        if cached and cached.key==key and cached.order==order then return cached end
        local result={key=key,id=ok and id or nil,counts={},order=order,rv=r.h}
        local saved
        if order then
            saved=stock
        elseif key then
            local got,data=pcall(vise.storage.get,key)
            if got and type(data)=="table" then saved=data end
        end
        for _,entry in ipairs(Fridge.stock) do
            local n=saved and saved[entry[1]]
            result.counts[entry[1]]=finite(n) and n>=0 and n<=24 and n%1==0 and n or 0
        end
        shelves[r.h]=result
        return result
    end
    local function change(bin,name,n)
        bin.counts[name]=bin.counts[name]+n
        if bin.order then
            local ok,stored=pcall(vise.exports.call,"rolling_home.order.pantry.v1",bin.rv,bin.order,bin.counts)
            return ok and stored==true
        end
        if not bin.key then return false end
        local ok,stored=pcall(vise.storage.set,bin.key,bin.counts)
        return ok and stored==true
    end
    local function supplies(r,stocking)
        local bin=shelf(r)
        local rows,acts={},{}
        for _,entry in ipairs(Fridge.stock) do
            local name=entry[1]
            local n=bin.counts[name]
            if stocking or n>0 then
                rows[#rows+1]=(stocking and "Store " or "Take ")..name.." ("..n..")"
                acts[#rows]={mode=stocking and "put" or "take",entry=entry,bin=bin}
            end
        end
        if #rows==0 then rows[1]={text="Cabinet empty",enabled=false} end
        rows[#rows+1]="Back";acts[#rows]={mode="home"}
        openMenu("cabinet",rows,acts,r)
    end
    local function source(ped,hash,inv,rvInv)
        local ok,held=pcall(read,"WEAPON::IS_PED_CARRYING_WEAPON","h,u32->b",ped,hash)
        if ok and held==true then return "Carried" end
        local got,owned=pcall(read,"WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",ped,hash,0,true)
        if got and owned==true then return "Owned" end
        if inv and (Fridge.quantity(inv,hash) or 0)>0 then return "Locker" end
        if rvInv and (Fridge.quantity(rvInv,hash) or 0)>0 then return "RV" end
    end
    local function guns(r,page)
        local ok,cat=pcall(function() return vise.weapon.catalog() end)
        if not ok or not cat or not cat.available then return note("Weapon catalog unavailable") end
        local valid,inv=pcall(Fridge.inventory,r.ped)
        local rvInv=shelf(r).id
        local list,seen={},{}
        for _,gun in ipairs(cat.weapons) do
            local hash=gun.hash
            if groups[gun.group] and finite(hash) and hash~=0 and not seen[hash] then
                seen[hash]=true
                local where=source(r.ped,hash,valid and inv,rvInv)
                if where then
                    local name=labels[hash] or string.format("%s %04X",groups[gun.group],hash%65536)
                    list[#list+1]={mode="equip",hash=hash,name=name,where=where}
                end
            end
        end
        table.sort(list,function(a,b)
            if (a.where=="Carried")~=(b.where=="Carried") then return b.where=="Carried" end
            if a.name==b.name then return a.hash<b.hash end
            return a.name<b.name
        end)
        local rows,acts={},{}
        local first=(page-1)*9+1
        for i=first,math.min(first+8,#list) do
            local g=list[i]
            rows[#rows+1]=g.name.."  /  "..g.where
            acts[#rows]=g
        end
        if #rows==0 then rows[1]={text="No owned guns found",enabled=false} end
        if first+8<#list then rows[#rows+1]="Next";acts[#rows]={mode="guns",page=page+1} end
        if page>1 then rows[#rows+1]="Previous";acts[#rows]={mode="guns",page=page-1} end
        rows[#rows+1]="Back";acts[#rows]={mode="home"}
        log("Cabinet loadout: "..#list.." guns found")
        openMenu("cabinet",rows,acts,r)
    end
    local function open(r)
        openMenu("cabinet",{"Weapon loadout","Take supplies","Stock from fridge","Close"},
            {{mode="guns",page=1},{mode="supply"},{mode="stock"}},r)
    end
    local function choose(r,a)
        if not a or facing(r)~="cabinet" or not freeToWash(r.ped) then return end
        local ok,mission=pcall(vise.story.is_mission_active)
        if not ok or mission~=false then return end
        if a.mode=="home" then return open(r) end
        if a.mode=="guns" then return guns(r,a.page) end
        if a.mode=="stock" or a.mode=="supply" then return supplies(r,a.mode=="stock") end
        if a.mode=="equip" then
            if selecting then return note("Checking loadout") end
            local valid,inv=pcall(Fridge.inventory,r.ped)
            if not source(r.ped,a.hash,valid and inv,shelf(r).id) then return note("Gun no longer available") end
            local called,result,err=pcall(read,"WEAPON::SET_CURRENT_PED_WEAPON","h,u32,b,i32,b,b,i32->",
                r.ped,a.hash,true,0,false,false,0)
            if not called or result==false or err then return note("Unable to equip "..a.name) end
            selecting={ped=r.ped,gun=a,at=vise.time.clock()}
            return
        end
        local bin=shelf(r)
        if bin~=a.bin then return note("Cabinet changed") end
        local name=a.entry[1]
        if a.mode=="put" then
            if bin.counts[name]>=24 then return note("Shelf full") end
            local stored=change(bin,name,1)
            return note("Stored "..name.." x"..bin.counts[name]..(stored and "" or " (session only)"))
        end
        if a.mode=="take" and bin.counts[name]>0 then
            return Fridge.take(r,a.entry,function() change(bin,name,-1) end)
        end
    end
    local function tick(now)
        local q=selecting
        if not q or now-q.at<.15 then return end
        if read("PLAYER::PLAYER_PED_ID","->h")~=q.ped then selecting=nil;return end
        local ok,chosen=pcall(read,"WEAPON::GET_SELECTED_PED_WEAPON","h->u32",q.ped)
        if ok and chosen==q.gun.hash then
            selecting=nil;note("Equipped "..q.gun.name)
        elseif now-q.at>2 then
            selecting=nil;note("Could not confirm "..q.gun.name.." on the weapon wheel")
        end
    end
    return {open=open,choose=choose,tick=tick}
end)()
local function handleMenu(r)
    if menu.alignment then projectAlignment(r) end
    local ok,event,row=pcall(Menu.update)
    if not ok or event=="back" then closeMenu();align,projected=nil,nil;return end
    if event=="picked" then
        local act,kind,alignment=menu.actions[row],menu.kind,menu.alignment
        if kind=="dinette" and act then return setupSeat(r,act) end
        closeMenu()
        if kind=="bed" then return bedChoice(r,act,alignment) end
        if kind=="fridge" then return Fridge.take(r,act) end
        if kind=="cabinet" then return Cabinet.choose(r,act) end
        if kind=="dinette" then
            align,projected=nil,nil
        end
    end
end
local jumpAction,reloadAction=vise.joaat("INPUT_JUMP"),vise.joaat("INPUT_RELOAD")
local phoneAction=vise.joaat("INPUT_PHONE")
local phoneWasOpen=false
-- Sample key edges even during menus so a held key cannot act on return.
-- Use Windows virtual keys directly to avoid remote keyboard layout aliases.
local bedKeys={74,37,38,39,40,75,76}
local heldKeys,tapped={},{}
local pendingJ
local function readBedKeys()
    local plain=not vise.input.is_down("CTRL") and not vise.input.is_down("SHIFT") and not vise.input.is_down("ALT")
    for _,vk in ipairs(bedKeys) do
        local down=vise.input.is_down(vk)
        tapped[vk]=plain and not heldKeys[vk] and (down or vise.input.just_pressed(vk))
        heldKeys[vk]=down
    end
end
-- Suppress the native phone and special HUD while lying down. Keep seat controls independent.
local bedPad={cancel=vise.joaat("INPUT_CELLPHONE_CANCEL"),hud=vise.joaat("INPUT_HUD_SPECIAL")}
function bedPad.onCall()
    local api=vise.gameui and vise.gameui.phone
    if not api or not api.call_state then return false end
    local ok,c=pcall(api.call_state)
    return not ok or (type(c)=="table" and (c.is_on_call or c.state=="ringing" or c.state=="connected"))
end
function seatEdit.controls(rv,ped)
    if tapped[75] or vise.input.pad_just_pressed("SQUARE") then
        seatEdit.active=not seatEdit.active
        seatEdit.depth=false
        noticeUntil=0
    end
    if not seatEdit.active or not seatEdit.pose then return end
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,phoneAction,true)
    if tapped[74] or vise.input.pad_just_pressed("TRIANGLE") then
        seatEdit.depth=not seatEdit.depth
        noticeUntil=0
        return
    end
    local lower=tapped[40] or vise.input.pad_just_pressed("DPAD_DOWN")
    local raise=tapped[38] or vise.input.pad_just_pressed("DPAD_UP")
    local left=tapped[37] or vise.input.pad_just_pressed("DPAD_LEFT")
    local right=tapped[39] or vise.input.pad_just_pressed("DPAD_RIGHT")
    if seatEdit.pending or (lower==raise and left==right) or ((lower or raise) and (left or right)) then return end
    local q=copyPose(seatEdit.pose)
    local spec=P.dinette
    if left or right then
        local dx=(left and -.05 or .05)*(q.rot==1 and -1 or 1)
        q.x=math.max(spec.limits[1],math.min(spec.limits[2],q.x+dx))
        if math.abs(q.x-seatEdit.pose.x)<.001 then
            local edge=dx>0 and "Aisle limit" or "Window limit"
            local other=dx>0 and "window" or "aisle"
            return note(edge.."  |  "..(left and "Right" or "Left").." toward "..other)
        end
    elseif seatEdit.depth then
        local first=q.y<spec.mid
        local lo=first and spec.limits[3] or spec.mid+.15
        local hi=first and spec.mid-.15 or spec.limits[4]
        local dy=(raise and .05 or -.05)*(first and 1 or -1)
        q.y=math.max(lo,math.min(hi,q.y+dy))
        if math.abs(q.y-seatEdit.pose.y)<.001 then return note(raise and "Table limit" or "Backrest limit") end
    else
        local lo=math.max(spec.low,spec.minRoot-q.z+.00001)
        local hi=math.min(spec.high,spec.maxRoot-q.z-.00001)
        q.offset=math.max(lo,math.min(hi,q.offset+(lower and -.05 or .05)))
        if math.abs(q.offset-seatEdit.pose.offset)<.001 then return note("Seat height limit") end
    end
    local ok,accepted=pcall(vise.exports.call,"rolling_home.dinette.height.v1",rv,ped,q.offset,q.x,q.y)
    if ok and accepted==true then
        seatEdit.pending={rv=rv,ped=ped,pose=q,slide=left or right,depth=q.y~=seatEdit.pose.y}
        noticeUntil=0
    else note("Wait for the RV to settle") end
end
local function bedSession(now)
    local ok,stage,rv,ped,x,y,z,phone,offset,seatX,seatY=pcall(vise.exports.call,"rolling_home.bed.state.v1")
    if ok and stage~="idle" and stage~="seated" and not phone then
        pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,phoneAction,true)
        pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,bedPad.hud,true)
    end
    if not ok or stage~="resting" or not phone then bedPad.backAt=nil end
    if not ok or stage=="idle" then
        seatEdit.active,seatEdit.pending=false,nil
        if liveBed then closeMenu();bedButton=nil end
        liveBed,phoneWasOpen=false,false
        return false
    end
    seatEdit.seated=stage=="seated"
    if seatEdit.seated and seatEdit.pending then
        local t=seatEdit.pending
        seatEdit.pending=nil
        if t.rv==rv and t.ped==ped and finite(offset) and math.abs(offset-t.pose.offset)<.0001
            and (not t.slide or (finite(seatX) and math.abs(seatX-t.pose.x)<.0001))
            and (not t.depth or (finite(seatY) and math.abs(seatY-t.pose.y)<.0001)) then
            seatEdit.save(t.pose)
        else note("Seat change cancelled") end
    end
    if seatEdit.seated then stage="resting" end
    liveBed=stage=="resting" and phone==false
    state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
    if stage~="resting" then phoneWasOpen=false
    elseif phone then
        phoneWasOpen=true
        if not seatEdit.seated and not bedPad.onCall() then
            pcall(read,"PAD::ENABLE_CONTROL_ACTION","i32,u32->",0,bedPad.cancel)
            local back=vise.input.pad_is_down("CIRCLE")
            bedPad.backAt=back and (bedPad.backAt or now) or nil
            if (tapped[76] and not back) or (back and now-bedPad.backAt>=.8) then
                bedPad.backAt=back and math.huge or nil
                pcall(read,"PAD::SET_CONTROL_VALUE_NEXT_FRAME","i32,u32,f32->b",0,bedPad.cancel,1.0)
                log("Bed phone: requested native Back")
            end
        end
    elseif phoneWasOpen then
        -- The Circle used to back out of the phone belongs to the phone.
        phoneWasOpen=vise.input.pad_is_down("CIRCLE") or vise.input.pad_is_down("SQUARE")
            or vise.input.pad_is_down("DPAD_UP") or heldKeys[38] or heldKeys[75] or heldKeys[76]
        liveBed=false
    end
    if not liveBed or not vec(x,y,z) then
        if menu then closeMenu() end
        bedButton=nil
        return true
    end
    local r={h=rv,ped=ped,p=vec(x,y,z),q={x=0,y=0,z=0},lying=true}
    if menu then
        if not menu.lying or menu.h~=rv or menu.ped~=ped or now-menu.at>60 then closeMenu()
        else handleMenu(r) end
        return true
    end
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enterAction,true)
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,jumpAction,true)
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,reloadAction,true)
    if tapped[76] or vise.input.pad_just_pressed("CIRCLE") then
        bedButton=nil
        local called,started=pcall(vise.exports.call,"rolling_home.bed.leave.v1",rv,ped)
        if not called or started~=true then note("Unable to get up yet. Try again") end
        return true
    end
    if seatEdit.seated then seatEdit.controls(rv,ped);return true end
    if tapped[75] then
        bedButton=nil
        sleepMenu(r)
    elseif bedButton then
        if not vise.input.pad_is_down(bedButton) then
            bedButton=nil
            sleepMenu(r)
        end
    elseif vise.input.pad_just_pressed("SQUARE") then
        bedButton="SQUARE"
    end
    return true
end
-- Optional Off the Grid export. The provider must open the game's vehicle
-- cargo controller for this exact handle and return true only on acceptance.
-- No cached IDs, inventory copies, wardrobe fallback, or callback replay.
local STORAGE_OPEN="rolling_home.storage.open.v1"
local storageReady=true
local function hasStorageOpener()
    local ok,v=pcall(vise.exports.has,STORAGE_OPEN)
    return ok and v==true
end
local function cabinetStorage(r)
    local ok,mission=pcall(vise.story.is_mission_active)
    if not ok or mission~=false or not freeToWash(r.ped) then return end
    local valid,stage,rv,ped=pcall(vise.exports.call,wardState)
    if not valid or stage~="idle" or rv~=r.h or ped~=r.ped or facing(r)~="cabinet" then return end
    if not hasStorageOpener() then return Cabinet.open(r) end
    if read("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY","h->b",rv)~=true then
        return note("Storage unavailable on this vehicle")
    end
    local id=read("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE","h->i32",rv)
    -- A signed negative value alone does not mean the inventory is invalid.
    if not finite(id) or id%1~=0 or id==-1 or id==0
        or read("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)~=true
        or read("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",id)~=rv then
        return note("Unable to verify this RV's storage")
    end
    local called,accepted=pcall(vise.exports.call,STORAGE_OPEN,rv,ped,id)
    if not called or accepted~=true then return note("Vehicle storage unavailable") end
    state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
end
local function selectAction(kind,button,r)
    if kind=="cabinet" then
        if button=="TRIANGLE" then wardrobe(r)
        elseif button=="SQUARE" then cabinetStorage(r) end
    elseif kind=="dinette" then
        if button=="TRIANGLE" and seatEdit.pose then return sit(r,seatEdit.pose) end
        align,projected=nil,nil
        return setupSeat(r)
    elseif kind=="bed" then
        if P.bed.fadeOnly then
            align,projected=nil,nil
            if button=="TRIANGLE" then return sleepMenu(r) end
            return
        end
        if button=="SQUARE" then align=nil;return setupBed(r) end
        if button=="TRIANGLE" then
            if bedPose then return startBed(r,bedPose) end
            align=nil;return setupBed(r)
        end
    elseif button=="TRIANGLE" then
        if kind=="sink" then wash(r)
        elseif kind=="fridge" then Fridge.open(r) end
    end
end
local function step()
    initialize()
    readBedKeys()
    local request=pendingJ
    pendingJ=nil
    local now=vise.time.clock()
    Fridge.tick(now)
    Cabinet.tick(now)
    if Nap.active then return Nap.tick(now) end
    if washing then return washTick(now) end
    if bedSession(now) then return end
    local have,session,cabinRV,cabinPed=pcall(vise.exports.call,wardState)
    if have and session~="idle" then
        if menu then closeMenu() end
        state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
        return
    end
    local modified=vise.input.is_down("CTRL") and vise.input.is_down("SHIFT")
    local markIndex
    local heldMark
    if modified then
        for i=1,4 do
            -- Top-row key or its explicit virtual key code, only while both modifiers held.
            local held=vise.input.is_down(tostring(i)) or vise.input.is_down(48+i)
            if held or vise.input.just_pressed(tostring(i)) then heldMark=i;break end
        end
    end
    if heldMark and heldMark~=lastMarkDown then markIndex=heldMark;log("Calibration key received: "..names[markIndex]) end
    lastMarkDown=heldMark
    local r=current(cabinRV)
    if r and r.profile~=P then
        closeMenu()
        P=r.profile
        marks,bedPose,seatEdit.pose,align,projected={},nil,nil,nil,nil
        state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
        request,pendingJ,markIndex,intercepted=nil,nil,nil,false
        initialized=false
        initialize()
    end
    if not r then
        if tapped[74] and cabinRV then log("Bed J ignored: "..tostring(reject)) end
        intercepted=false
        if markIndex then note("Cannot mark "..names[markIndex]..": "..reject) end
        if countMarks()<4 and now>=nextStatus and reject~=lastReject then
            lastReject=reject;nextStatus=now+4;log("Survey guard: "..reject)
        end
        if menu then closeMenu() end
        state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
        return
    end
    if countMarks()<4 and now>=nextStatus and lastReject~="ready" then
        lastReject="ready";nextStatus=now+4
        log(string.format("Survey position ready: R=%+.3f F=%+.3f Z=%+.3f Face=(%+.3f,%+.3f)",r.q.x,r.q.y,r.q.z,r.face.x,r.face.y))
    end
    -- Hand back the controls during native use, including the pickup transition.
    local checked,holding=pcall(vise.exports.call,"rolling_home.fridge.hand.v1",r.ped)
    if checked and holding==true then
        if menu then closeMenu() end
        state,armed,stableAt,stablePos,stableRV=nil,nil,nil,nil,nil
        return
    end
    -- Claim INPUT_ENTER only at a mapped facility in the currently adopted
    -- cabin. Run before the stillness delay; otherwise a Triangle press can
    -- start the game's driver-seat boarding task before our release handler.
    local kind=facing(r)
    if kind and have and session=="idle" and not cabinRV then
        have,session,cabinRV,cabinPed=pcall(vise.exports.call,wardState,r.h,r.ped,kind)
    end
    local onFacility=kind~=nil and have and session=="idle" and cabinRV==r.h and cabinPed==r.ped
    local okStory,active=pcall(vise.story.is_mission_active)
    -- A remote tap may arrive during the short standing-still check.
    -- Retain it only while looking at this same mapped bed.
    if onFacility and kind=="bed" and not menu and okStory and active==false then
        if tapped[74] then
            request={rv=r.h,ped=r.ped,origin=r.q,untilAt=now+.50}
            log("Bed J pressed at mattress")
        end
        if request and request.rv==r.h and request.ped==r.ped and now<=request.untilAt
            and dist(request.origin,r.q)<=.07 then pendingJ=request end
    elseif tapped[74] and cabinRV and kind~="dinette" then log("J ignored: face bed or dinette") end
    local claimed=false
    if onFacility and okStory and active==false then
        local passed,result,err=pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enterAction,true)
        claimed=passed and result~=false and not err
        if claimed and not intercepted then log("Facility INPUT_ENTER scoped at "..kind) end
        if not claimed and not interceptFailure then log("Facility INPUT_ENTER unavailable; use Ctrl+Shift+5 while facing facility");interceptFailure=true end
        intercepted=claimed
    else intercepted=false end
    if not stablePos or stableRV~=r.h or dist(r.q,stablePos)>.07 then stablePos,stableRV,stableAt=r.q,r.h,now end
    -- current() already verified stillness, contact, brake and driver seat.
    -- Keep the longer dwell only for editing the saved calibration.
    if kind=="fridge" and onFacility and claimed then Food.block() end
    if menu and menu.kind=="fridge" then
        -- The native list owns accept/back and navigation. Release the list on
        -- any change of vehicle, actor, location, free-roam state or input claim.
        if not onFacility or kind~="fridge" or not claimed or not freeToWash(r.ped)
            or menu.h~=r.h or menu.ped~=r.ped or dist(menu.origin,r.q)>.16
            or now<menu.at or now-menu.at>60 then return closeMenu() end
        return handleMenu(r)
    end
    if kind=="fridge" and onFacility and claimed then
        if tapped[74] then armed=nil;return Fridge.open(r) end
    end
    local dwell=onFacility and kind~="bed" and not markIndex and .10 or .30
    if now-stableAt<dwell then if markIndex then note("Hold still for a moment and mark again") end;if menu then closeMenu() end;state=nil;armed=nil;return end
    if markIndex then closeMenu();armed=nil;return mark(names[markIndex],r) end
    -- Do not launch any facility action outside the established main cabin.
    if not onFacility then kind=nil end
    if state~=kind then armed=nil;if kind then log("Facing "..kind) end end
    state=kind
    if kind=="cabinet" and now-bridgePingAt>1.5 then
        bridgePingAt=now
        vise.events.emit("rolling_home.wardrobe.ping.v1",true)
    end
    if menu then
        if (menu.kind=="dinette" or menu.kind=="cabinet") and (not okStory or active~=false or not freeToWash(r.ped)) then
            return closeMenu()
        end
        if menu.kind=="bed" and (not okStory or active~=false) then
            closeMenu()
            return note("Sleep cancelled; story state changed")
        end
        local expected=menu.kind
        if kind~=expected or r.h~=menu.h or r.ped~=menu.ped or dist(r.q,menu.origin)>.16 or now-menu.at>60 then return closeMenu() end
        return handleMenu(r)
    end
    if not kind then armed=nil;return end
    if pendingJ then
        pendingJ,armed=nil,nil
        return selectAction("bed","TRIANGLE",r)
    end
    if kind=="dinette" and (tapped[74] or tapped[75]) and okStory and active==false then
        return selectAction(kind,tapped[75] and "SQUARE" or "TRIANGLE",r)
    end
    if kind=="cabinet" and tapped[75] then return cabinetStorage(r) end
    if (kind=="dinette" or (kind=="cabinet" and storageReady)) and claimed then
        pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,jumpAction,true)
        pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,reloadAction,true)
    end
    if armed and not claimed then armed=nil end
    if armed then
        local a=armed
        if a.kind~=kind or a.h~=r.h or a.ped~=r.ped or now-a.when>1 then armed=nil;return end
        if not vise.input.pad_is_down(a.button) then armed=nil;return selectAction(kind,a.button,r) end
        return
    end
    -- Observes controller edges; never globally remaps native controls.
    -- Launch on release to minimize conflict with Square reload/L1 wheel.
    local button=claimed and (vise.input.pad_just_pressed("TRIANGLE") and "TRIANGLE"
        or (kind=="dinette" or (kind=="bed" and not P.bed.fadeOnly and (not bedPose or modified)) or (kind=="cabinet" and storageReady)) and vise.input.pad_just_pressed("SQUARE") and "SQUARE")
    if button then
        armed={kind=kind,h=r.h,ped=r.ped,button=button,when=now}
        return
    end
    if modified then
        if vise.input.just_pressed("5") then return selectAction(kind,"TRIANGLE",r) end
    end
end
-- Presentation only. All button reads remain in the original gameplay code.
local Hint=(function()
    local ok,D=pcall(require,"ui_kit_draw")
    local found,L=pcall(require,"ui_kit_look")
    local enabled=ok and found and type(D)=="table" and type(L)=="table" and L.hints~=nil
    local white,ink={249,249,249,1},{8,8,10,1}
    local active,usingGame,last,appear=nil,false,nil,0
    local names={tri="Triangle",square="Square",circle="Circle",key="Ctrl+Shift+5"}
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
        elseif k=="square" then
            D.frame(x-d*.237,y-d*.237,d*.474,d*.474,d*.074,ink)
        elseif k=="circle" then disk(d*.265,ink);disk(d*.19,white)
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
local prompts={
    cabinet={{"tri","Wardrobe"}}, cargo={{"square","Storage"},{"tri","Wardrobe"}},
    fridge={{"tri","Open fridge"}}, sink={{"tri","Freshen up"}},
    bed={{"tri","Lie down"}}, sleep={{"tri","Sleep"}},
    dinette={{"square","Align seat"},{"tri","Sit down"}}, seated={{"square","Align seat"},{"circle","Get up"}},
    height={{"tri","Adjust depth"},{"square","Done"},{"circle","Get up"}},
    depth={{"tri","Adjust height"},{"square","Done"},{"circle","Get up"}},
    rest={{"square","Sleep"},{"circle","Get up"}}
}
local keys={}
for _,k in ipairs({"cabinet","fridge","sink","bed","dinette"}) do
    local rows=prompts[k]
    keys[k]={{"key",rows[#rows][2]}}
end
local function actions()
    if Nap.active or washing or menu then return nil end
    if liveBed then
        if not seatEdit.seated then return prompts.rest end
        if not seatEdit.active then return prompts.seated end
        return seatEdit.depth and prompts.depth or prompts.height
    end
    if not state then return nil end
    if state=="bed" and P.bed.fadeOnly then return intercepted and prompts.sleep or {{"key","Sleep"}} end
    if not intercepted then return keys[state] end
    if state=="cabinet" and storageReady then
        if P and P.features.nativeWardrobe==false then return {{"square","Storage"}} end
        return prompts.cargo
    end
    return prompts[state]
end
vise.on_tick(function()
    local now=vise.time.clock()
    if now<nextRead then return end
    nextRead=now
    local ok,err=pcall(step)
    Hint.update(ok and actions() or nil)
    if not ok then Nap.active=nil;washing=nil;state,armed=nil,nil;closeMenu();nextRead=now+.5;note("Facility read stopped: "..tostring(err)) end
end)
vise.ui.on_hud(function()
    local now=vise.time.clock()
    if Nap.active then return Nap.draw(now) end
    if washDraw(now) then return end
    if menu and menu.alignment and projected then
        local w,h=vise.ui.viewport_size()
        if finite(w) and finite(h) and w>0 and h>0 then
            local c=projected.center
            local x,y=c.x*w,c.y*h
            vise.ui.draw_rect(x-5,y-5,10,10,.15,1,.50,1,2)
            local dining=menu.kind=="dinette"
            local label=dining and string.format("SEAT %+.0f cm",(align.z+align.offset-(P.dinette.seatRoot or 0))*100)
                or string.format("MATTRESS CENTER | BODY %+.0f cm",(align.offset or P.bed.initial.offset)*100)
            vise.ui.draw_text(x+10,y-8,label,.15,1,.50,1)
            if projected.head then
                local a=projected.head
                vise.ui.draw_line(x,y,a.x*w,a.y*h,.15,1,.5,1,3)
                vise.ui.draw_text(a.x*w+8,a.y*h,dining and "FACING" or "HEAD",.15,1,.5,1)
            end
            if projected.feet and not dining then
                local a=projected.feet
                vise.ui.draw_line(x,y,a.x*w,a.y*h,.15,1,.5,1,3)
            end
        end
    end
    if menu then return end
    Hint.fallback()
    if liveBed and seatEdit.seated and seatEdit.active and seatEdit.pose then
        local cm=(seatEdit.pose.z+seatEdit.pose.offset-(P.dinette.seatRoot or 0))*100
        local q=seatEdit.pose
        local side=q.rot==1 and "Left: aisle   Right: window" or "Left: window   Right: aisle"
        local lateral=(q.x-P.dinette.initial.x)*100
        local depth=(q.y<P.dinette.mid and q.y-P.dinette.seatA or P.dinette.seatB-q.y)*100
        local axis=seatEdit.depth and "Up: closer   Down: back" or "Up: raise   Down: lower"
        Hint.line(side.."   |   "..axis.."   |   5 cm",3,true)
        Hint.line(string.format("Height %+.0f   |   Window %+.0f   |   Table %+.0f cm",cm,-lateral,depth),4.25,true)
    end
    if now<noticeUntil then
        Hint.line(notice,1.65,true)
    elseif not liveBed and not state and stableAt and countMarks()<4 then
        Hint.line("Ctrl+Shift+1 cabinet, 2 fridge, 3 bed, 4 sink",1.65,true)
    end
end)
vise.on_unload(function(reason)
    if reason~="shutdown" then closeMenu() end
    washing=nil
    state,armed,Nap.active=nil,nil,nil
end)
