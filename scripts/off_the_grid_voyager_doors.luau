-- Off the Grid | Voyager cabin 0.14.37. Free walk-in and two working doors.
local model="0x2D3AD15FD56BCBC0" -- vise-validate: model-hash
local none=string.rep(string.char(0),16)
local previous
local function log(s) vise.log("[RH Voyager Door] "..s) end
local function read(n,s,...)
    local ok,a,b,c=pcall(vise.native.call,n,s,...)
    if ok then return a,b,c end
    return nil
end
local function num(x) return type(x)=="number" and math.abs(x)<10000 end
local function valid(h)
    return type(h)=="string" and h~=none and vise.native.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function match(h)
    if not valid(h) then return false end
    local m=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    return type(m)=="string" and m:upper()==model:upper()
end
local function coords(h) return read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true) end
local function relative(h,x,y,z)
    if not (num(x) and num(y) and num(z)) then return nil end
    return read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",h,x,y,z)
end
local function find(p,x,y,z,dx,dy)
    if previous and match(previous) then
        local a,b,c=coords(previous)
        if num(a) and num(b) and num(c) and (a-x)^2+(b-y)^2+(c-z)^2<81 then return previous end
    end
    for _,flag in ipairs({0,70,127}) do
        local h=read("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",x,y,z,10.0,model,flag)
        if match(h) then return h end
    end
    -- Some vehicle filters omit unhitched trailers. Check the surface ahead.
    local id=read("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32",x,y,z+.25,x+dx*3,y+dy*3,z+.25,511,p,7)
    if type(id)~="number" or id==0 then return end
    local hit,point,norm,entity=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
    if read("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",id,hit,point,norm,entity,false)==2
        and buffer.readu8(hit,0)==1 then
        local h=buffer.tostring(entity)
        if match(h) then return h end
    end
end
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


-- Closed-door positions from the live side survey. Check handle movement
-- after a request, since the panel numbering can differ between trailers.
local panels={front=2,rear=3}
local doors={{name="front",y=1.26,bone="handle_pside_f"},{name="rear",y=-2.84,bone="handle_pside_r"}}
for _,d in ipairs(doors) do
    d.open={{"tri","Open "..d.name.." door"}}
    d.close={{"tri","Close "..d.name.." door"}}
end
local enter=vise.joaat("INPUT_ENTER")
local scanAt,readyAt,cooldown=0,0,0
local candidate,pending,held,hint,untilAt
local function note(text,now)
    now=now or vise.time.clock()
    hint,untilAt=text,now+2
    log(text)
