-- Off the Grid | Kayak carry 0.3.3. One existing, empty kayak at a time.
-- Stand beside the cockpit. Hold Square or press K. Triangle stays native when empty-handed.
local MODEL="0x590417B30B283C70" -- vise-validate: model-hash
local ZERO=string.rep(string.char(0),16)
-- The hull is 90 cm wide. Keep it lengthwise on the torso so it never swings with the wrist.
-- Inside rim near the right shoulder. Keep the 0.2.2 hip alignment in its own save.
local X,Y,Z,ROLL=.356,.035,.197,-math.rad(89)
local RX,RY,RZ=.300,.225,.116
local gripCache={}
local active,near,hold,lock,scanAt,notice,untilAt=nil,nil,nil,false,0,"",0
local function log(s) vise.log("[RH Portage] "..s) end
local function read(n,s,...)
    local ok,a,b,c=pcall(vise.native.call,n,s,...)
    if ok then return a,b,c end
end
local function send(n,s,...)
    local ok,a,b=pcall(vise.native.call,n,s,...)
    return ok and a~=false and not b
end
local function finite(n) return type(n)=="number" and math.abs(n)<50000 end
local function point(x,y,z) if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end end
local function pos(h) return point(read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)) end
local function offset(h,x,y,z) return point(read("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",h,x,y,z)) end
local function valid(h)
    return type(h)=="string" and h~=ZERO and vise.native.handle_valid(h)
      and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function kayak(h)
    if not valid(h) then return false end
    local id=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    return type(id)=="string" and id:upper()==MODEL:upper()
end
local function note(s)
    notice=s;untilAt=vise.time.clock()+1.7
    log(s)
end
local function playerOK(p)
    return valid(p) and vise.story.is_mission_active()==false
      and read("CAMERA::IS_SCREEN_FADED_IN","->b")==true
      and read("ENTITY::IS_ENTITY_DEAD","h->b",p)==false
      and read("PED::IS_PED_ON_FOOT","h->b",p)==true
      and read("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",p)==false
      and read("PED::IS_PED_RAGDOLL","h->b",p)==false
      and read("PED::IS_PED_SWIMMING","h->b",p)==false
      and read("PED::IS_PED_FALLING","h->b",p)==false
end
local function empty(h)
    return read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO
      and read("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS","h->i32",h)==0
end
local function reach(h,q)
    if not kayak(h) or not q then return false end
    local x,y,z=read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",h,q.x,q.y,q.z)
    return finite(x) and finite(y) and finite(z) and math.abs(x)<1.75 and math.abs(y)<1.62 and math.abs(z)<1.65
end
local function find(q)
    if not q then return end
    local h=read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
    if reach(h,q) then return h end
    for _,flags in ipairs({0,70,127}) do
        h=read("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",q.x,q.y,q.z,4,MODEL,flags)
        if reach(h,q) then return h end
    end
end
local function loose(h)
    local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    return finite(speed) and speed<.85 and empty(h)
      and read("ENTITY::IS_ENTITY_ATTACHED","h->b",h)==false
      and read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)==false
      and read("ENTITY::IS_ENTITY_DEAD","h->b",h)==false
end
local function handsFree(p)
    for _,n in ipairs({"PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","PED::_GET_CURRENTLY_HELD_ENTITY"}) do
        if valid(read(n,"h->h",p)) then return false end
    end
    return read("WEAPON::IS_PED_ARMED","h,i32->b",p,7)==false
      and read("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",p)==false
end
-- Water can be valid even when the seabed is missing or well below the player.
local function surface(q)
    local b=buffer.create(16)
    local floor,water
    local top=q.z+1.5
    if read("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,u64->b",q.x,q.y,top,b,0)==true then
        floor=buffer.readf32(b,0)
    end
    if read("WATER::GET_WATER_HEIGHT_NO_WAVES","v3,buf->b",q.x,q.y,top,b)==true
        or read("WATER::GET_WATER_HEIGHT","v3,buf->b",q.x,q.y,top,b)==true then
        water=buffer.readf32(b,0)
    end
    local wet=finite(water) and (not finite(floor) or water>floor+.16)
    local z=wet and water or floor
    if not finite(z) or z<q.z-(wet and 3.1 or 2.1) or z>q.z+.22 then return end
    return z,wet
end
-- The same narrow collision check used for campsite props. Ignore only the kayak.
local hits,ends,normals,entities
local function clearLine(h,a,b)
    if not hits then
        hits,ends,normals,entities=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
    end
    local id=read("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
        "v3,v3,i32,h,i32->i32",a.x,a.y,a.z,b.x,b.y,b.z,511,h,7)
    if not finite(id) or id==0 then return nil end
    buffer.writei32(hits,0,-1)
    if read("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",
        id,hits,ends,normals,entities,false)~=2 then return nil end
    local hit=buffer.readu8(hits,0)
    if hit==255 then return nil end
    return hit==0
end
local stations={0,-.64,.64,-1.28,1.28}
local function footprint(t,c)
    local q,wet,z=c.q,c.wet,c.z
    local f=c.across and {x=c.right.x,y=c.right.y} or {x=-c.right.y,y=c.right.x}
    local function at(y,x,height)
        return {x=q.x+f.x*y+f.y*x,y=q.y+f.y*y-f.x*x,z=height}
    end
    local top,low=z,z
    local broad=false
    for _,y in ipairs(stations) do
        local a=at(y,0,q.z)
        local level,w=z,wet
        if y~=0 then level,w=surface(a) end
        if not level or wet~=w then return nil,"edge" end
        top=math.max(top,level);low=math.min(low,level)
        if top-low>(wet and .25 or .38) then return nil,"slope" end
        if wet then
            -- Both gunwales need water under them, especially along a sloped bank.
            local width=math.abs(y)>1 and .21 or .39
            for _,side in ipairs({-width,width}) do
                local v,water=surface(at(y,side,q.z))
                if not water or math.abs(v-z)>.25 then return nil,"shore" end
            end
        end
        if not broad then
            local occupied=read("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",
                a.x,a.y,level+.65,.52,false,true,true,true,false,t.h,false)
            if occupied~=false then broad=true end
        end
    end
    if broad then
        -- Trace across and along the hull. A failed test is not clearance.
        for _,y in ipairs(stations) do
            local w=math.abs(y)>1 and .31 or .46
            for _,h in ipairs({.17,.48}) do
                local ok=clearLine(t.h,at(y,-w,top+h),at(y,w,top+h))
                if ok~=true then return nil,ok==false and "blocked" or "probe" end
            end
            local ok=clearLine(t.h,at(y,0,top+.82),at(y,0,top+.09))
            if ok~=true then return nil,ok==false and "blocked" or "probe" end
        end
        for _,x in ipairs({-.30,0,.30}) do
            local tip=x==0 and 1.62 or 1.29
            for _,h in ipairs({.19,.45}) do
                local ok=clearLine(t.h,at(-tip,x,top+h),at(tip,x,top+h))
                if ok~=true then return nil,ok==false and "blocked" or "probe" end
            end
        end
    end
    if wet or c.far then
        local from=offset(t.p,c.dx*.34,c.dy*.34,.04)
        if not from or clearLine(t.h,from,at(0,0,top+.45))~=true then return nil,"path" end
    end
    return {x=q.x,y=q.y,z=top+(wet and .23 or .345),yaw=c.yaw,wet=wet,checked=broad}