end
local function angle(h,id)
    local v=read("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,id)
    if num(v) and v>=-.03 and v<=1.2 then return v end
end
local function handle(h,d)
    local key=vise.joaat(d.bone)
    if key>=2147483648 then key=key-4294967296 end
    local index=read("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,i32->i32",h,key)
    if not num(index) or index<0 then return end
    local x,y,z=relative(h,read("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",h,index))
    if num(x) and num(y) and num(z) then return {x=x,y=y} end
end
local function offset(previousPos,currentPos)
    if previousPos and currentPos then
        return math.sqrt((previousPos.x-currentPos.x)^2+(previousPos.y-currentPos.y)^2)
    end
    return -1
end
local function observe(now)
    local t=pending
    if not t or now<t.at+.28 then return end
    if not match(t.h) or now>t.at+4 or now<t.at then pending=nil;return end
    local ratio=angle(t.h,t.id)
    local a,b=offset(t.a,handle(t.h,doors[1])),offset(t.b,handle(t.h,doors[2]))
    if (a>.10 and b>=0 and b<.04) or (b>.10 and a>=0 and a<.04) then
        local front=a>b and t.id or 5-t.id
        if panels.front~=front then
            panels.front,panels.rear=front,5-front
            note("Door positions recalibrated",now)
        end
        t.seen=true
    end
    if not t.first or now>=t.at+1.55 then
        log(string.format("panel %d %s ratio=%s handle motion front %.2f rear %.2f",t.id,t.open and "open" or "close",tostring(ratio),a,b))
        t.first=true
    end
    if now>=t.at+1.55 then
        pending=nil
        if not ratio or (t.open and ratio<.12) or (not t.open and ratio>.15) then
            note("Check the Voyager door",now)
        end
    end
end
-- Identify the fixture from the same local coordinates as the floor survey.
-- Check actual task readiness on interaction, not on every frame of a prompt.
local lastReason,reportAt=nil,0
local function trace(now,reason)
    if reason~=lastReason and now>=reportAt then
        log("Cabin "..reason)
        lastReason,reportAt=reason,now+.50
    end
end
local function fixture(x,y,side,ahead)
    if y>=-3.42 and y<=-2.32 then
        if side>=.4 and x>=.35 then return nil end  -- rear door
        if ahead<-.32 or (ahead<.42 and side<-.45) then return "bed" end
    elseif y>=-2.32 and y<=-.55 and x>=-.30 and x<=.86 then
        if y<=-1.90 and ahead<-.82 and math.abs(side)<.44 then return "bed" end
        if side<=-.38 then return "dinette" end
        if side>=.38 and y<=-.73 then return "fridge" end
    end
end
local function target(now)
    if not vise.native.available() or vise.story.is_mission_active()~=false then return end
    local p=read("PLAYER::PLAYER_PED_ID","->h")
    if not valid(p) or read("PED::IS_PED_ON_FOOT","h->b",p)~=true then return end
    local x,y,z=coords(p)
    local dx,dy=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",p)
    if not (num(x) and num(y) and num(z) and num(dx) and num(dy)) then return end
    if not previous and now<scanAt then return end
    local h=find(p,x,y,z,dx,dy)
    previous=h
    if not h then scanAt=now+.75;return end
    local right,along,height=relative(h,x,y,z)
    if not (num(right) and num(along) and num(height)) or right< -1.18 or right>3.18 or height<-.95 or height>1.35 then return end
    local d=along>0 and doors[1] or doors[2]
    if math.abs(along)>3.6 then return end
    local u,v=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h)
    if not num(u) or not num(v) then return end
    local look=dx*v-dy*u
    local inside=right<1.18
    if not inside and (look>-.4 or along>=2.08 or math.abs(along-d.y)>.99) then return end
    local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    local walk=read("ENTITY::GET_ENTITY_SPEED","h->f32",p)
    if inside and math.abs(right)<=1.10 and height>=.18 and height<=.82 and along<-.50 then
        local kind=fixture(right,along,look,dx*u+dy*v)
        if kind then
            if not num(speed) or math.abs(speed)>.09 then return trace(now,"trailer moving") end
            if not num(walk) or math.abs(walk)>.24 then return trace(now,"walking") end
            if read("ENTITY::IS_ENTITY_DEAD","h->b",p)~=false
                or read("PED::IS_PED_RAGDOLL","h->b",p)~=false
                or read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",p)~=false then return trace(now,"player unavailable") end
            if read("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)~=true
                or read("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)~=1
                or read("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)~=2 then return trace(now,"trailer unavailable") end
            if read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",p,true)==true then return trace(now,"phone active") end
            local ax,ay,az=coords(h)
            if not (num(ax) and num(ay) and num(az)) then return trace(now,"origin unavailable") end
            return {h=h,p=p,ped=p,kind=kind,id=kind,q={x=right,y=along,z=height},
                o={x=ax,y=ay,z=az},u=u,v=v,world={x=x,y=y,z=z}}
        elseif right<.35 or look<.4 then
            return trace(now,"between fixtures")
        end
    end
    if not num(speed) or math.abs(speed)>.045 or not num(walk) or math.abs(walk)>.20 then return end
    if read("ENTITY::IS_ENTITY_DEAD","h->b",p)~=false
        or read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",p)~=false
        or read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",p,true)~=false
        or read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true
        or read("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)~=true
        or read("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)~=1
        or read("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)~=2 then return end
    if right<.35 or math.abs(along-d.y)>.99 or (inside and look<.4) then return end
    local id=panels[d.name]
    if read("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,id)~=true
        or read("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,5-id)~=true
        or read("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",h,id)~=false then return end
    local r=angle(h,id)
    if not r then return end
    return {h=h,p=p,d=d,id=id,open=r<=.08,tooNear=not inside and right<2.18 and math.abs(along-d.y)<.63}
end

local Fleet=require("off_the_grid_profiles")
local okMenu,Menu=pcall(require,"list_menu_helpers")
local menu
local Nap={}
local function finite(x) return type(x)=="number" and math.abs(x)<math.huge end
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function closeMenu()
    if menu and okMenu then pcall(Menu.close) end
    menu=nil
end
local function openMenu(kind,rows,actions,r)
    closeMenu()
    if not okMenu then return note("List menu unavailable") end
    local ok,opened=pcall(Menu.open,rows,{stay_open=false})
    if not ok or opened~=true then return note("Menu unavailable") end
    menu={kind=kind,actions=actions,h=r.h,ped=r.ped,q=r.q,o=r.o,at=vise.time.clock()}
    log("Opened "..kind)
end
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
    Nap.active={at=vise.time.clock(),ped=r.ped,h=r.h,q=r.q,o=r.o,
        start=h*60+m,minutes=minutes,hour=dest,minute=targetM,check=Fleet.restStart(r.ped,"sleep")}
end
local handState
local function occupied(ped)
    local ok,state=pcall(vise.exports.call,"rolling_home.fridge.hand.v1",ped,"status","voyager")
    handState=ok and type(state)=="string" and state or "unavailable"
    return handState~="free"
end
local function explainHands()
    if handState=="unavailable" then return note("Update Off the Grid rear to 0.14.37") end
    if handState=="serving" then return note("Finish the current pickup first") end
    if handState=="unknown" or handState=="actor" then return note("Could not check hands") end
    return note("Finish or put down the item first")
end
local function idleForCabin(ped)
    if read("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)~=false then return false,"Finish the current activity" end
    if read("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)~=false then return false,"Wait until you are standing" end
    if read("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)~=false then return false,"Close the phone first" end
    return true
end
local function ready(t)
    if not t or not t.kind then return false,"Face the fixture" end
    if read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return false,"Wait for the screen to clear" end
    if read("ENTITY::IS_ENTITY_IN_WATER","h->b",t.h)~=false then return false,"Park on dry ground" end
    if read("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",t.ped,t.h)~=true then return false,"Stand on the Voyager floor" end
    return idleForCabin(t.ped)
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
function Nap.tick(now,r)
    local t=Nap.active
    if t.done then
        if now>=t.done and now-t.done<.60 then return end
        Nap.active=nil
        local h,m=read("CLOCK::GET_CLOCK_HOURS","->i32"),read("CLOCK::GET_CLOCK_MINUTES","->i32")
        if r and r.h==t.h and r.ped==t.ped and now>=t.done and now-t.done<2 and finite(h) and finite(m)
            and (h*60+m-t.hour*60-t.minute)%1440<=3 then
            Fleet.restFinish(t.check)
            return note("Rest complete at "..clockLabel(h,m))
        end
        return note("Wake time unconfirmed")
    end
    if not r or r.kind~="bed" or r.h~=t.h or r.ped~=t.ped or not ready(r) or occupied(t.ped)
        or dist(t.q,r.q)>.16 or dist(t.o,r.o)>.10
        or now<t.at or now-t.at>1.2 or read("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then
        Nap.active=nil;return note("Sleep cancelled")
    end
    pcall(read,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enter,true)
    if not t.black or now<t.black or now-t.black>.20 then return end
    local ch,cm=read("CLOCK::GET_CLOCK_HOURS","->i32"),read("CLOCK::GET_CLOCK_MINUTES","->i32")
    if not finite(ch) or not finite(cm) or (ch*60+cm-t.start)%1440>=math.min(t.minutes,4) then
        Nap.active=nil;return note("Clock changed. Choose another wake time")
    end
    t.done=now
    local sent,result,err=pcall(vise.native.call,"CLOCK::ADVANCE_CLOCK_TIME_TO","i32,i32,i32->",t.hour,t.minute,0)
    if not sent or result==false or err then Nap.active=nil;return note("Sleep time unconfirmed") end
end
local function bedChoice(r,act)
    if not act then return end
    if act.hours or act.wakeHour~=nil then return rest(r,act) end
    if act.alarm=="main" then return sleepMenu(r)
    elseif act.alarm=="period" then return alarmPeriods(r)
    elseif act.alarm=="hour" then return alarmHours(r,act.start)
    elseif act.alarm=="minute" then return alarmMinutes(r,act.hour,act.start) end
end
local function fridge(r)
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
        openMenu("fridge",rows,actions,r)
    end

local function choose(r,act)
    if r.kind=="bed" then return bedChoice(r,act) end
    if not act then return end
    if act.cookout then
        local ok,msg=pcall(vise.exports.call,"rolling_home.cookout.v1",r.ped,act.cookout)
        return note(ok and type(msg)=="string" and msg or "Check the fridge again")
    end
    local ok,started,msg=pcall(vise.exports.call,"rolling_home.fridge.hand.v1",r.ped,act[1],"voyager")
    if not ok or started~=true then return note(ok and msg or "Fridge unavailable") end
    log("Native serving requested "..act[1])
end
local Seat=(function()
    local M={}
    local ENTER=enter
    local call,same=read,valid
    local function sent(n,s,...)
        local ok,val,why=pcall(vise.native.call,n,s,...)
        return ok and val~=false and not why
    end
    local function pos(h)
        local x,y,z=coords(h)
        if num(x) and num(y) and num(z) then return {x=x,y=y,z=z} end
    end
    local function stopped(h)
        local v=read("ENTITY::GET_ENTITY_SPEED","h->f32",h)
        return num(v) and math.abs(v)<.09
    end
    local bench=0xA6268CB2 -- sit_bench_attable
    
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
    local idle=idleForCabin
    local function anchored(a)
        if not match(a.h) or not stopped(a.h) then return false end
        local q=pos(a.h)
        local u,v=read("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",a.h)
        return q and dist(a.anchor,q)<.13 and num(u) and num(v)
            and (a.u-u)^2+(a.v-v)^2<.004
            and read("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",a.h)==true
    end
    local function settings(key)
        if not cache[key] then
            local ok,q=pcall(function() return vise.storage.get(key) end)
            if not ok or type(q)~="table" or not finite(q.side) or not finite(q.height)
                or math.abs(q.side)>.351 or q.height<-.301 or q.height>.451 then
                q={side=0,height=0}
            end
            cache[key]=q
        end
        return cache[key]
    end
    function M.start(r,now)
        if not idle(r.ped) or occupied(r.ped) then return note("Finish the current action first") end
        local hdg=read("ENTITY::GET_ENTITY_HEADING","h->f32",r.h)
        if not num(hdg) then return end
        -- Two estimated cushions either side of the measured table. Independent adjustments.
        local rear=r.q.y< -1.52
        local key=rear and "voyager_bench_rear_v1" or "voyager_bench_front_v1"
        local q=settings(key)
        local x,y=-.61,rear and -2.25 or -.84
        local a={h=r.h,anchor=r.o,u=r.u,v=r.v,floor=r.o.z-.53,
            x=r.o.x+x*r.v+y*r.u,y=r.o.y-x*r.u+y*r.v}
        M.active={ped=r.ped,a=a,key=key,origin=r.world,angle=hdg+(rear and 0 or math.pi),
            side=q.side,height=q.height,stage="cover",at=now}
        untilAt=0
    end
    local function finish(t,reason)
        -- Standing up is the game's normal scenario exit. Never warp the player
        -- back onto the seat, or clear an unrelated task after interruption.
        if t.requested and own(t) then
            if not sent("TASK::CLEAR_PED_TASKS","h,b,b->",t.ped,false,false)
                and not occupied(t.ped) and own(t) then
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
            t.ped,bench,x,y,a.floor+.32+t.height,t.angle,-1,false,true,0,-1.0,false) then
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
        if not p or not anchored(a)
            or call("PLAYER::PLAYER_PED_ID","->h")~=ped or vise.story.is_mission_active()~=false
            or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
            or call("PED::IS_PED_RAGDOLL","h->b",ped)~=false
            or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false
            or math.abs(p.z-a.floor)>2 or (p.x-a.x)^2+(p.y-a.y)^2>1.5^2 then
            return finish(t)
        end
        for _,id in ipairs(blocks) do sent("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,id,true) end
        local seated=t.requested and own(t)
        if press(76,"CIRCLE") then return finish(t) end
        local age=now-t.at
        if t.stage=="cover" then
            if age>2 then return finish(t,"Seat fade unavailable") end
            if not t.black or now-t.black>.25 then return end
            if t.requested then
                if not seated then return finish(t) end
                if not sent("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",ped,false,false) then
                    return finish(t,"Could not adjust seat")
                end
                t.requested=false
            elseif dist(t.origin,p)>.14 or not stopped(ped) or not idle(ped) then
                return finish(t,"Stand still beside the seat")
            end
            if occupied(ped) then return finish(t,"Finish the current action first") end
            return request(t,now)
        end
        if t.stage=="wait" then
            if seated and call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==true
                and (p.x-a.x)^2+(p.y-a.y)^2<.8^2 then
                t.stage,t.at="sit",now
                local rx,fy,z=relative(a.h,p.x,p.y,p.z)
                if num(rx) and num(fy) and num(z) then
                    log(string.format("Dinette %s R=%+.2f F=%+.2f Z=%+.2f",t.key,rx,fy,z))
                end
                if t.changed then
                    t.changed=false
                    cache[t.key]={side=t.side,height=t.height}
                    local ok,saved=pcall(function() return vise.storage.set(t.key,cache[t.key]) end)
                    if not ok or saved~=true then note("Seat aligned for this session") end
                end
            elseif age>4 then return finish(t,"Seat position not confirmed") end
            return
        end
        if not seated then return finish(t) end
        -- Alignment restarts the scenario. Keep the native item task intact
        -- and leave the right shoulder and normal drop controls to the game.
        if occupied(ped) then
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
            if math.abs(x)>.351 or z<-.301 or z>.451 then note("Seat adjustment limit")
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


local rowsByKind={bed={{"tri","Sleep"}},dinette={{"tri","Sit down"}},fridge={{"tri","Open fridge"}}}
local function handleMenu(t,now)
    local m=menu
    if not t or t.kind~=m.kind or t.h~=m.h or t.ped~=m.ped or now<m.at or now-m.at>60
        or dist(t.q,m.q)>.34 or dist(t.o,m.o)>.12 or not ready(t) or occupied(t.ped) then
        closeMenu()
        return
    end
    read("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enter,true)
    local ok,event,index=pcall(Menu.update)
    if not ok or event=="back" then closeMenu();return end
    if event=="picked" then
        local act=m.actions[index]
        closeMenu()
        return choose(t,act)
    end
end
-- Read only. Rear script revalidates this trailer and the hatch location.
vise.exports.provide("rolling_home.voyager.near.v1",function()
    if previous and match(previous) then return previous end
end)

local function step()
    local now=vise.time.clock()
    if pending then observe(now);return end
    if Seat.active then return Seat.tick(now) end
    local t=target(now)
    if Nap.active then return Nap.tick(now,t) end
    if menu then return handleMenu(t,now) end
    if not t then candidate,held=nil,nil;return end
    local carrying=t.kind and occupied(t.ped)
    if carrying then
        candidate,held=nil,nil
        trace(now,"hand check "..tostring(handState).." at "..t.kind)
        if vise.input.just_pressed(74) or vise.input.pad_just_pressed("TRIANGLE") then
            explainHands()
        end
        return rowsByKind[t.kind]
    end
    local ok,done,why=pcall(vise.native.call,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enter,true)
    local masked=ok and done~=false and not why
    if not masked and not t.kind then held=nil;return end
    if not candidate or candidate.h~=t.h or candidate.p~=t.p or candidate.id~=t.id or candidate.open~=t.open then
        candidate,held,readyAt=t,nil,now+(t.kind and .10 or .28)
        if t.kind then
            local can,whyNot=ready(t)
            local busy=carrying
            log(string.format("Fixture %s X=%.2f Y=%.2f Z=%.2f check=%s item=%s mask=%s",t.kind,
                t.q.x,t.q.y,t.q.z,can and "ready" or tostring(whyNot),tostring(busy),tostring(masked)))
        end
        log(t.kind and ("Facing "..t.kind) or ("At "..t.d.name.." door, panel "..t.id))
    end
    if now<readyAt or now<cooldown then return t.kind and rowsByKind[t.kind] or nil end
    local go=vise.input.just_pressed(t.kind and 74 or "T") and not vise.input.is_down("CTRL") and not vise.input.is_down("ALT")
    if held then
        if now-held>1 then held=nil
        elseif not vise.input.pad_is_down("TRIANGLE") then go=true;held=nil end
    elseif vise.input.pad_just_pressed("TRIANGLE") then held=now end
    if go then
        held=nil
        if t.kind then
            candidate=nil;cooldown=now+.38;hint=nil
            if not masked then return note("Cabin control unavailable") end
            local can,reason=ready(t)
            if not can then return note(reason) end
            if occupied(t.ped) then return explainHands() end
            if t.kind=="bed" then return sleepMenu(t) end
            if t.kind=="dinette" then return Seat.start(t,now) end
            return fridge(t)
        end
        if t.tooNear then note("Step back from the door",now);return end
        t.at,t.a,t.b=now,handle(t.h,doors[1]),handle(t.h,doors[2])
        local sent,result,err
        if t.open then
            sent,result,err=pcall(vise.native.call,"VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",t.h,t.id,false,false)
        else
            sent,result,err=pcall(vise.native.call,"VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",t.h,t.id,false)
        end
        candidate=nil;cooldown=now+1.7
        if sent and result~=false and not err then
            pending=t;hint=nil
            log("Requested "..(t.open and "open " or "close ")..t.d.name.." door, panel "..t.id)
        else note("Voyager door unavailable",now) end
        return
    end
    if t.kind then return rowsByKind[t.kind] end
    return t.open and t.d.open or t.d.close
end
local faultAt=0
vise.on_tick(function()
    local now=vise.time.clock()
    if now<faultAt then return end
    local ok,rows=pcall(step)
    if not ok then
        log("Paused: "..tostring(rows));faultAt=now+3;rows=nil
        pending,candidate,held,previous=nil,nil,nil,nil
        closeMenu();Nap.active=nil;pcall(Seat.stop)
    end
    Hint.update(rows)
end)
vise.ui.on_hud(function()
    if Nap.active then Nap.draw(vise.time.clock());return end
    if Seat.active then Seat.hud(Hint.line,vise.time.clock()) end
    Hint.fallback()
    if hint and vise.time.clock()<untilAt then Hint.line(hint,1.6,true) end
end)
vise.on_unload(function()
    closeMenu();Nap.active=nil;pcall(Seat.stop)
end)
log("0.14.37 Voyager ready. Triangle, T for doors and campsite or J for cabin.")