end
-- Prioritize nearby open water even when the opposite side has a clear dry spot.
-- Facing the shore, turn the hull parallel to the bank so the stern clears it.
local spots={{1.25,0},{-1.25,0},{0,1.32},{0,2.20},{2.05,0},{-2.05,0}}
local function landing(t,requested)
    local heading=read("ENTITY::GET_ENTITY_HEADING","h->f32",t.p)
    if not finite(heading) then return nil,"heading" end
    local right={x=math.cos(heading),y=math.sin(heading)}
    local dry,issues={},{}
    for i,v in ipairs(spots) do
        local dx,dy=v[1],v[2]
        local q=offset(t.p,dx,dy,0)
        local z,wet
        if q then z,wet=surface(q) end
        if z then
            local c={q=q,z=z,wet=wet,right=right,dx=dx,dy=dy,far=i>3,across=dy>0,
                yaw=dy>0 and heading-math.pi/2 or heading}
            if wet then
                local choice,why=footprint(t,c)
                if choice then return choice end
                issues[i]="water-"..why
            else
                dry[#dry+1]={index=i,c=c}
            end
        else issues[i]="surface" end
    end
    -- Dry land remains close to the player. Only try the front on explicit release.
    for _,v in ipairs(dry) do
        local i=v.index
        if i<=2 or (requested and i==3) then
            local choice,why=footprint(t,v.c)
            if choice then return choice end
            issues[i]=why
        else issues[i]="skip" end
    end
    return nil,table.concat(issues,",")
end
local function mine(t)
    return valid(t.p) and read("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",t.h,t.p)==true
end
local function collision(h,yes)
    return send("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,yes,true,false)
end
local function place(h,q)
    send("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
    send("ENTITY::SET_ENTITY_ROTATION","h,v3,i32,b->",h,q.rx or 0,q.ry or 0,q.yaw,2,true)
    send("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,q.x,q.y,q.z,false,false,false,0)
    send("ENTITY::SET_ENTITY_VELOCITY","h,v3->",h,0,0,0)
end
local function profile(p)
    local id=read("ENTITY::GET_ENTITY_MODEL","h->u64",p)
    local key="kayak_shoulder_1_"..(type(id)=="string" and id:upper() or "local")
    local q=gripCache[key]
    if not q then
        local ok,s=pcall(function() return vise.storage.get(key) end)
        if ok and type(s)=="table" and finite(s.side) and finite(s.height)
            and s.side%1==0 and s.height%1==0 and s.side>=-4 and s.side<=6
            and s.height>=-6 and s.height<=6 then q=s else q={side=0,height=0} end
        gripCache[key]=q
    end
    return key,q.side,q.height
end
local function attach(t,side,height)
    return send("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
        t.h,t.p,-1,X+side*.02,Y,Z+height*.02,0,ROLL,0,false,false,false,false,2)
end
-- In the rolled kayak frame positive X goes up, Y goes forward, Z goes inward.
-- Keep the grip a little further inside the rim as the hull moves away from
-- the shoulder. Avoid extending the target beyond the edge of the cockpit.
local function limit(n,a,b) return math.max(a,math.min(n,b)) end
local function beginFit(t,now)
    local side,height=.02*t.side,.02*t.height
    local g={x=limit(RX-height*.50,.249,.342),y=RY,z=limit(RZ+side*.62,.085,.180)}
    -- Bounds on requested wrist position in the player's frame.
    g.maxZ=math.max(g.z,(X+side)*1.03-.09)
    g.maxX=math.max(g.x,.680-(Z+height)*1.03)
    -- Modest initial correction for the outward / low bias seen on v0.2.3.
    g.x1=math.min(g.maxX,g.x+.055)
    g.y1=g.y+.035
    g.z1=math.min(g.maxZ,g.z+.115)
    g.next=now+.48;g.steps=0;g.count=0
    t.fit=g
end
local function joint(t,tag)
    local idx=read("PED::GET_PED_BONE_INDEX","h,i32->i32",t.p,tag)
    if not finite(idx) or idx<0 or idx>4095 then return end
    local a=point(read("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",t.p,idx))
    if not a then return end
    local x,y,z=read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",t.h,a.x,a.y,a.z)
    if not finite(x) or not finite(y) or not finite(z) or x*x+y*y+z*z>4 then return end
    return {x=x,y=y,z=z}
end
-- Movement gets its own short-lived correction in hull space. Neither the
-- measured walk nor an IK fallback is allowed to change the standing fit.
local function steady(t,g,now,dt)
    local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",t.p)
    local w=g.stride
    if finite(speed) and speed>(w and .14 or .24) then
        if not w then
            local b=g.best
            if not b or b.err>.15 then b=g end
            w={start=now,x=b.x,y=b.y,z=b.z,ax=0,ay=0,az=0,n=0,peak=0,bad=0}
            g.stride=w
        end
        w.last=now
    end
    if not w then return g.a,g.b,g.c,false end
    g.next=now+.23;g.count=0
    local stopped=now-w.last
    if stopped>.26 then
        g.stride=nil
        return g.a,g.b,g.c,false
    end
    local dx,dy,dz=0,0,0
    if stopped<.065 and now-w.start>.11 then
        local v=joint(t,0x590E)
        if v then
            local ex,ey,ez=w.x-v.x,w.y-v.y,w.z-v.z
            local dist=math.sqrt(ex*ex+ey*ey+ez*ez)
            if not g.walk then
                log(string.format("Grip walk hand in kayak %.3f %.3f %.3f",v.x,v.y,v.z))
                g.walk=true
            end
            -- Disregard implausible single-frame samples on turns. Fall back
            -- once to the previous world target if local reach stays lost.
            if dist>.27 then w.bad=w.bad+dt else w.bad=0 end
            if w.bad>.42 then g.worldWalk=true end
            if dist<.42 then
                dx,dy,dz=ex,ey,ez
                if not g.reported then
                    w.n=w.n+1;w.peak=math.max(w.peak,dist)
                    if not w.lo then w.lo=v.z;w.hi=v.z end
                    w.lo=math.min(w.lo,v.z);w.hi=math.max(w.hi,v.z)
                    if now-w.start>2.5 then
                        g.reported=true
                        log(string.format("Stride %s samples %d sideways range %.1fcm peak drift %.1fcm",
                            g.worldWalk and "world" or "hull",w.n,100*(w.hi-w.lo),100*w.peak))
                    end
                end
            end
        end
    end
    -- Damped, non-accumulating feedback. Ignore sub-centimetre noise.
    local function damp(old,d,cap)
        local target=limit(d-limit(d,-.009,.009),-cap,cap)
        return old+limit((target*.76-old)*(1-math.exp(-dt/.041)),-1.25*dt,1.25*dt)
    end
    w.ax=damp(w.ax,dx,.078);w.ay=damp(w.ay,dy,.132);w.az=damp(w.az,dz,.099)
    local k=limit((.26-stopped)/.16,0,1)
    local a=limit(g.a+w.ax*k,g.x-.08,g.maxX)
    local b=limit(g.b+w.ay*k,.075,.395)
    local c=limit(g.c+w.az*k,g.z-.06,math.min(.413,g.maxZ+.035))
    return a,b,c,true
end
local function driveHand(t,now)
    if not t.fit then beginFit(t,now) end
    local g=t.fit
    local dt=limit(now-(g.last or now),0,.06)
    g.last=now
    local function approach(v,w)
        if not v then return w end
        return v+limit(w-v,-dt*.62,dt*.62)
    end
    g.a=approach(g.a,g.x1);g.b=approach(g.b,g.y1);g.c=approach(g.c,g.z1)
    local a,b,c,walking=steady(t,g,now,dt)
    local relative=(walking and not g.worldWalk) or (not walking and g.relative)
    local blend=walking and 0 or 100
    local function hull()
        return send("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",
            t.p,4,t.h,-1,a,b,c,0,blend,160)
    end
    local function world()
        local goal=offset(t.h,a,b,c)
        if not goal then return false end
        return send("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",
            t.p,4,ZERO,-1,goal.x,goal.y,goal.z,0,blend,160)
    end
    local ok
    if relative then ok=hull() else ok=world() end
    if not ok then
        relative=not relative
        if relative then ok=hull() else ok=world() end
        if ok then
            if walking then g.worldWalk=not relative else g.relative=relative end
        end
    end
    if g.link~=ok or g.mode~=relative then
        g.link=ok;g.mode=relative
        log("Shoulder target request="..tostring(ok).." mode="..(relative and "hull" or "world"))
    end
end
local function gripSample(t,now)
    local g=t.fit
    if now<g.next then return end
    local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",t.p)
    g.next=now+.18
    if not finite(speed) or speed>.18 then
        g.count=0
        return
    end
    if g.done then return end
    local v=joint(t,0x590E)
    if not v then g.count=0;return end
    if g.count==0 then g.sx=0;g.sy=0;g.sz=0 end
    g.sx=g.sx+v.x;g.sy=g.sy+v.y;g.sz=g.sz+v.z
    g.count=g.count+1
    if g.count<3 then g.next=now+.055;return end
    g.count=0
    local x,y,z=g.sx/3,g.sy/3,g.sz/3
    local dx,dy,dz=g.x-x,g.y-y,g.z-z
    local err=math.sqrt(dx*dx+dy*dy+dz*dz)
    local elbow=joint(t,0xD3AB)
    local rise=elbow and string.format("%.1fcm",100*(x-elbow.x)) or "unknown"
    log(string.format("Grip idle hand in kayak %.3f %.3f %.3f gap %.1fcm above elbow %s trim %d/%dcm",
        x,y,z,100*err,rise,2*t.side,2*t.height))
    -- Only learn from a stationary arm. Keep the most accurate measured
    -- request in case the game limits reach or refuses a closer target.
    if not g.best or err<g.best.err-.006 then
        g.best={err=err,x=x,y=y,z=z,a=g.x1,b=g.y1,c=g.z1,relative=g.relative}
        g.stale=0
    else
        g.stale=g.stale+1
    end
    if err<.035 or g.steps>=6 or g.stale>=2 then
        local best=g.best
        if best.err>.14 and not g.relative and not g.tried then
            g.tried=true;g.relative=true;g.link=nil;g.stale=0;g.steps=0
            g.x1=best.a;g.y1=best.b;g.z1=best.c
            g.next=now+.41
            return
        end
        g.x1=best.a;g.y1=best.b;g.z1=best.c
        g.relative=best.relative;g.done=true
        log(string.format("Grip held %s best gap %.1fcm request %.3f %.3f %.3f",
            g.relative and "hull" or "world",100*best.err,g.x1,g.y1,g.z1))
        return
    end
    g.steps=g.steps+1
    local function step(d) return limit(.58*d,-.065,.065) end
    g.x1=limit(g.x1+step(dx),g.x-.08,g.maxX)
    g.y1=limit(g.y1+step(dy),.135,.365)
    g.z1=limit(g.z1+step(dz),g.z-.06,g.maxZ)
    g.next=now+.255
end

local function commit(t)
    if not t.changed then return end
    t.changed=false
    local q={side=t.side,height=t.height}
    gripCache[t.key]=q
    local ok,saved=pcall(function() return vise.storage.set(t.key,q) end)
    log(string.format("Grip saved=%s trim %d/%dcm",tostring(ok and saved==true),2*t.side,2*t.height))
    if not ok or saved~=true then note("Grip adjusted for this session") end
end
local function release(reason,q)
    local t=active
    if not t then return end
    active=nil;near=nil;hold=nil;lock=true;scanAt=0
    if t.verified and not t.checkAt then commit(t) end
    if not kayak(t.h) then log("Released handle no longer present");return end
    local h=t.h
    local attached=mine(t)
    if attached then send("ENTITY::DETACH_ENTITY","h,b,b->",h,false,false) end
    if read("ENTITY::IS_ENTITY_ATTACHED","h->b",h)==false and empty(h) then
        if not q and attached and valid(t.p) then
            local ok,v=pcall(landing,t)
            if ok then q=v end
        end
        if not q and (attached or not t.verified) then q=t.safe or t.origin end
        if q then place(h,q) end
    end
    if not collision(h,true) then log("Collision restore call failed") end
    log(reason.." collisionDisabled="..tostring((read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h))))
end
local function lift(p,h,now)
    if not playerOK(p) or not reach(h,pos(p)) or not loose(h) then return end
    if not handsFree(p) then note("Free your hands first");return end
    local origin=pos(h)
    local rx,ry,yaw=read("ENTITY::GET_ENTITY_ROTATION","h,i32->v3",h,2)
    if not origin or not finite(rx) or not finite(ry) or not finite(yaw) then note("Kayak position unavailable");return end
    origin.rx=rx;origin.ry=ry;origin.yaw=yaw
    log("Empty kayak native carryable="..tostring((read("TASK::GET_IS_CARRIABLE_ENTITY","h->b",h))))
    local key,side,height=profile(p)
    active={p=p,h=h,origin=origin,at=now,nextCheck=now+.7,key=key,
        side=side,height=height}
    if not collision(h,false) or not attach(active,side,height) then
        release("Lift rejected",origin);note("Kayak lift unavailable");return
    end
    log("Lift requested")
end
local function carrying(t,now)
    if not kayak(t.h) then release("Kayak unloaded");return false end
    if not empty(t.h) then release("Seat occupied");return false end
    if not mine(t) then
        if not t.verified and now-t.at<.30 then return true end
        release("Attachment lost");note("Kayak attachment unavailable");return false
    end
    if now-t.at<.12 then return true end
    if not t.verified then
        local q=pos(t.h)
        local x,y,z
        if q then x,y,z=read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",t.p,q.x,q.y,q.z) end
        local rx,ry,rz=read("ENTITY::GET_ENTITY_ROTATION","h,i32->v3",t.h,2)
        if not finite(x) or not finite(y) or not finite(z) or math.abs(x-X-.02*t.side)>.48 or math.abs(y-Y)>.6 or math.abs(z-Z-.02*t.height)>.6 then
            release("Lift offset refused",t.origin);note("Kayak position out of range");return false
        end
        t.verified=true
        log(string.format("Attached %.3f %.3f %.3f rot %.1f %.1f %.1f",x,y,z,rx or 0,ry or 0,rz or 0))
    end
    driveHand(t,now)
    if t.checkAt and now>=t.checkAt then
        t.checkAt=nil
        if mine(t) then commit(t) end
    end
    gripSample(t,now)
    if now>=t.nextCheck then
        t.nextCheck=now+1.5
        if read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",t.h)==false then
            if not collision(t.h,false) then release("Collision guard");return false end
        end
        -- Only refresh the emergency landing point on an unobstructed stretch.
        local q=landing(t)
        if q then t.safe=q end
        t.water=q and q.wet
    end
    return true
end
local function input(ids)
    local result={}
    for _,name in ipairs(ids) do result[#result+1]=vise.joaat("INPUT_"..name) end
    return result
end
local square=input({"JUMP","RELOAD","MELEE_ATTACK","MELEE_ATTACK_LIGHT","MELEE_ATTACK_HEAVY","MELEE_GRAPPLE"})
local carried=input({"ENTER","SPRINT","AIM","SELECT_WEAPON"})
local attacks=input({"ATTACK","ATTACK2","MELEE_BLOCK","MELEE_GRAPPLE_ATTACK"})
local function block(ids)
    for _,id in ipairs(ids) do send("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,id,true) end
end
-- Frame-only input suppression. The physical Square state comes from VISE
-- before any game actions are masked, so grip edits and holds still work.
local heldBy,tailEnd
local function suppressAttack()
    block(square)
    block(attacks)
    local pid=read("PLAYER::GET_PLAYER_INDEX","->i32")
    if finite(pid) and pid>=0 then
        send("PLAYER::DISABLE_PLAYER_FIRING","i32,b->",pid,true)
    end
end
local function guardRelease(p,down,now)
    if not heldBy then return false end
    if heldBy~=p or not playerOK(p) then
        heldBy=nil;tailEnd=nil;return false
    end
    -- The kayak may already be outside pickup range. Consume the remainder
    -- of the same press and a short release buffer even during scan cooldown.
    if not tailEnd and not down then tailEnd=now+.20 end
    if tailEnd and (now>=tailEnd or now<tailEnd-.21 or down) then
        heldBy=nil;tailEnd=nil;return false
    end
    suppressAttack()
    return true
end
local phone=input({"PHONE"})
local function tune(t,now)
    if not t.verified then return end
    if t.edit then block(phone) end
    local function hit(key,pad)
        return vise.input.just_pressed(key) or (t.edit and vise.input.pad_just_pressed(pad))
    end
    local dx=(hit(39,"DPAD_RIGHT") and 1 or 0)-(hit(37,"DPAD_LEFT") and 1 or 0)
    local dz=(hit(38,"DPAD_UP") and 1 or 0)-(hit(40,"DPAD_DOWN") and 1 or 0)
    if math.abs(dx)+math.abs(dz)~=1 or not mine(t) then return end
    local x,z=t.side+dx,t.height+dz
    if x< -4 or x>6 or z< -6 or z>6 then note("Grip adjustment limit");return end
    -- Reapply the existing relation only on a deliberate nudge. Never detach for alignment.
    if not attach(t,x,z) then note("Grip adjustment unavailable");return end
    t.side=x;t.height=z;t.changed=true;t.checkAt=now+.18;beginFit(t,now)
    t.showAt=now+2.5
end
-- One live boat. Only reparent the empty kayak already carried by this script.
local Rack=(function()
    local R={}
    local mounted,candidate,nextScan,checkAt=nil,nil,0,0
    local remember="rh_kayak_link_v1"
    local pickups={}
    if vise.mm3_64 then
        for _,name in ipairs({"bison","bison900","bison4","bison1800","bison3800","bobcatxl","caracara4x4",
            "contender","declasse500","ganado","kamacho","montagnepu","picador","rebel","riata","riataclassic",
            "sandking_4dr","sandkingxt","walton","yosemite","yosemite1500"}) do
            local ok,m=pcall(vise.mm3_64,name)
            if ok and type(m)=="string" then pickups[m:upper()]=name end
        end
    end
    local function model(h) return read("ENTITY::GET_ENTITY_MODEL","h->u64",h) end
    local function linked(h,v)
        return read("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",h,v)==true
    end
    local function parked(v)
        local speed=read("ENTITY::GET_ENTITY_SPEED","h->f32",v)
        return finite(speed) and speed<.15 and empty(v)
            and read("ENTITY::IS_ENTITY_DEAD","h->b",v)==false
            and read("ENTITY::IS_ENTITY_UPSIDEDOWN","h->b",v)==false
            and read("ENTITY::IS_ENTITY_ATTACHED","h->b",v)==false
    end
    local function localPoint(v,q)
        if q then return point(read("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",v,q.x,q.y,q.z)) end
    end
    local function bone(v,name)
        local hash=vise.joaat(name)
        if hash>=2147483648 then hash=hash-4294967296 end
        local idx=read("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,i32->i32",v,hash)
        if not finite(idx) or idx<1 or idx>4095 then return end
        return localPoint(v,point(read("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",v,idx)))
    end
    local function geometry(v,m)
        local lo,hi=buffer.create(16),buffer.create(16)
        if not send("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",m,lo,hi) then return end
        local min=point(buffer.readf32(lo,0),buffer.readf32(lo,4),buffer.readf32(lo,8))
        local max=point(buffer.readf32(hi,0),buffer.readf32(hi,4),buffer.readf32(hi,8))
        if not min or not max or max.x<.63 or max.x>1.85 or max.z<.42 or max.z>3.9
            or min.y>-.9 or max.y<.9 or max.y-min.y<3.18 or max.y-min.y>11 then return end
        local rear,front=bone(v,"windscreen_r"),bone(v,"windscreen")
        local rack=bone(v,"roofrack") or bone(v,"roof_rack") or bone(v,"roofrack_1")
        local roof=math.max(max.z,rack and rack.z or 0)
        local center=(min.y+max.y)*.5
        if rack and rack.z>max.z-.23 then center=rack.y
        elseif rear and front and front.y>rear.y+.35 then center=(front.y+rear.y)*.5
        elseif front then center=front.y-.86 end
        center=limit(center,min.y+1.48,max.y-1.48)
        local t={v=v,m=m,left=min.x,right=max.x,back=min.y,front=max.y,
            roof={y=center,z=roof+.32,rx=0}}
        -- Bow toward the cab. Negative local pitch raises the stern over the tailgate.
        local truck=pickups[m:upper()]
        if truck and max.z<1.86 then
            local cab=rear and rear.y or min.y+1.85
            local length=limit(cab-min.y-.22,1.20,2.35)
            local angle=math.atan(.67/length)
            local floor=math.max(min.z+.54,max.z-1.02)
            t.bed={y=min.y+length-1.62*math.cos(angle),z=floor+.315+1.62*math.sin(angle),rx=-angle}
        end
        return t
    end
    local function beside(r,p)
        local q=localPoint(r.v,pos(p))
        if not q or math.abs(q.z)>1.85 or q.x<r.left-1.70 or q.x>r.right+1.70
            or q.y<r.back-1.75 or q.y>math.min(r.front-.6,r.roof.y+1.6) then return false end
        if math.abs(q.x)<.5 and q.y>r.back+.28 then return false end
        return true,q.y<r.back+1.65
    end
    local lastStatus,reason,source
    local probes={{0,0},{0,2.35},{-2.1,0},{2.1,0},{0,-2.35}}
    local function choose(p,h,now,force)
        if not force and now<nextScan and now>=nextScan-.5 then return candidate end
        nextScan=now+.42
        local seen={}
        local at=pos(p)
        local best,score
        local nearest=100
        reason="Stand next to a parked truck or car"
        local function consider(v,how)
            if not v or seen[v] or v==h or not valid(v) then return end
            seen[v]=true
            local m=model(v)
            if type(m)~="string" or m:upper()==MODEL:upper() then return end
            local q=localPoint(v,at)
            if not q or math.abs(q.x)>3.7 or math.abs(q.y)>7.5 or math.abs(q.z)>2.3 then return end
            local d=q.x*q.x+q.y*q.y
            local function reject(msg)
                if d<nearest then nearest=d;reason=msg end
            end
            if read("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",m)~=true and not pickups[m:upper()] then
                return reject("Vehicle type not supported")
            end
            if not parked(v) then return reject("Park the vehicle and empty its seats") end
            if read("VEHICLE::IS_VEHICLE_A_CONVERTIBLE","h,b->b",v,false)==true then
                return reject("Use a fixed roof")
            end
            local r=geometry(v,m)
            if not r then return reject("Vehicle dimensions unavailable") end
            if not beside(r,p) then return reject("Move closer to the side or tailgate") end
            -- Compare distance to the body, not the origin of a long pickup.
            local dx=math.max(0,r.left-q.x,q.x-r.right)
            local dy=math.max(0,r.back-q.y,q.y-r.front)
            local weight=dx*dx+dy*dy
            if not score or weight<score-.06 then best=r;score=weight;source=how end
        end
        consider(read("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h"),"last")
        consider(read("VEHICLE::GET_LAST_DRIVEN_VEHICLE","->h"),"driven")
        -- The carried boat can win a query centered on the ped. Probe off
        -- the shoulders and toward the parked vehicle when history misses.
        if at and not best then
            for _,v in ipairs(probes) do
                local q=at
                if v[1]~=0 or v[2]~=0 then q=offset(p,v[1],v[2],0) end
                if q then
                    for _,flags in ipairs({70,127}) do
                        consider(read("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",
                            q.x,q.y,q.z,5.5,"0x0000000000000000",flags),"nearby")
                    end
                end
            end
        end
        if not best and at then
            -- A model-filtered search can still see the pickup when the
            -- generic query only returns the attached boat.
            for _,id in ipairs({"0x65A46D35B8A9CFAD","0x9F29DF31FB88898F","0x6034E585C058FD02", -- vise-validate: model-hash
                "0x81BDC927EE9C8D03","0x090032E09079F6FE","0x8F3AF4A6D6096AE5"}) do -- vise-validate: model-hash
                consider(read("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",at.x,at.y,at.z,5.6,id,0),"pickup")
                if best then break end
            end
        end
        local status=best and (source.." "..best.m) or reason
        if force or status~=lastStatus then log("Stow scan "..status) end
        if best and not force and (not candidate or candidate.v~=best.v) then
            note("Roof stow   D-pad Right / J")
        end
        lastStatus=status;candidate=best
        return candidate
    end
    -- The short reload record never creates a vehicle. Require the identical
    -- live pair and a pre-existing attachment before accepting it.
    local function encode(h)
        return (h:gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
    end
    local function decode(s)
        if type(s)~="string" or #s~=#ZERO*2 or s:find("[^0-9a-f]") then return end
        return (s:gsub("..",function(c) return string.char(tonumber(c,16)) end))
    end
    local function save(r)
        local item={}
        if r then item={boat=encode(r.h),car=encode(r.v),model=r.m,kind=r.kind} end
        pcall(function() vise.storage.set(remember,item) end)
    end
    -- Store deltas from the automatic fit. Never share roof, bed, shoulder
    -- or vehicle model settings. One step is 2 cm or 1 degree.
    local axes={
        {key="height",label="Height",lo=-25,hi=25},
        {key="along",label="Fore / aft",lo=-50,hi=50},
        {key="side",label="Side",lo=-30,hi=30},
        {key="pitch",label="Tilt",lo=-30,hi=30},
        {key="yaw",label="Heading",lo=-35,hi=35},
        {key="roll",label="Roll",lo=-90,hi=90}
    }
    local function trimCopy(values)
        local t={}
        for _,a in ipairs(axes) do
            local v=type(values)=="table" and values[a.key]
            t[a.key]=(finite(v) and v%1==0 and v>=a.lo and v<=a.hi) and v or 0
        end
        return t
    end
    local function trimKey(r)
        return "rh_kayak_fit_1_"..r.kind.."_"..r.m:upper():gsub("^0X","")
    end
    local function loadTrim(r)
        local ok,data=pcall(function() return vise.storage.get(trimKey(r)) end)
        r.trim=trimCopy(ok and data)
    end
    local function transform(r,d)
        local q=r[r.kind]
        return {x=d.side*.02,y=q.y+d.along*.02,z=q.z+d.height*.02,
            rx=q.rx+math.rad(d.pitch),ry=math.rad(d.roll),rz=math.rad(d.yaw)}
    end
    local function fit(r,d)
        local q=transform(r,d or r.trim)
        return send("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
            r.h,r.v,-1,q.x,q.y,q.z,q.rx,q.ry,q.rz,false,false,false,false,2)
    end
    local function live(r)
        return valid(r.v) and model(r.v)==r.m and kayak(r.h) and linked(r.h,r.v) and empty(r.h)
    end
    local function updateFit(r,d)
        -- Reuse the exact relation, as for live shoulder alignment. Never detach.
        if not live(r) then return false end
        return fit(r,d) and linked(r.h,r.v)
    end
    local function cancelFit(r)
        if not r or not r.adjust then return end
        local dirty=r.adjust.dirty
        r.adjust=nil
        if dirty and not updateFit(r,r.trim) then
            log("Could not restore previous alignment. Stored values unchanged")
        end
    end
    function R.cancel() cancelFit(mounted) end
    local editMask=input({"PHONE","SPRINT","DUCK","COVER","ENTER","SELECT_WEAPON","AIM","FRONTEND_CANCEL"})
    local editRows={{"square","Reset"},{"circle","Cancel"},{"cross","Save fit"}}
    local function pressed(pad,key)
        return vise.input.pad_just_pressed(pad) or vise.input.just_pressed(key)
    end
    local function editFit(r)
        local e=r.adjust
        block(editMask);suppressAttack()
        if pressed("CIRCLE",8) then
            cancelFit(r);note("Previous fit restored");return
        end
        if pressed("CROSS",13) then
            if not live(r) then cancelFit(r);return end
            local d=trimCopy(e.d)
            local ok,result=pcall(function() return vise.storage.set(trimKey(r),d) end)
            if not ok or result~=true then
                note("Could not save fit. Retry or cancel");return editRows
            end
            r.trim=d;r.adjust=nil
            note(r.kind=="roof" and "Roof fit saved for this model" or "Bed fit saved for this model")
            log(string.format("Saved %s %s height %d along %d side %d cm pitch %d yaw %d roll %d deg",
                r.m,r.kind,2*d.height,2*d.along,2*d.side,d.pitch,d.yaw,d.roll))
            return
        end
        local draft
        if pressed("SQUARE",82) then
            draft=trimCopy(nil)
        elseif pressed("DPAD_UP",38) then e.index=(e.index-2)%#axes+1
        elseif pressed("DPAD_DOWN",40) then e.index=e.index%#axes+1
        else
            local delta=(pressed("DPAD_RIGHT",39) and 1 or 0)-(pressed("DPAD_LEFT",37) and 1 or 0)
            if delta~=0 then
                local a=axes[e.index]
                local n=e.d[a.key]+delta
                if n<a.lo or n>a.hi then note("Adjustment limit");return editRows end
                draft=trimCopy(e.d);draft[a.key]=n
            end
        end
        if draft then
            if updateFit(r,draft) then
                e.d=draft;e.dirty=true;untilAt=0
            else
                note("Adjustment unavailable")
            end
        end
        return editRows
    end
    function R.caption()
        local r=mounted
        local e=r and r.adjust
        if not e then return end
        local a=axes[e.index]
        local unit=e.index<=3 and "cm" or "deg"
        local n=e.d[a.key]*(e.index<=3 and 2 or 1)
        local direction=""
        if n~=0 then
            if e.index==2 then direction=n>0 and " forward" or " back"
            elseif e.index==3 then direction=n>0 and " right" or " left"
            elseif e.index==4 then direction=n>0 and " bow up" or " bow down" end
        end
        return string.format("%s    %d/%d    %s    %+d %s%s",
            r.kind=="roof" and "ROOF" or "BED",e.index,#axes,a.label,n,unit,direction)
    end
    local restored=false
    local function restore(p)
        if restored or not valid(p) or read("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return end
        restored=true
        local ok,data=pcall(function() return vise.storage.get(remember) end)
        if not ok or type(data)~="table" then return end
        local h,v=decode(data.boat),decode(data.car)
        if not h or not v or not kayak(h) or not valid(v) or model(v)~=data.model or not linked(h,v) then return end
        local r=geometry(v,data.model)
        if r and r[data.kind] and (data.kind=="roof" or data.kind=="bed") then
            r.h=h;r.kind=data.kind;loadTrim(r);mounted=r;log("Found mounted kayak after reload")
        end
    end
    local function looseBoat(h)
        return read("ENTITY::IS_ENTITY_ATTACHED","h->b",h)==false
    end
    local function unhook(h,owner)
        return linked(h,owner) and send("ENTITY::DETACH_ENTITY","h,b,b->",h,false,false) and looseBoat(h)
    end
    local function stow(t,r,kind,now)
        if not t.verified or not mine(t) or not empty(t.h) or not valid(r.v) or model(r.v)~=r.m
            or not parked(r.v) or not beside(r,t.p) or not r[kind] then note("Mount no longer available");return end
        r.h=t.h;r.kind=kind;loadTrim(r)
        local q=transform(r,r.trim)
        if not unhook(t.h,t.p) then note("Could not release kayak");return end
        if not fit(r) or not linked(t.h,r.v) then
            if linked(t.h,r.v) then unhook(t.h,r.v) end
            if looseBoat(t.h) then
                attach(t,t.side,t.height)
                if not mine(t) then
                    if looseBoat(t.h) then place(t.h,t.safe or t.origin);collision(t.h,true) end
                    active=nil
                end
            end
            note("Mount unavailable");return
        end
        commit(t)
        r.origin=t.origin;r.safe=t.safe;r.loadedAt=pos(r.v)
        active=nil;near=nil;candidate=nil;hold=nil;lock=true;nextScan=0
        mounted=r;checkAt=now+.18;save(r)
        note(kind=="roof" and "Kayak stowed on roof" or "Kayak stowed in bed")
        log(string.format("Stowed %s on %s y %.2f z %.2f pitch %.1f",kind,r.m,q.y,q.z,math.deg(q.rx)))
    end
    local function take(r,p,now)
        if not valid(r.v) or not parked(r.v) or not beside(r,p) or not kayak(r.h)
            or not empty(r.h) or not linked(r.h,r.v) then return end
        if not handsFree(p) then note("Free your hands first");return end
        local key,side,height=profile(p)
        local t={p=p,h=r.h,at=now,nextCheck=now+.7,key=key,side=side,height=height}
        t.safe=landing(t,true)
        t.origin=t.safe
        -- A previous emergency point can be miles away after a drive.
        local here=pos(r.v)
        if not t.origin and here and r.loadedAt and (here.x-r.loadedAt.x)^2+(here.y-r.loadedAt.y)^2+(here.z-r.loadedAt.z)^2<1 then
            t.origin=r.safe or r.origin
        end
        if not t.origin then note("Move to the clear side of the vehicle");return end
        if not unhook(r.h,r.v) then note("Could not release kayak");return end
        if not attach(t,side,height) or not mine(t) then
            if mine(t) then unhook(t.h,p) end
            if looseBoat(t.h) then fit(r) end
            if looseBoat(t.h) then
                place(t.h,t.origin);collision(t.h,true);mounted=nil;save(nil)
            end
            note("Shoulder grip unavailable");return
        end
        active=t;mounted=nil;hold=nil;lock=true;near=nil;nextScan=0;save(nil)
        note("Unloaded kayak to shoulder")
    end
    local get={{"left","Adjust fit"},{"right","Unload kayak"}}
    local roof={{"right","Stow on roof"},{"square","Hold to set down kayak"}}
    local bed={{"left","Truck bed"},{"right","Stow on roof"},{"square","Hold to set down"}}
    local roofWet={{"right","Stow on roof"},{"square","Hold to launch kayak"}}
    local context=input({"CONTEXT","CONTEXT_SECONDARY"})
    local function right() return vise.input.pad_just_pressed("DPAD_RIGHT") or vise.input.just_pressed("J") end
    function R.offer(t,now,down)
        if not t.verified or t.edit or down or hold then return end
        local roofKey=right()
        local bedKey=vise.input.pad_just_pressed("DPAD_LEFT") or vise.input.just_pressed("G")
        local pressed=roofKey or bedKey
        local r=choose(t.p,t.h,now,pressed)
        if not r or not valid(r.v) or not parked(r.v) then
            if pressed then note(reason or "Move beside a parked vehicle") end
            return
        end
        local close,rear=beside(r,t.p)
        if not close then
            if pressed then note("Move to the side or rear") end
            return
        end
        block(context)
        local hasBed=rear and r.bed
        if roofKey then stow(t,r,"roof",now);return end
        if bedKey then
            if hasBed then stow(t,r,"bed",now)
            elseif r.bed then note("Move to the tailgate")
            else note("Roof only   D-pad Right / J") end
            return
        end
        if hasBed then return bed end
        return t.water and roofWet or roof
    end
    function R.tick(p,now)
        restore(p)
        local r=mounted
        if not r then return false end
        if now<checkAt and now>checkAt-.5 then return true end
        checkAt=now+.16
        if not kayak(r.h) then mounted=nil;save(nil);return false end
        if not valid(r.v) or model(r.v)~=r.m or not linked(r.h,r.v) then
            if looseBoat(r.h) then collision(r.h,true) end
            mounted=nil;save(nil);log("Carrier link ended");return false
        end
        if read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",r.h)==false then collision(r.h,false) end
        return true
    end
    function R.prompt(p,now,down)
        local r=mounted
        if not r or not playerOK(p) or not valid(r.v) or not beside(r,p) or not parked(r.v) then
            cancelFit(r);return
        end
        block(context)
        if r.adjust then
            if p~=r.adjust.player then cancelFit(r);return end
            return editFit(r)
        end
        if not down and (pressed("DPAD_LEFT",71) or vise.input.just_pressed("G")) then
            if not live(r) then return end
            r.adjust={player=p,d=trimCopy(r.trim),index=1}
            untilAt=0
            return editRows
        end
        if not down and right() then take(r,p,now);return end
        return get
    end
    return R
end)()

local pick={{"square","Hold to carry kayak"}}
local drop={{"square","Hold to set down kayak"}}
local launch={{"square","Hold to launch kayak"}}
local lastStatus,lastReported="",0
local function checkNear(p,h,now)
    local ready=loose(h)
    local hands=handsFree(p)
    local status=tostring(ready).."/"..tostring(hands)
    if lastStatus~=status or now-lastReported>18 then
        lastStatus=status;lastReported=now
        log("Beside kayak ready/hands="..status.." driverFree="..tostring((read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO))
            .." passengers="..tostring((read("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS","h->i32",h)))
            .." collisionOff="..tostring((read("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)))
            .." nativeCarry="..tostring((read("TASK::GET_IS_CARRIABLE_ENTITY","h->b",h))))
    end
    return ready and hands
end
local function tick(now)
    local p=read("PLAYER::PLAYER_PED_ID","->h")
    local down=vise.input.pad_is_down("SQUARE")
    local tap=not down and not lock and hold and active and active.verified
        and hold.h==active.h and hold.p==p and now-hold.at<.42
    if not down then hold=nil;lock=false end
    if active and (active.p~=p or not playerOK(p) or now<active.at) then
        heldBy=nil;tailEnd=nil;release("Carry interrupted");return
    end
    if not active and Rack.tick(p,now) then
        guardRelease(p,down,now)
        return Rack.prompt(p,now,down)
    end
    local guarded=false
    local offered
    if active then
        heldBy=down and p or nil;tailEnd=nil
        suppressAttack()
        guarded=true
        if vise.input.just_pressed(8) then release("Keyboard release");return end
        if not carrying(active,now) then return end
        block(carried)
        if tap then active.edit=not active.edit end
        if not down then tune(active,now) end
        if not tap then
            offered=Rack.offer(active,now,down)
            if not active then return end
        end
    else
        guarded=guardRelease(p,down,now)
        if not near and now<scanAt and scanAt-now<2 then return end
        if not playerOK(p) then near=nil;scanAt=now+.45;hold=nil;return end
        local q=pos(p)
        if near and not reach(near,q) then near=nil;hold=nil end
        if not near then near=find(q);scanAt=now+.50 end
        if not near or not checkNear(p,near,now) then near=nil;hold=nil;scanAt=now+.34;return end
    end
    if not guarded then
        if down then suppressAttack() else block(square) end
    end
    local target=active and active.h or near
    if down and not lock then
        if not hold and vise.input.pad_just_pressed("SQUARE") then hold={p=p,h=target,at=now} end
        if hold and (hold.h~=target or hold.p~=p) then hold=nil end
    end
    if not lock and (vise.input.just_pressed("K") or (hold and down and now-hold.at>=.55)) then
        lock=true;hold=nil
        if active then
            if not active.verified then return drop end
            local q,why=landing(active,true)
            if not q then
                log("Landing checks R/L/front/far/right/left "..tostring(why))
                note("Move closer to open water or clear ground")
                return drop
            end
            log(string.format("Landing %s level %.2f detailed=%s",q.wet and "water" or "land",q.z,tostring(q.checked)))
            release(q.wet and "Launched" or "Set down",q)
        else lift(p,target,now) end
        return
    end
    if active then return offered or (active.water and launch or drop) end
    return pick
end
local Hint=(function()
    local ok,D=pcall(require,"ui_kit_draw")
    local found,L=pcall(require,"ui_kit_look")
    local enabled=ok and found and type(D)=="table" and type(L)=="table" and L.hints~=nil
    local white,ink={249,249,249,1},{8,8,10,1}
    local active,usingGame,last,appear=nil,false,nil,0
    local names={left="D-pad Left",right="D-pad Right",tri="Triangle",square="Square",cross="X",circle="Circle",up="D-pad Up",key="Ctrl+Shift+5"}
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
        elseif k=="right" or k=="left" then
            local sign=k=="right" and 1 or -1
            stroke(-.25*sign,0,.245*sign,0)
            stroke(.055*sign,-.19,.25*sign,0);stroke(.25*sign,0,.055*sign,.19)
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

-- Share the current interaction with the shoreline script without a second
-- vehicle scan. Keep priority through lift/drop frames that have no label.
local kayakPrompt=false
if vise.exports and vise.exports.provide then
    vise.exports.provide("off_the_grid.kayak_prompt.v1",function()
        return kayakPrompt or active~=nil or heldBy~=nil
    end)
end
local errorAt=0
vise.on_tick(function()
    local now=vise.time.clock()
    local ok,rows=pcall(tick,now)
    if not ok then
        pcall(release,"Script interrupted")
        if now>=errorAt then log(tostring(rows));errorAt=now+5 end
        rows=nil
    end
    kayakPrompt=rows~=nil and rows~=false
    Hint.update(rows)
end)
vise.ui.on_hud(function()
    Hint.fallback()
    local now=vise.time.clock()
    local caption=Rack.caption()
    if caption then
        Hint.line(caption,3.0,true)
        Hint.line(now<untilAt and notice or "Up / Down   Select      Left / Right   Adjust",1.65,true)
    elseif now<untilAt then Hint.line(notice,1.65,true)
    elseif active and active.verified then
        if active.edit or (active.showAt and now<active.showAt) then
            Hint.line(string.format("Shoulder   Side %+.0f cm    Height %+.0f cm",active.side*2,active.height*2),2.9,true)
            if active.edit then Hint.line("D-pad adjusts grip    Tap Square to finish",1.65,true) end
        elseif now-active.at<4 then Hint.line("Tap Square to adjust grip",1.65,true)
        elseif now-active.at<9 then Hint.line("Check roof stow   D-pad Right / J",1.65,true) end
    end
end)
vise.on_unload(function()
    kayakPrompt=false;heldBy=nil
    pcall(Rack.cancel);pcall(release,"Script unloaded")
end)
log("0.3.3 ready. Hold Square or press K beside an empty kayak.")

