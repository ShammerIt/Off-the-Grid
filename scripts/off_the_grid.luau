-- Off the Grid 0.14.34 | Trotter bed and cabin access
-- Entry and return from 0.4.0. All survey reads and marks require explicit input.
local ACTION="U"
-- Set false to use the original explicit diagnostic entry and exit modes.
local CONTEXT_ENTRY=true
local CONTEXT_SEAT_TRANSFER=true -- temporary native release + masked aisle placement
local ZERO=string.rep(string.char(0),16)
local Fleet=require("off_the_grid_profiles")
local P=Fleet.list[1]
local function landing(f)
    local q=P.entry.landing
    return {x=f.p.x+q.x*f.y+q.y*f.x,y=f.p.y-q.x*f.x+q.y*f.y,z=f.p.z+q.z}
end
local phase,rig,base,trial="outside",nil,nil,nil
-- Armed on script load and after an involuntary loss of floor contact.
local cabinLink={}
local deadline,nextTick,expires=0,0,0
local lastRV,custom,customPoint,anchor,readyAt,lastNear
local title,detail="",""
local loaded,Prompt=pcall(require,"prompt_helpers")
local promptId,promptKind,failedPrompt,promptStart
local suppressUntil=0
local surveyText,surveyUntil="",0
local storageResults,landmarks={},{}
local watch,motion
local warningUntil=0
local function log(s)
    vise.log("[RH6] "..string.sub(s,1,237))
end
local function note(s)
    surveyText,surveyUntil=s,vise.time.clock()+5
    log(s)
end
local function show(a,b)
    title,detail,expires=a,b or "",vise.time.clock()+5
    log(a.." "..detail)
end
local function clearPrompt()
    if promptId then
        local ok,removed=pcall(Prompt.remove,promptId)
        if not ok or not removed then return false end
    end
    promptId,promptKind,failedPrompt=nil,nil,nil
    return true
end
local function offer(kind,name,q,now,hotkey)
    if now<suppressUntil then return false end
    if promptKind~=kind then
        if not clearPrompt() then return hotkey end
        promptKind=kind
    end
    if loaded and type(Prompt)=="table" and not failedPrompt then
        if promptId then
            local ok,live=pcall(Prompt.exists,promptId)
            if not ok or not live then
                clearPrompt()
                failedPrompt=true
            end
        end
        if not promptId and not failedPrompt then
            local ok,id,err=pcall(Prompt.on,rig.h,name,q.x,q.y,q.z)
            if ok and id then
                promptId,promptStart=id,now
                log("Prompt "..kind.." ready")
                if err then log(tostring(err)) end
            else
                failedPrompt=true
                log("Use "..ACTION..". Prompt unavailable: "..tostring(err or id))
            end
        end
        if promptId and not failedPrompt then
            local ok,pressed=pcall(Prompt.pressed,promptId)
            if ok and pressed==true and now>promptStart+0.20 then return true end
            if not ok then failedPrompt=true end
        end
    end
    return hotkey
end
local function abandon(reason)
    if motion then
        log("Door ID 2 "..motion.stage.." stopped: "..reason..". Closure unconfirmed. No forced shut.")
        warningUntil=vise.time.clock()+9
        motion=nil
    end
end
local function outside()
    cabinLink=nil
    abandon("session ended")
    clearPrompt()
    surveyUntil=0
    rig,base,trial,readyAt,lastNear=nil,nil,nil,nil,nil
    phase="outside"
    suppressUntil=vise.time.clock()+1.2
    nextTick=suppressUntil
end
local function finite(x)
    return type(x)=="number" and x==x and math.abs(x)<math.huge
end
local function vec(x,y,z)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function dist(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function exists(h)
    return vise.native.handle_valid(h) and vise.native.call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function player()
    local h=vise.native.call("PLAYER::PLAYER_PED_ID","->h")
    if exists(h) and vise.native.call("ENTITY::IS_ENTITY_DEAD","h->b",h)==false then return h end
end
local function position(h)
    return vec(vise.native.call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true))
end
local function speed(h)
    local s=vise.native.call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    return finite(s) and math.abs(s) or math.huge
end
local function inVehicle(h)
    return vise.native.call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)
end
local function vehicle(h)
    return vise.native.call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",h,false)
end
local function free(h)
    local c=vise.native.call("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)
    if c~=false then return false,"collision disabled="..tostring(c) end
    local f=vise.native.call("ENTITY::_IS_ENTITY_FROZEN","h->b",h)
    if f~=false then return false,"frozen="..tostring(f) end
    local w=vise.native.call("ENTITY::IS_ENTITY_WAITING_FOR_WORLD_COLLISION","h->b",h)
    if w~=false then return false,"waiting collision="..tostring(w) end
    local water=vise.native.call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)
    if water~=false then return false,"in water="..tostring(water) end
    return true
end
local function frame(h,ped,boardingSpeedLimit,discovering)
    if not exists(h) then return nil,"RV missing" end
    local v=speed(h)
    local limit=boardingSpeedLimit or 0.10
    if v>limit then return nil,string.format("RV speed=%.6f > %.2f",v,limit),"speed" end
    local m=vise.native.call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local profile=Fleet.get(m,h)
    if not profile or (not discovering and profile~=P) then return nil,"RV model mismatch" end
    local clear,reason=free(h)
    if not clear then return nil,reason end
    local p=position(h)
    local d=vec(vise.native.call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
    local up=vise.native.call("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)
    if not p then return nil,"RV position unavailable" end
    if not d then return nil,"RV forward vector unavailable" end
    if not finite(up) or up<0.993 then
        return nil,"RV upright="..tostring(up).." < 0.993 or invalid",finite(up) and up>=.97 and "tilt" or nil
    end
    if math.abs(d.z)>0.09 then return nil,string.format("RV forward Z=%.6f exceeds 0.09",d.z),math.abs(d.z)<.22 and "tilt" or nil end
    local n=math.sqrt(d.x*d.x+d.y*d.y)
    if n<0.96 or n>1.04 then return nil,string.format("RV horizontal norm=%.6f outside 0.96-1.04",n) end
    return {profile=profile,h=h,ped=ped,p=p,x=d.x/n,y=d.y/n}
end
local function stable(boardingSpeedLimit)
    if player()~=rig.ped then return false,"player mismatch" end
    local faded=vise.native.call("CAMERA::IS_SCREEN_FADED_IN","->b")
    if faded~=true then return false,"screen faded in="..tostring(faded) end
    local f,reason,kind=frame(rig.h,rig.ped,boardingSpeedLimit)
    if not f then return false,reason,kind end
    local shift=dist(f.p,rig.p)
    if not (shift<0.15) then return false,string.format("RV shift=%.6f >= 0.15",shift) end
    local dot=f.x*rig.x+f.y*rig.y
    if not (dot>0.9998) then return false,string.format("RV heading dot=%.8f <= 0.9998",dot) end
    return true
end
local function relative(p)
    local dx,dy=p.x-rig.p.x,p.y-rig.p.y
    return vec(dx*rig.y-dy*rig.x,dx*rig.x+dy*rig.y,p.z-rig.p.z)
end
local function describe(p)
    local q=relative(p)
    return string.format("R=%+.2f F=%+.2f localZ=%+.2f worldZ=%.2f",q.x,q.y,q.z,p.z)
end
local function falling(h)
    return vise.native.call("PED::IS_PED_FALLING","h->b",h)~=false
        or vise.native.call("PED::IS_PED_RAGDOLL","h->b",h)~=false
end
local function air(h)
    return vise.native.call("ENTITY::IS_ENTITY_IN_AIR","h->b",h)~=false
end
local function onFoot(h)
    return inVehicle(h)==false and not vise.native.handle_valid(vehicle(h))
        and vise.native.call("PED::IS_PED_ON_FOOT","h->b",h)==true
end
local function contact(h)
    return vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",h,rig.h)==true
end
local function place(p)
    vise.native.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",rig.ped,p.x,p.y,p.z,false,false,false,0.0)
end
-- Recovery never boards, targets a different character, or blindly moves a vehicle.
local function returnClear()
    if player()~=rig.ped then return false,"player identity changed" end
    local inside=inVehicle(rig.ped)
    if inside~=false then return false,"inVehicle="..tostring(inside) end
    local used=vehicle(rig.ped)
    if vise.native.handle_valid(used) then return false,"vehicle use handle still valid" end
    if trial and trial.handoff then
        if used~=ZERO then return false,"vehicle use not confirmed zero" end
        local boarding=vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",rig.ped)
        if boarding~=false then return false,"boarding="..tostring(boarding) end
        if exists(rig.h) and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)~=ZERO then return false,"driver seat not confirmed empty" end
    end
    if not exists(rig.h) then return true end
    local c=position(rig.h)
    local d=vec(vise.native.call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",rig.h))
    if not c or not d or d.x*d.x+d.y*d.y<0.90 then return false,"RV transform unavailable" end
    local dx,dy=base.p.x-c.x,base.p.y-c.y
    if math.abs(dx*d.y-dy*d.x)>P.hull.halfWidth or math.abs(dx*d.x+dy*d.y)>P.hull.halfLength then return true end
    return false,"old return point overlaps vehicle"
end
-- Only discard bookkeeping. Never reposition, task-clear, or operate a door.
-- For an explicit reset, geometry and grounding can supersede stale seat flags.
local function outsideReset(explicit)
    if not trial or not trial.handoff or motion or not rig or player()~=rig.ped then return false end
    local h=rig.ped
    local f=frame(rig.h,h)
    local p=position(h)
    if not f or not p or air(h) or falling(h) or speed(h)>0.15
        or vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",h,rig.h)~=false then return false end
    local dx,dy=p.x-f.p.x,p.y-f.p.y
    local r,l,z=dx*f.y-dy*f.x,dx*f.x+dy*f.y,p.z-f.p.z
    if z<P.hull.resetLow or z>P.hull.resetHigh or (math.abs(r)<P.entry.clearance and math.abs(l)<P.hull.halfLength) then return false end
    if not explicit and (not onFoot(h) or vehicle(h)~=ZERO
        or vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h)~=false) then return false end
    log(string.format("SESSION RESET confirmed exterior R=%+.2f F=%+.2f Z=%+.2f explicit=%s; no placement",r,l,z,tostring(explicit)))
    outside()
    show("Cabin session reset","No player or vehicle movement. / to begin a new entry.")
    return true
end
local function restore(reason)
    if not trial then return end
    if trial.seatOrigin then
        local retry=reason=="lost footing" and not motion and not watch and rig
            and {rv=rig.h,ped=rig.ped,ref=rig.p,expires=vise.time.clock()+45}
        log("Seat-origin session ended: "..reason.."; no emergency placement")
        outside()
        if retry then
            cabinLink=retry
            return show("Cabin controls paused","Stand still in the aisle to resume.")
        end
        return show("Cabin session released","No movement forced. Use native controls or reload a safe save.")
    end
    if reason~="requested exit" and outsideReset(false) then return end
    if reason~="requested exit" then abandon(reason) end
    clearPrompt()
    local t=trial
    phase="pending"
    t.retryAt=vise.time.clock()+0.5
    if not t.reason then
        t.reason=reason
        log(string.format("Return: %s | stableContact=%s walkingSamples=%d walkingSpan=%.2f m",reason,tostring(t.support),t.walks,t.span))
    end
    t.tries=t.tries+1
    local clear,why=returnClear()
    if not clear then
        if t.tries==1 or t.tries==4 then
            log("RETURN GUARD "..tostring(why))
            show("Return blocked. End retries.","If already on ground clear of RV, Ctrl+End resets the session.")
        end
        return
    end
    place(base.p)
    phase="verify"
    deadline=vise.time.clock()+0.4
    vise.native.call("ENTITY::SET_ENTITY_HEADING","h,f32->",rig.ped,base.heading)
    log("Restoring recorded outside point, attempt "..t.tries)
end
local function verify()
    local h=player()
    local p=h==rig.ped and position(h)
    if p and dist(p,base.p)<0.45 and onFoot(h) and not falling(h) and not air(h) then
        log("Return verified "..describe(p))
        if motion and motion.stage=="return" then
            trial=nil
            phase="outside"
            motion.stage,motion.since,motion.spot="clear-out",vise.time.clock(),p
            return show("Return verified","Stand still and clear while the door closes.")
        end
        outside()
        return show("Outside the "..P.name,"Return position confirmed.")
    end
    if trial.tries<4 then return restore("verify retry") end
    phase="pending"
    show("Return not confirmed. End retries.","Check player state and clear the original exit area.")
end
local function readyPed(ped)
    return onFoot(ped) and free(ped) and not air(ped) and not falling(ped)
        and vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)==false
        and vise.native.call("CAMERA::IS_SCREEN_FADED_IN","->b")==true
end
local function nearSide(q,profile)
    local e=(profile or P).entry
    return (profile or P).features.side and Fleet.inside(q,e.side) and math.abs(q.z-e.anchor.z)<=e.heightTolerance
end
-- Only the calibrated side-door approach is a cabin-entry area. Elsewhere
-- the native vehicle interaction remains untouched.
-- Door closure only, never used to arm boarding. A player standing an extra
-- step back is farther from the swing of the side panel, not closer.
local function exteriorCloseSide(q)
    return q.x>=P.entry.clearance and q.x<=P.entry.maxClear and math.abs(q.y-P.entry.anchor.y)<=P.entry.closeSpan
        and math.abs(q.z-P.entry.anchor.z)<=P.entry.heightTolerance
end
local function contextSide(q)
    return nearSide(q) and Fleet.inside(q,P.entry.prompt)
        and dist(q,P.entry.anchor)<=P.entry.radius
end
local function brakeConfirmed(h)
    local ok,value,err=pcall(vise.native.call,"VEHICLE::_IS_VEHICLE_HANDBRAKE_ON","h->b",h)
    return ok and not err and value==true
end
local function discover(ped,p)
    local best,range
    local seen={}
    local function consider(h)
        if not vise.native.handle_valid(h) or seen[h] then return end
        seen[h]=true
        local f=frame(h,ped,nil,true)
        if not f then return end
        local dx,dy=p.x-f.p.x,p.y-f.p.y
        local q=vec(dx*f.y-dy*f.x,dx*f.x+dy*f.y,p.z-f.p.z)
        if not nearSide(q,f.profile) then return end
        local point=custom==h and customPoint or f.profile.entry.anchor
        local score=dist(q,point or f.profile.entry.anchor)
        if not range or score<range then best,range=f,score end
    end
    consider(lastRV)
    local ok,h=pcall(vise.native.call,"PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
    if ok then consider(h) end
    Fleet.nearby(p,consider)
    return best
end
local function locked()
    local state=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",rig.h)
    return state~=1,state
end
-- Slash starts observation only. Use only the six documented script IDs. The
-- count is a consistency check, never a highest ID or a reason to try more.
local function watchLog(now,msg)
    log(string.format("Door t=%.2f %s",now-watch.start,msg))
end
local function stopWatch(now,reason)
    local ids={}
    for _,d in ipairs(watch.doors) do
        if d.value then
            watchLog(now,string.format("id=%d min=%.3f max=%.3f last=%.3f",d.id,d.lo,d.hi,d.value))
            if d.hi-d.lo>=0.05 then ids[#ids+1]=tostring(d.id) end
        end
    end
    local moved=#ids>0 and table.concat(ids,",") or "none"
    watchLog(now,"stop "..reason.." | frames="..watch.frames.." | changed IDs="..moved)
    watch=nil
    outside()
    show("Boarding trace ended  |  "..reason,"Changed IDs: "..moved.."   Check [RH6] in vise.log")
end
local CLOSED_EPSILON=0.001
local function openSidePanel(h,profile)
    if not profile or not profile.features.side then return false end
    local ok,a=pcall(vise.native.call,"VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,profile.doors.side)
    return ok and finite(a) and a>=.95 and a<=1.02
end
local function bit(v)
    if v==true then return "1" end
    if v==false then return "0" end
    return "?"
end
local function raw(n)
    return finite(n) and math.abs(n)<10000 and string.format("%.4f",n) or "?"
end
local function seat(n)
    return finite(n) and n%1==0 and n>=-2 and n<=14 and tostring(n) or "?"
end
local function hexHandle(h)
    if not vise.native.handle_valid(h) then return nil end
    local tag=""
    for i=1,16 do tag=tag..string.format("%02X",string.byte(h,i)) end
    return tag
end
-- The trace alone is passive. Only Home during that trace arms one attempt.
-- A normal boarding sequence must independently pass through every gate.
local function safeLayout(w,arming)
    if w.count~=P.doors.count or #w.doors~=P.doors.count then return false end
    for i,id in ipairs(P.doors.panels) do
        if w.doors[i].id~=id then return false end
    end
    if vise.native.call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",w.h)~=P.doors.count then return false end
    for _,d in ipairs(w.doors) do
        if d.value>CLOSED_EPSILON or vise.native.call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",w.h,d.id)~=true
            or vise.native.call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",w.h,d.id)~=false then return false end
    end
    local n=vise.native.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",w.h)
    if not finite(n) or n<0 or n>15 or n%1~=0 then return false end
    -- During entry the driver seat may be reserved. The occupant handle is
    -- independently required to be all-zero before any intervention.
    for i=arming and -1 or 0,n-1 do
        if vise.native.call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",w.h,i)~=true then return false end
    end
    return true
end
local function beginVisit(w,now,accepted)
    watch=nil
    base=w.base
    trial={when=now,nextLog=now,tries=0,walks=0,span=0,support=accepted,lastTick=now,
        handoff=true,direct=relative(base.p).x<P.entry.clearance}
    phase="inside"
    suppressUntil=now+0.65
    if not accepted then return restore("explicit handoff End") end
    log("Handoff adopted stable cabin without placement. directExit="..tostring(trial.direct))
    show("Standing inside the "..P.name,trial.direct and "End returns directly. Door swing is too close." or (CONTEXT_ENTRY and "Use Exit cabin at the side door. Walk out after it opens." or "U to exit. End returns directly."))
end
local function handoff(w,now,s)
    local q=s.q
    local unseated=s.riding==false and s.using==ZERO and s.driver==ZERO
    local safe=s.air==false and s.fall==false and s.climb==false and s.jump==false
        and s.vault==false and not falling(w.ped) and free(w.ped)
    if not w.base then
        local hdg=vise.native.call("ENTITY::GET_ENTITY_HEADING","h->f32",w.ped)
        if not unseated or not safe or not finite(hdg) or s.board~=false or s.on~=true or s.walk~=false
            or not readyPed(w.ped) or speed(w.ped)>0.08 or not nearSide(q) or dist(q,P.entry.anchor)>P.entry.radius
            or q.x<P.entry.watchMin or not safeLayout(w,true) or now-w.start>13 then
            return stopWatch(now,"not ready to arm")
        end
        if w.auto and (not contextSide(q) or not brakeConfirmed(w.h)) then return stopWatch(now,"context not ready") end
        w.base={p=s.p,heading=hdg}
        w.arm=nil
        log((w.auto and "Context cabin ready " or "Handoff armed for one normal F entry ")..describe(s.p))
        return true
    end
    if not unseated then
        log("Handoff: vehicle assignment or unknown status, no intervention. Use F normally.")
        return stopWatch(now,"use F if seated")
    end
    if w.fired then
        local freePed=s.board==false and s.on==true and safe and readyPed(w.ped)
        local nearby=Fleet.inside(q,P.entry.nearby)
        if w.recover then
            w.recover=false
            if freePed and nearby then
                log("Handoff: explicit End from "..describe(s.p))
                return beginVisit(w,now,false)
            end
            note("No safe recovery yet. If seated, exit normally with F.")
        end
        local settled=freePed and s.touch==true and s.walk==false and speed(w.ped)<=0.08
            and Fleet.inside(q,P.entry.settled)
            and w.side.value<=CLOSED_EPSILON and w.othersClosed
        if not settled or s.dt>0.12 then w.pause=nil
        elseif not w.pause or dist(s.p,w.pause.p)>0.055 then w.pause={p=s.p,t=now}
        elseif now-w.pause.t>=0.85 and now-w.fired<=5 then
            if not safeLayout(w,true) then return true end
            log("Handoff stable contact "..describe(s.p))
            return beginVisit(w,now,true)
        end
        return true
    end
    if not safe or s.dt>0.12 or s.dt<=0 or not w.othersClosed then
        return stopWatch(now,"unsafe or stale sample")
    end
    local d=w.side.value
    if s.board==false and not w.began then
        if s.on~=true or dist(s.p,w.base.p)>0.12 or d>CLOSED_EPSILON then return stopWatch(now,"start changed") end
        return true
    end
    if s.board~=true or s.on~=false or s.attempt~="-1" or s.current~="?" then
        return stopWatch(now,"boarding state changed")
    end
    if w.auto and not w.began and (not contextSide(q) or dist(s.p,w.base.p)>0.30) then
        return stopWatch(now,"boarding began outside context")
    end
    w.began=w.began or now
    if now-w.began>6 or q.y>P.entry.capture[4] or (w.targetSeen and s.target~="1") then return stopWatch(now,"window missed") end
    if s.target~="1" then return true end
    w.targetSeen=true
    if not w.openAt and d>=0.95 and q.x>=P.entry.openX and q.z<=P.entry.openZ then
        w.openAt=now
        log("Handoff: door open and approach observed")
    elseif w.openAt and not w.stepAt and d>=0.65 and q.x>=P.entry.step[1] and q.x<=P.entry.step[2]
        and q.z>=P.entry.step[3] and q.z<=P.entry.step[4] then
        w.stepAt=now
        log("Handoff: threshold ascent "..describe(s.p))
    elseif w.stepAt and not w.riseAt and q.x>=P.entry.rise[1] and q.x<=P.entry.rise[2]
        and q.z>=P.entry.rise[3] and q.z<=P.entry.rise[4] then
        w.riseAt=now
        log("Handoff: elevated approach "..describe(s.p))
    end
    local window=w.riseAt and now-w.riseAt<=1.6 and now-w.openAt<=3.5 and d<=CLOSED_EPSILON
        and Fleet.inside(q,P.entry.capture)
    if not window then w.previousF=nil return true end
    local forward=w.previousF and q.y>w.previousF and q.y-w.previousF<0.22
    w.previousF=q.y
    if not forward or q.y<P.entry.forwardY then return true end
    if not safeLayout(w,false) then return stopWatch(now,"last check failed: layout") end
    local still,reason=stable()
    if not still then
        watchLog(now,"HANDOFF GUARD "..tostring(reason))
        return stopWatch(now,"last check failed")
    end
    if locked() or vehicle(w.ped)~=ZERO or inVehicle(w.ped)~=false
        or vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",w.h,-1)~=ZERO
        or vise.native.call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",w.ped,false)~=w.h
        or vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",w.ped)~=true
        or vise.native.call("PED::GET_SEAT_PED_IS_TRYING_TO_ENTER","h->i32",w.ped)~=-1
        or vise.time.clock()-now>0.12 then return stopWatch(now,"last check failed") end
    w.fired=now
    log("Handoff ONE immediate clear request "..describe(s.p))
    -- VISE 1.0.2.1 exact four-cell ABI and shipped npc_director immediate branch.
    local ok,result,err=pcall(vise.native.call,"TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",w.ped,false,false)
    if not ok or result==false or err then log("Handoff request error. No second attempt.") end
    return true
end
local function traceSample(w,now,p,using,riding)
    local ped=w.ped
    local board=vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",ped)
    local target,attempt,current="-","-","-"
    if board==true then
        -- The bool has no documented semantics. Report this false-flag query
        -- as raw evidence only and never follow a different vehicle.
        local entering=vise.native.call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",ped,false)
        if vise.native.handle_valid(entering) and entering~=w.h then return stopWatch(now,"different entry target") end
        target=entering==w.h and "1" or "?"
        attempt=seat(vise.native.call("PED::GET_SEAT_PED_IS_TRYING_TO_ENTER","h->i32",ped))
    end
    local driver=vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",w.h,-1)
    local assigned=driver==ped and "1" or (type(driver)=="string" and #driver==16 and "0" or "?")
    if using==w.h or assigned=="1" or board==true then
        current=seat(vise.native.call("PED::GET_SEAT_PED_IS_USING","h->i32",ped))
    end
    local on=vise.native.call("PED::IS_PED_ON_FOOT","h->b",ped)
    local touch=vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",ped,w.h)
    local climb=vise.native.call("PED::IS_PED_CLIMBING","h->b",ped)
    local vault=vise.native.call("PED::IS_PED_VAULTING","h->b",ped)
    local jump=vise.native.call("PED::IS_PED_JUMPING","h->b",ped)
    local walk=vise.native.call("TASK::IS_PED_WALKING","h->b",ped)
    local airborne=vise.native.call("ENTITY::IS_ENTITY_IN_AIR","h->b",ped)
    local fall=vise.native.call("PED::IS_PED_FALLING","h->b",ped)
    local a2,a5="-","-"
    for _,d in ipairs(w.doors) do
        if d.id==P.doors.side then a2=raw(d.value) elseif d.id==P.doors.rear then a5=raw(d.value) end
    end
    local q=relative(p)
    local hdg=raw(vise.native.call("ENTITY::GET_ENTITY_HEADING","h->f32",ped))
    local rv=raw(vise.native.call("ENTITY::GET_ENTITY_HEADING","h->f32",w.h))
    local dt=w.lastAt and now-w.lastAt or 0
    local snapshot=string.format("t=%.4f R=%+.4f F=%+.4f Z=%+.4f",now-w.start,q.x,q.y,q.z)
    local flags=string.format("foot=%s board=%s target=%s try=%s in=%s use=%s seat=%s driver=%s",
        bit(on),bit(board),target,attempt,bit(riding),type(using)=="string" and bit(using==w.h) or "?",current,assigned)
    if flags~=w.flags then
        log("Board change "..snapshot.." "..flags)
        if w.previous then log("Board prior "..w.previous.." "..w.flags) end
    end
    local activity=string.format(" touch=%s walk=%s climb=%s vault=%s jump=%s air=%s fall=%s",
        bit(touch),bit(walk),bit(climb),bit(vault),bit(jump),bit(airborne),bit(fall))
    if not w.auto or w.frames==0 or board==true or w.began or w.fired or flags~=w.flags then
    log(string.format("Board #%d %s dt=%.4f H=%s RV=%s D2=%s D5=%s %s%s",
        w.frames+1,snapshot,dt,hdg,rv,a2,a5,flags,activity))
    end
    w.flags,w.previous,w.lastAt=flags,snapshot,now
    if w.arm or w.base then
        return handoff(w,now,{q=q,p=p,dt=dt,using=using,riding=riding,driver=driver,air=airborne,fall=fall,
            climb=climb,vault=vault,jump=jump,touch=touch,on=on,board=board,walk=walk,target=target,
            attempt=attempt,current=current})
    end
    return true
end
local function watchFrame(now)
    local w=watch
    if w.fired and now-w.fired>=20 then
        stopWatch(now,"recovery window expired")
        return show("Recovery window expired","F if seated. If stuck, reload a known safe save.")
    end
    if not w.fired and ((not w.auto and now-w.start>=22) or (w.auto and w.began and now-w.began>=12)
        or (w.auto and not w.base and now-w.start>=22)) then return stopWatch(now,"timeout") end
    if now<w.nextAt then return end
    w.nextAt=now+0.018
    local reject,waitForRest
    if not rig or rig.h~=w.h or rig.ped~=w.ped then
        reject="session identity mismatch"
    else
        local ok,reason,kind=stable()
        -- This exception is only for watching an already confirmed native
        -- climb. Never apply it to arming, placement, exit, or task clear.
        if not ok and kind=="speed" and w.base and w.began and w.targetSeen and not w.fired
            and vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",w.ped)==true
            and vise.native.call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",w.ped,false)==w.h
            and vise.native.call("PED::GET_SEAT_PED_IS_TRYING_TO_ENTER","h->i32",w.ped)==-1
            and inVehicle(w.ped)==false and vehicle(w.ped)==ZERO
            and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",w.h,-1)==ZERO then
            w.rockSince=w.rockSince or now
            if now-w.rockSince<=0.75 then
                local within,why=stable(0.20)
                if within then
                    if not w.rockLogged then watchLog(now,"TRACE ONLY brief motion "..reason);w.rockLogged=true end
                    ok=true
                else
                    reason=why
                end
            else
                reason="RV motion persisted > 0.75 seconds: "..reason
            end
        elseif not ok and kind=="speed" and w.fired and now-w.fired<=5
            and inVehicle(w.ped)==false and vehicle(w.ped)==ZERO
            and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",w.h,-1)==ZERO then
            -- Immediate clear already happened once. Permit only a bounded
            -- no-action wait; never accept standing or recover while moving.
            w.restSince=w.restSince or now
            if now-w.restSince<=0.75 then
                local within,why=stable(0.20)
                if within then
                    if not w.restLogged then
                        watchLog(now,"POST HANDOFF waiting for stationary RV: "..reason)
                        w.restLogged=true
                    end
                    ok,waitForRest=true,true
                else
                    reason=why
                end
            else
                reason="post-handoff motion persisted > 0.75 seconds: "..reason
            end
        elseif ok then
            if w.rockLogged then watchLog(now,"TRACE ONLY speed returned to stationary") end
            if w.restLogged then watchLog(now,"POST HANDOFF RV stationary; verifying footing") end
            w.rockSince,w.rockLogged,w.restSince,w.restLogged=nil,nil,nil,nil
        end
        if not ok then reject=reason or "unknown rig state"
        else
            local bad,state=locked()
            if bad then reject="RV lock status="..tostring(state).." (expected 1)" end
        end
    end
    if reject then
        watchLog(now,"GUARD "..reject)
        return stopWatch(now,"vehicle or player changed")
    end
    if waitForRest then
        w.pause=nil
        w.lastAt=nil
        title,detail,expires="Handoff attempted | waiting for RV to settle","Stay still. End recovery waits for stationary RV.",now+0.4
        return
    end
    local p=position(w.ped)
    if not p or dist(p,rig.p)>P.hull.boardingRange then return stopWatch(now,"out of range") end
    local using=vehicle(w.ped)
    if vise.native.handle_valid(using) and using~=w.h then return stopWatch(now,"other vehicle") end
    if w.auto and w.base and not w.began and not w.fired and not brakeConfirmed(w.h) then
        return stopWatch(now,"parking brake not confirmed")
    end
    local riding=inVehicle(w.ped)
    local state=riding==true and using==w.h and "in vehicle"
        or (riding==false and not vise.native.handle_valid(using) and "outside" or "transition")
    if state~=w.state then
        watchLog(now,state.." "..describe(p))
        w.state=state
    end
    if w.frames==0 then
        local n,err=vise.native.call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",w.h)
        if err or not finite(n) or n%1~=0 or n<0 or n>12 then return stopWatch(now,"invalid count") end
        watchLog(now,"count="..n)
        w.count=n
        if n==0 then return stopWatch(now,"zero doors") end
        for id=0,5 do
            local present,problem=vise.native.call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",w.h,id)
            if problem or type(present)~="boolean" then return stopWatch(now,"bad presence ID "..id) end
            watchLog(now,"id="..id.." present="..tostring(present))
            if present then
                local panel={id=id,lo=1,hi=0}
                w.doors[#w.doors+1]=panel
                if id==P.doors.side then w.side=panel end
            end
        end
        if #w.doors==0 then return stopWatch(now,"no IDs present") end
        if #w.doors>n then return stopWatch(now,"inconsistent count") end
    end
    w.othersClosed=true
    for _,d in ipairs(w.doors) do
        local ratio,err=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",w.h,d.id)
        if err or not finite(ratio) or ratio<0 or ratio>1 then return stopWatch(now,"bad angle ID "..d.id) end
        if d.id~=P.doors.side and ratio>CLOSED_EPSILON then w.othersClosed=false end
        d.value=ratio
        d.lo,d.hi=math.min(d.lo,ratio),math.max(d.hi,ratio)
        if not d.logged or math.abs(ratio-d.logged)>=0.05
            or (ratio~=d.logged and (ratio==0 or ratio==1)) then
            watchLog(now,string.format("id=%d ratio=%.3f %s",d.id,ratio,state))
            d.logged=ratio
        end
    end
    if not traceSample(w,now,p,using,riding) then return end
    w.frames=w.frames+1
    title=string.format("Boarding trace  |  %ds remaining  |  %d samples",math.ceil(22-(now-w.start)),w.frames)
    detail,expires="Home arms immediate clear. Crash risk. F alone traces.",now+0.4
    if w.fired then
        title=string.format("Handoff attempted  |  %ds",math.ceil(20-(now-w.fired)))
        detail="Stay still. F if seated. End if stuck on foot inside."
    elseif w.base and w.auto then
        title=w.began and P.name.."  |  Entering cabin" or P.name.."  |  Enter cabin"
        detail=w.began and "Let the climb finish. Stay still." or "Use vehicle entry (Triangle / Y / F). Step away to drive normally."
    elseif w.base then
        title="Handoff armed  |  immediate clear  |  one attempt"
        detail=w.began and "Let the climb play. Stay still. End cancels." or "Press F normally. End cancels. Task clear may fail."
    end
end
local function sampleWatch(now)
    local ok,err=pcall(watchFrame,now)
    if not ok and watch then
        watchLog(now,"read failed "..tostring(err))
        stopWatch(now,"read failed")
    end
end
local function startWatch(now,automatic)
    if not clearPrompt() then return note("Cannot release entry prompt. Retry after it closes.") end
    surveyUntil=0
    local h=rig.h
    local tag,pedTag=hexHandle(h),hexHandle(rig.ped)
    if not tag or not pedTag then return note("Trace requires both handles.") end
    watch={h=h,ped=rig.ped,start=now,nextAt=now,doors={},frames=0,auto=automatic,arm=automatic}
    watchLog(now,"start model="..P.model.." handle="..tag.." ped="..pedTag.." build=0.7.7")
    sampleWatch(now)
end
-- The 1.0.2.1 name profile resolves both names. Signatures inferred by matching
-- raw hashes to separate native metadata, not annotated by the bundled ABI audit.
-- Use only one explicit probe per session/handle, including on failed reads.
local function storageSurvey()
    local h=rig.h
    if storageResults[h] then return note("Cached: "..storageResults[h]) end
    storageResults[h]="Storage survey unavailable"
    local ok,can,err=pcall(function()
        return vise.native.call("INVENTORY::_INVENTORY_CAN_VEHICLE_HAVE_INVENTORY","h->b",h)
    end)
    if ok and not err and type(can)=="boolean" then
        storageResults[h]="Storage capability="..tostring(can)
        if can then
            local got,id,problem=pcall(function()
                return vise.native.call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE","h->i32",h)
            end)
            local valid=got and not problem and finite(id) and id%1==0 and id>=-2147483648 and id<=2147483647
            local raw=valid and tostring(id) or "unavailable"
            storageResults[h]="Storage capability=true | raw ID="..raw
            if not valid or id<=0 then storageResults[h]=storageResults[h].." (inconclusive)" end
        end
    end
    note(storageResults[h])
end
local function wardrobeCount()
    local ok,n,err=pcall(function() return vise.wardrobe.count() end)
    if not ok or err or not finite(n) or n<0 or n%1~=0 then return note("Clothing count unavailable") end
    note("Local wardrobe clothing items="..tostring(n))
end
local function cabinetSurvey(t,p,q,now,still,request)
    -- Restrict markers to the observed 0.4.0 walk envelope, rounded to 1 cm.
    if not still or not Fleet.inside(q,P.cabin.survey) then
        t.markAt=nil
        if request then note("Survey skipped. Stand still in the tested aisle.") end
        return
    end
    if not t.markAt or dist(p,t.markAt.p)>0.055 then t.markAt={p=p,at=now} end
    if not request then return end
    if now-t.markAt.at<0.8 then return note("Stand still for one second, then try again.") end
    if request=="status" then return wardrobeCount() end
    local marks=landmarks[rig.h] or {}
    local other=marks[request=="wardrobe" and "storage" or "wardrobe"]
    if other and dist(q,other)<0.35 then
        return note("Too close to other mark. Choose a distinct access spot.")
    end
    marks[request]=q
    landmarks[rig.h]=marks
    note("Marked "..request.."  "..describe(p))
    log(string.format("Survey %s R=%+.5f F=%+.5f localZ=%+.5f",request,q.x,q.y,q.z))
end
-- The only actuator is panel 2. Panel 5 is a read-only interlock.
local function doorCheck(m,inside,observationSpeedLimit)
    if not rig or m.h~=rig.h or m.ped~=rig.ped then return nil,"session identity changed" end
    local still,reason,kind=stable(observationSpeedLimit)
    if not still then return nil,reason,kind end
    local bad,state=locked()
    if bad then return nil,"RV locked or unknown: "..tostring(state) end
    local h=m.ped
    local p=position(h)
    if not p or not readyPed(h) or speed(h)>0.08
        or vise.native.call("TASK::IS_PED_WALKING","h->b",h)~=false then
        return nil,"stand still on foot"
    end
    local q=relative(p)
    if inside then
        if not trial or not trial.support or not contact(h) or not Fleet.inside(q,P.cabin.doorSafe) then
            return nil,"stand in center aisle"
        end
    elseif not ((m.manualExit and m.autoClose and exteriorCloseSide(q)) or (nearSide(q) and q.x>=P.entry.clearance and dist(q,P.entry.anchor)<=P.entry.radius)) or dist(p,base.p)>0.16 then
        return nil,"stand back at steps, stand clear"
    end
    if m.manualExit and not inside and vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",h,m.h)~=false then
        return nil,"stand clear of the body"
    end
    if m.spot and dist(p,m.spot)>0.12 then return nil,"player moved" end
    if not returnClear() then return nil,"return area blocked" end
    local n,why=vise.native.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",m.h)
    if why or not finite(n) or n%1~=0 or n<0 or n>15 then return nil,"invalid seat count" end
    for i=-1,n-1 do
        local empty,err=vise.native.call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",m.h,i)
        if err or empty~=true then return nil,"occupied or unknown seat" end
    end
    local count,problem=vise.native.call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",m.h)
    if problem or count~=P.doors.count then return nil,"different door layout" end
    local angle
    for _,id in ipairs(P.doors.panels) do
        local present,err=vise.native.call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",m.h,id)
        if err or present~=true then return nil,"missing panel" end
        local damaged,bad=vise.native.call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",m.h,id)
        if bad or damaged~=false then return nil,"damaged or unknown panel" end
        local ratio,errAngle=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",m.h,id)
        if errAngle or not finite(ratio) or ratio<0 or ratio>1 then return nil,"bad angle" end
        if id~=P.doors.side and ratio>CLOSED_EPSILON then return nil,"other panel open" end
        if id==P.doors.side then angle=ratio end
    end
    return angle
end
local function cancelDoor(why)
    if motion and motion.manualExit and trial then
        motion.halt=why
        log("StepDown open cancelled: "..why..". Recovery only. Check the door.")
        return show("Check door. Do not drive.","End returns directly from inside. "..why)
    end
    abandon(why)
    if not trial then
        outside()
        show("Door stopped","Check the vehicle before trying again.")
    end
    note("Door stopped: "..why..(trial and ". End returns directly." or "."))
end
local function openDoor(now,inside,p,manualExit,autoClose)
    local m={h=rig.h,ped=rig.ped,spot=p,since=now,stage=inside and "open-out" or "open-in",manualExit=manualExit,autoClose=autoClose}
    local ratio,why=doorCheck(m,inside)
    if not ratio or ratio>CLOSED_EPSILON then
        return note("Wait: "..(why or "door already open")..(inside and ". End returns directly." or "."))
    end
    if not clearPrompt() then return note("Wait for prompt release.") end
    surveyUntil=0
    motion=m
    log(string.format("Door ID 2 %s OPEN ratio=%.9f %s",m.stage,ratio,describe(p)))
    local result,err=vise.native.call("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",m.h,P.doors.side,false,false)
    if err or result==false then return cancelDoor("open failed") end
    show("Opening side door","Stand still. End cancels or returns directly.")
end
local function enter(now)
    local h=rig.ped
    if not stable() or not readyPed(h) or locked() or speed(h)>0.15 then return end
    local p=position(h)
    if not p or not nearSide(relative(p)) or dist(relative(p),anchor)>P.entry.radius then return end
    local heading=vise.native.call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
    if not finite(heading) then return end
    base={p=p,heading=heading}
    if not returnClear() then return show("Entry skipped","Move clear of the vehicle and try again.") end
    openDoor(now,false,p)
end
local function land(now)
    local target=landing(rig)
    suppressUntil=now+1.35
    surveyUntil=0
    log("Exterior "..describe(base.p).." / destination "..describe(target))
    trial={when=now,nextLog=now,tries=0,walks=0,span=0,support=false,lastTick=now}
    phase="inside"
    place(target)
    show(P.name.."  |  checking footing","Stand still. End returns to the outside point.")
end
local function animate(now)
    local m=motion
    if m.nextAt and now<m.nextAt then return end
    m.nextAt=now+0.05
    local age=now-m.since
    if age>3 then return cancelDoor("timeout "..m.stage) end
    local angle,why,kind=doorCheck(m,phase=="inside")
    -- The manual door command has already been sent. A short speed spike
    -- must not abort its verification, but no new command or transition
    -- can occur until the original stationary threshold is satisfied.
    if not angle and kind=="speed" and m.manualExit and (m.stage=="open-out" or m.stage=="close-out") then
        m.panelRockSince=m.panelRockSince or now
        if now-m.panelRockSince<=0.75 then
            local observed,reason=doorCheck(m,phase=="inside",0.30)
            if observed then
                if not m.panelRockLogged then
                    log("EXIT PANEL waiting for stationary RV: "..why)
                    m.panelRockLogged=true
                end
                m.full,m.zero=nil,nil
                title,detail,expires="Side door | waiting for RV to settle","Stay still. Wait for the manual descent notice.",now+0.4
                return
            end
            why=reason
        else
            why="exit panel motion persisted > 0.75 seconds: "..why
        end
    elseif angle then
        if m.panelRockLogged then log("EXIT PANEL RV stationary; verifying door angle") end
        m.panelRockSince,m.panelRockLogged=nil,nil
    end
    if not angle then
        log("EXIT PANEL GUARD "..tostring(why))
        return cancelDoor(why)
    end
    if m.stage=="open-in" or m.stage=="open-out" then
        if angle<0.98 then m.full=nil return end
        if not m.full then m.full=now return end
        if now-m.full<0.10 then return end
        log(string.format("Door ID 2 %s open verified t=%.2f ratio=%.4f",m.stage,age,angle))
        m.spot,m.since,m.nextAt=nil,now,nil
        if m.stage=="open-in" then
            m.stage="land"
            return land(now)
        end
        if m.manualExit then
            m.stage,m.nextLog,m.lastAt="walk-out",now,now
            m.last=position(m.ped)
            log("StepDown start: user controls movement, no placement")
            return show(m.autoClose and "Side door open  |  Walk out" or "Manual descent  |  25 seconds",m.autoClose and "Use ordinary movement. Stop one step clear outside." or "Walk slightly aft, then right through the steps.")
        end
        m.stage="return"
        return restore("requested exit")
    end
    if m.stage=="land" or m.stage=="clear-out" then
        if m.stage=="clear-out" and age<0.35 then return end
        if angle<0.98 and angle>CLOSED_EPSILON then return cancelDoor("unexpected panel motion") end
        m.stage,m.since,m.spot=m.stage=="land" and "close-in" or "close-out",now,position(m.ped)
        if not m.spot then return cancelDoor("unknown player position") end
        if angle>CLOSED_EPSILON then
            log(string.format("Door ID 2 %s SHUT ratio=%.4f %s",m.stage,angle,describe(m.spot)))
            local result,err=vise.native.call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",m.h,P.doors.side,false)
            if err or result==false then return cancelDoor("shut failed") end
        end
        return show("Checking side door closure","Stay still and clear of the door.")
    end
    if angle>CLOSED_EPSILON then m.zero=nil return end
    m.zero=m.zero or now
    if now-m.zero<0.35 then return end
    log(string.format("Door ID 2 %s CLOSED verified t=%.2f ratio=%.9f",m.stage,age,angle))
    motion=nil
    if trial then
        suppressUntil=now+0.35
        return show("Inside the "..P.name,"Door closed. Wait for Exit cabin before moving.")
    end
    outside()
    show("Outside the "..P.name,m.pathUnverified and "Exterior clearance and closure confirmed. Descent path unverified." or (m.manualExit and "Manual crossing and closure confirmed." or "Return and closure confirmed."))
end
-- A separate state keeps the usual assisted return bounds from firing on
-- the stairwell. The recorded driver path constrains observation only.
local function stopDescent(why)
    log("StepDown stopped: "..why..". No door command. Check door before driving.")
    outside()
    show("Manual exit stopped","Check the door before driving. "..why)
end
local function haltDescent(m,why)
    if not m.halt then
        m.halt=why
        log("StepDown inconclusive: "..why..". Recovery only. Check the door.")
    end
    title,detail,expires="Check door. Do not drive.","End: return from inside or finish outside. "..m.halt,vise.time.clock()+1
end
-- This does NOT verify a stair animation or re-enable a failed descent.
-- It independently confirms the player is safely clear on the ground, so an
-- already-open panel can be closed without coordinating the native boarding task.
local function recoverExteriorClosure(m,now,p,q)
    if not m.autoClose or m.stage~="walk-out" or m.recoveryBlocked or now-m.since>=25 then return false end
    if m.halt~="outside observed path" and m.halt~="airborne or unstable" and m.halt~="threshold descent did not settle" then return false end
    if not stable() or locked() or not brakeConfirmed(m.h) then
        m.recoveryBlocked=true
        m.recoveryPause=nil
        log("Exterior closure recovery cancelled: RV movement, lock or brake state")
        return false
    end
    local v=vec(vise.native.call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",m.ped,-1))
    local clear=exteriorCloseSide(q)
        and math.abs(q.z-relative(base.p).z)<=0.18 and readyPed(m.ped)
        and inVehicle(m.ped)==false and vehicle(m.ped)==ZERO
        and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",m.h,-1)==ZERO
        and vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",m.ped,m.h)==false
        and vise.native.call("TASK::IS_PED_WALKING","h->b",m.ped)==false
        and vise.native.call("PED::IS_PED_JUMPING","h->b",m.ped)==false
        and vise.native.call("PED::IS_PED_CLIMBING","h->b",m.ped)==false
        and vise.native.call("PED::IS_PED_VAULTING","h->b",m.ped)==false
        and speed(m.ped)<=0.08 and v and math.abs(v.z)<=0.08
        and math.sqrt(v.x*v.x+v.y*v.y)<=0.08 and returnClear()
    if not clear then m.recoveryPause=nil
    elseif not m.recoveryPause or dist(p,m.recoveryPause.p)>0.055 then m.recoveryPause={p=p,at=now} end
    title,detail,expires="Side door open | stand safely clear","Descent path unverified. Stop clear beside the RV for closure.",now+0.4
    if not m.recoveryPause or now-m.recoveryPause.at<1 then return true end
    -- New exterior position; discard old return point and cabin trial before
    -- the existing strict doorCheck validates the actual close command.
    log("Exterior clearance recovered after unverified descent; no placement "..describe(p))
    m.pathUnverified=true
    m.halt=nil
    base.p=p
    trial=nil
    phase="outside"
    m.stage,m.spot,m.since,m.nextAt="clear-out",p,now,nil
    show("Outside the "..P.name.." | stand still","Checking clearance before automatic door closure.")
    return true
end
local function descent(now,key,emergency)
    local m=motion
    if not vise.native.available() then return haltDescent(m,"bridge unavailable") end
    if not rig or player()~=m.ped or rig.h~=m.h or inVehicle(m.ped)==true
        or vise.native.handle_valid(vehicle(m.ped)) then return stopDescent("player or vehicle changed") end
    local p=position(m.ped)
    if not p then return haltDescent(m,"position unavailable") end
    if dist(p,rig.p)>P.hull.exitRange then return stopDescent("left vehicle area") end
    local q=relative(p)
    local exterior=q.x>=P.entry.side[1] and math.abs(q.z-P.entry.anchor.z)<P.entry.heightTolerance
    if emergency then
        if exterior then return stopDescent("outside, no reposition") end
        if not Fleet.inside(q,P.exit.manual) or q.x>=P.exit.manual[2]
            or not readyPed(m.ped) or not returnClear() then return haltDescent(m,"wait for safe footing") end
        return restore("explicit StepDown End")
    end
    if m.halt then
        -- Let the bounded recovery observe a player who steps too far from
        -- the original narrow corridor and then stands clear. Do not drop
        -- the open-door session before testing its safe exterior position.
        if recoverExteriorClosure(m,now,p,q) then return end
        if exterior and q.x>P.entry.side[2] then return stopDescent("outside") end
        return haltDescent(m,m.halt)
    end
    if m.stage=="open-out" then return animate(now) end
    local age=now-m.since
    if age>=25 then return haltDescent(m,"test expired") end
    local still,why,kind=stable()
    local settling=false
    if not still and kind=="speed" and onFoot(m.ped) and not air(m.ped) and not falling(m.ped)
        and not locked() and vehicle(m.ped)==ZERO
        and vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",m.ped)==false
        and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",m.h,-1)==ZERO then
        m.walkRockSince=m.walkRockSince or now
        if now-m.walkRockSince<=0.75 then
            local within,reason=stable(0.30)
            if within then
                if not m.walkRockLogged then
                    log("StepDown OBSERVE ONLY brief motion: "..why)
                    m.walkRockLogged=true
                end
                still,settling=true,true
            else why=reason end
        else why="step motion persisted > 0.75 seconds: "..why end
    elseif still then
        if m.walkRockLogged then log("StepDown RV stationary") end
        m.walkRockSince,m.walkRockLogged=nil,nil
    end
    if not still then return haltDescent(m,"state changed: "..tostring(why)) end
    if locked() then return haltDescent(m,"RV locked") end
    local clear,reason=free(m.ped)
    if not clear then return haltDescent(m,"player "..tostring(reason)) end
    local hit=vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",m.ped,m.h)
    local walking=vise.native.call("TASK::IS_PED_WALKING","h->b",m.ped)
    local jumping=vise.native.call("PED::IS_PED_JUMPING","h->b",m.ped)
    local climb=vise.native.call("PED::IS_PED_CLIMBING","h->b",m.ped)
    local vault=vise.native.call("PED::IS_PED_VAULTING","h->b",m.ped)
    local up,fall=air(m.ped),falling(m.ped)
    local v=vec(vise.native.call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",m.ped,-1))
    local a=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",m.h,P.doors.side)
    local dt=now-m.lastAt
    if now>=m.nextLog or up or fall then
        log(string.format("StepDown t=%.3f %s touch=%s walk=%s air=%s fall=%s jump=%s climb=%s vault=%s vz=%s D2=%s",
            age,describe(p),bit(hit),bit(walking),bit(up),bit(fall),bit(jumping),bit(climb),bit(vault),raw(v and v.z),raw(a)))
        m.nextLog=now+0.075
    end
    if dt>0.20 or not m.last or dist(p,m.last)>0.48 then return haltDescent(m,"sample gap") end
    m.last,m.lastAt=p,now
    if not finite(a) or a<0.98 or a>1 then return haltDescent(m,"door angle changed") end
    local dropping=false
    local foot=onFoot(m.ped)
    local boarding=vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",m.ped)
    if up or fall or jumping~=false or climb~=false or vault~=false or not v or math.abs(v.z)>2.7
        or not foot or boarding~=false then
        -- A physical threshold descent can briefly lose the on-foot/contact
        -- flag. Only observe this narrowly bounded natural step-down; never
        -- move the ped, accept standing, or issue a door command during it.
        if m.autoClose and m.turn and m.step and Fleet.inside(q,P.exit.landing)
            and v and v.z>=-2.7 and v.z<=0.10 and jumping==false and climb==false and vault==false
            and boarding==false and inVehicle(m.ped)==false and vehicle(m.ped)==ZERO
            and vise.native.call("PED::IS_PED_RAGDOLL","h->b",m.ped)==false then
            m.dropAt=m.dropAt or now
            if now-m.dropAt>0.8 then return haltDescent(m,"threshold descent did not settle") end
            dropping=true
            if not m.dropLogged then
                log("StepDown OBSERVE ONLY threshold descent "..describe(p))
                m.dropLogged=true
            end
        else
            return haltDescent(m,"airborne or unstable")
        end
    elseif m.dropAt then
        log("StepDown threshold footing recovered "..describe(p))
        m.dropAt,m.dropLogged=nil,nil
    end
    local aisle=Fleet.inside(q,P.exit.aisle)
    local stair=Fleet.inside(q,P.exit.stairs)
    if not aisle and not stair then return haltDescent(m,"outside observed path") end
    if not m.turn and q.x<=P.exit.turnX and math.abs(q.y-P.exit.turnY)<P.exit.turnSpan and q.z>P.exit.turnZ and hit==true then
        m.turn=true
        log("StepDown aisle turn "..describe(p))
    elseif m.turn and not m.step and q.x>=P.exit.step[1] and q.x<=P.exit.step[2] and q.z>P.exit.step[3] and q.z<P.exit.step[4] then
        m.step=true
        log("StepDown upper steps "..describe(p))
    elseif m.step and not m.lower and q.x>P.exit.step[2] and q.x<(m.autoClose and P.entry.clearance or P.exit.lowerX) and q.z<P.exit.lowerZ then
        m.lower=true
        log("StepDown lower steps "..describe(p))
    end
    if walking==true and q.x>P.exit.walkMin and q.x<P.exit.walkMax then m.walk=true end
    local closeSide=m.autoClose and exteriorCloseSide(q) or (q.x>=P.entry.clearance and dist(q,P.entry.anchor)<=P.entry.radius)
    local clear=not settling and not dropping and m.lower and m.walk and exterior and closeSide
        and hit==false and walking==false and speed(m.ped)<=0.08 and math.abs(v.z)<=0.08
        and math.abs(q.z-relative(base.p).z)<=0.18
    if not clear then m.pause=nil
    elseif not m.pause or dist(p,m.pause.p)>0.055 then m.pause={p=p,t=now} end
    local settled=m.pause and now-m.pause.t>=1.0
    if settled and not m.reported then
        m.reported=true
        log("StepDown grounded outside without placement "..describe(p))
    end
    if (key or m.autoClose) and settled then
        -- This is a new, confirmed outside location. Forget the original
        -- recovery target before the close, so no recovery can move the player.
        log((m.autoClose and "StepDown automatic exterior shut " or "StepDown U requested exterior shut ")..describe(p))
        base.p=p
        trial=nil
        phase="outside"
        m.stage,m.spot,m.since,m.nextAt="clear-out",p,now,nil
        return show("Manual exit  |  stand still","Checking clearance. End cancels the pending shut.")
    end
    title=string.format("Manual descent  |  %ds   R%+.2f F%+.2f Z%+.2f",math.ceil(25-age),q.x,q.y,q.z)
    if settled then detail="Outside and clear. U requests door shut. End leaves open."
    elseif exterior then detail=m.autoClose and "Stand clear one step from the door for automatic closure." or "Stand clear outside for 1s. Wait for U or use End."
    else detail="Walk slightly aft, then right down steps. End returns." end
    expires=now+0.4
end
local function doorCall(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then
        log("Door native error: "..tostring(err))
        if motion and (motion.stage=="land" or motion.stage=="return") and trial then
            return restore("transfer error")
        end
        cancelDoor("native error")
    end
end
local function dismiss()
    if readyAt or promptKind or promptId then
        clearPrompt()
        readyAt,lastNear=nil,nil
        expires=0
    end
end
local Moocher={}
local function scan(now,key,calibrate,status,doors)
    if now<nextTick and not key and not calibrate and not status and not doors then return end
    nextTick=now+0.25
    local ped=player()
    if not ped then dismiss() rig=nil return end
    if inVehicle(ped)==true then
        local f=frame(vehicle(ped),ped,nil,true)
        if f then lastRV=f.h end
        dismiss()
        rig=nil
        return
    end
    local p=position(ped)
    if not p or not readyPed(ped) or speed(ped)>0.15 then dismiss() return end
    if not rig or not stable() or dist(p,rig.p)>P.cabinRadius or not nearSide(relative(p)) then
        dismiss()
        rig=discover(ped,p)
        if not rig then
            if key or calibrate then show("No eligible RV","Stand still beside a parked, level RV on the door side.") end
            return
        end
        P=rig.profile
        lastRV=rig.h
        anchor=custom==rig.h and customPoint or P.entry.anchor
        log("Acquired "..P.name.." "..describe(p))
    end
    local q=relative(p)
    if not nearSide(q) then dismiss() return end
    local blocked,state=locked()
    if blocked then
        dismiss()
        if rig.lock~=state or key then
            show("Cabin unavailable  |  lock "..tostring(state),"An unlocked "..P.name.." is required.")
            rig.lock=state
        end
        return
    end
    rig.lock=nil
    if calibrate then
        dismiss()
        custom,customPoint,anchor=rig.h,q,q
        suppressUntil=now+0.8
        show("Side prompt moved for this "..P.name,describe(p))
        return
    end
    if dist(q,anchor)>P.entry.radius then dismiss() return end
    nextTick=now
    if not readyAt or not lastNear or dist(p,lastNear)>0.08 then
        dismiss()
        readyAt,lastNear=now,p
        return
    end
    if now-readyAt<0.4 or now<suppressUntil then return end
    if doors then return startWatch(now) end
    if CONTEXT_ENTRY then
        clearPrompt()
        if status then return storageSurvey() end
        if P.id=="moocher" then
            -- An open side panel still allows a normal walk-in.
            if not openSidePanel(rig.h,P) then Moocher.offer(now,p,q,key) end
            return
        end
        if not contextSide(q) then
            title,detail,expires=P.name.."  |  Normal vehicle entry","For cabin access stand one step back from the side door.",now+0.25
            return
        end
        if not brakeConfirmed(rig.h) then
            title,detail,expires=P.name.."  |  Cabin unavailable","Park on level ground with parking brake engaged.",now+0.25
            return
        end
        -- Leave an open doorway alone. No boarding, control capture or close timer.
        if openSidePanel(rig.h,P) then return end
        if P.features.rear and P.doors.rear and not P.rear.direct then
            local ratio=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",rig.h,P.doors.rear)
            if finite(ratio) and ratio>CLOSED_EPSILON then
                title,detail,expires=P.name.."  |  Trunk open","Close the trunk at the rear before entering the cabin.",now+.35
                return
            end
        end
        return startWatch(now,true)
    end
    title,detail,expires=P.name.."  |  Enter cabin",ACTION.." or prompt: enter   Home: storage   /: trace boarding",now+0.25
    if q.x<P.entry.clearance or dist(q,P.entry.anchor)>P.entry.radius then
        clearPrompt()
        title,detail=P.name.."  |  / traces normal boarding","For assisted entry stand farther back, around the side door."
        if status then storageSurvey() end
        return
    end
    if offer("enter","Enter cabin",anchor,now,key) then return doorCall(enter,now) end
    if status then storageSurvey() end
end
-- An in-place sink task may temporarily drop normal on-foot contact.
-- Only protect the requested wash in this cabin. Preserve hard fall and
-- parked-vehicle checks, and never move the player to complete the wash.
local sinkGuard
vise.events.on("rolling_home.sink.started.v1",function(msg)
    if type(msg)~="table" or phase~="inside" or not rig or not trial or not trial.support
        or watch or motion or rig.h~=msg.rv or rig.ped~=msg.ped then return end
    sinkGuard={session=trial,at=vise.time.clock()}
end)
local function guardSink(now,t,h,p)
    local w=sinkGuard
    if not w then return false end
    if t~=w.session or now<w.at or now-w.at>5.8 or motion or watch or not t.support
        or air(h) or falling(h) or vehicle(h)~=ZERO or not brakeConfirmed(rig.h) then
        sinkGuard=nil;return false
    end
    local q=relative(p)
    if not Fleet.inside(q,P.cabin.sink) then
        sinkGuard=nil;return false
    end
    local velocity=vec(vise.native.call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",h,-1))
    if not velocity or math.abs(velocity.z)>3 then sinkGuard=nil;return false end
    local ok,own=pcall(vise.native.call,"PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",h,0xF9EAE62C)
    if not ok then sinkGuard=nil;return false end
    if own==true then
        w.last=now
    elseif not w.last or now-w.last>.30 then
        if w.last or now-w.at>.8 then sinkGuard=nil end
        return false
    end
    t.lost,t.still,t.markAt=nil,nil,nil
    return true
end
local function cabinContactGrace(t,h,q,v,hit,airborne)
    -- During a missed contact reading, only keep the session alive.
    -- Actions and the exit prompt still require verified contact.
    return not hit and not airborne and t.seatOrigin and t.support and not motion and not watch
        and Fleet.inside(q,P.cabin.aisle) and math.abs(v.z)<=.15
        and vehicle(h)==ZERO and onFoot(h) and brakeConfirmed(rig.h)
        and vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h)==false
        and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)==ZERO
end
local function observe(now,key,request)
    local t,h=trial,rig.ped
    if t.walkIn then
        -- The aisle binding owns no movement and no return point. Drop it
        -- before normal recovery sees the height change on the first step.
        local p=player()==h and position(h)
        if not p or not Fleet.inside(relative(p),P.cabin.aisle)
            or vise.story.is_mission_active()~=false or not brakeConfirmed(rig.h)
            or inVehicle(h)~=false or not stable() or locked()
            or vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)~=ZERO then
            log("Walk-in released without placement")
            return outside()
        end
        if openSidePanel(rig.h,P) then
            if guardSink(now,t,h,p) then return end
            if not contact(h) or air(h) or falling(h) or vehicle(h)~=ZERO then return outside() end
            return
        end
        -- The game can close the panel while the player is still inside.
        -- Retain the ordinary exit prompt, still without forced recovery.
        t.walkIn=nil
    end
    local age=now-t.when
    if player()~=h then
        trial=nil
        outside()
        return show("Character changed","Session ended. No other character was moved.")
    end
    if inVehicle(h)==true then
        trial=nil
        outside()
        return show("Vehicle seating detected","Cabin session ended. Normal seat controls remain active.")
    end
    if t.handoff and t.support and not motion then
        local boarding=vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h)
        if boarding==true then
            local target=vise.native.call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",h,false)
            if target==rig.h then
                log("CABIN native reboarding detected; yielding to normal vehicle controls")
                outside()
                return show("Normal vehicle boarding","Cabin session ended without placement or task clear.")
            elseif CONTEXT_ENTRY then
                -- The native target can initially be unknown. While a real
                -- native boarding task is pending, don't treat its temporary
                -- off-foot state as lost footing or schedule a return.
                if not t.boardSince then log("CABIN native boarding target pending; observation only") end
                t.boardSince=t.boardSince or now
                t.lost=nil
                if vise.native.handle_valid(target) or now-t.boardSince>2 then
                    log("CABIN native boarding unresolved; releasing session without placement")
                    outside()
                    return show("Normal vehicle boarding","Cabin session ended without placement or task clear.")
                end
                return
            end
        elseif t.boardSince then
            t.boardSince,t.lost=nil,nil
            log("CABIN native boarding stopped; checking footing")
        end
    end
    local p=position(h)
    if p and dist(p,rig.p)>P.hull.forgetRange then
        trial=nil
        outside()
        return show("Left the "..P.name.." area","Old return point discarded.")
    end
    local function cabinGuard(why)
        log("CABIN GUARD "..tostring(why))
        return restore("player or vehicle state")
    end
    if not p then return cabinGuard("player position unavailable") end
    local parked,why,kind=stable()
    local settling=false
    if not parked and kind=="speed" and t.handoff and t.support and not motion
        and inVehicle(h)==false and vehicle(h)==ZERO and onFoot(h) and contact(h)
        and not air(h) and not falling(h)
        and vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h)==false
        and vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)==ZERO
        and not locked() then
        -- Established cabin footing only: briefly observe suspension motion.
        -- No prompt, door operation, survey, acceptance, or placement occurs
        -- during this wait. Position/heading/free guards stay unchanged.
        t.cabinRockSince=t.cabinRockSince or now
        if now-t.cabinRockSince<=0.75 then
            local within,reason=stable(0.30)
            if within then
                if not t.cabinRockLogged then
                    log("CABIN waiting for stationary RV: "..why)
                    t.cabinRockLogged=true
                end
                parked,settling=true,true
            else
                why=reason
            end
        else
            why="cabin motion persisted > 0.75 seconds: "..why
        end
    elseif parked then
        if t.cabinRockLogged then log("CABIN RV stationary; normal interactions resumed") end
        t.cabinRockSince,t.cabinRockLogged=nil,nil
    end
    if not parked then
        if kind=="speed" then
            log("CABIN STATE foot="..tostring(onFoot(h)).." contact="..tostring(contact(h))
                .." in="..tostring(inVehicle(h)).." zeroUse="..tostring(vehicle(h)==ZERO)
                .." board="..tostring(vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h))
                .." driverEmpty="..tostring(vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)==ZERO)
                .." air="..tostring(air(h)).." fall="..tostring(falling(h)))
        end
        return cabinGuard(why)
    end
    if guardSink(now,t,h,p) then return end
    local clear,reason=free(h)
    if not clear then return cabinGuard("player "..tostring(reason)) end
    local q=relative(p)
    local hit=contact(h)
    local airborne=air(h)
    local fallingNow=falling(h)
    local walk=vise.native.call("TASK::IS_PED_WALKING","h->b",h)==true
    local v=vec(vise.native.call("ENTITY::GET_ENTITY_VELOCITY","h,i32->v3",h,-1))
    local dangerous=not v or math.abs(v.z)>3 or fallingNow or not Fleet.inside(q,P.cabin.floor)
    if dangerous or now>=t.nextLog then
        t.nextLog=now+(t.support and 4 or 0.4)
        log(string.format("t=%.2f %s touch=%s air=%s fall=%s walk=%s",age,describe(p),
            tostring(hit),tostring(airborne),tostring(fallingNow),tostring(walk)))
    end
    if dangerous then return restore("bounds or fall") end
    if not t.support and age>3 then return restore("could not establish stable contact") end
    if not hit or airborne or not onFoot(h) then
        t.markAt=nil
        t.lost=t.lost or now
        t.still=nil
        if promptKind=="exit" then clearPrompt() end
        local grace=cabinContactGrace(t,h,q,v,hit,airborne) and 1.5 or (t.support and .18 or .45)
        if now-t.lost>grace then return restore("lost footing") end
        return
    end
    t.lost=nil
    if not t.support then
        if speed(h)>0.15 or math.abs(v.z)>0.1 or age<0.15 then t.still=nil return end
        if not t.still or dist(t.still.p,p)>0.07 then t.still={at=now,p=p} return end
        if now-t.still.at<0.75 then return end
        t.support=true
        readyAt=now
        log("Stable cabin contact "..describe(p))
    end
    if walk then
        t.walks=t.walks+1
        t.walkStart=t.walkStart or p
        local dx,dy=p.x-t.walkStart.x,p.y-t.walkStart.y
        local delta=math.sqrt(dx*dx+dy*dy)
        if delta>t.span+0.2 then log("Walking sample "..describe(p)) end
        t.span=math.max(t.span,delta)
    end
    if settling then
        t.arm,t.markAt=nil,nil
        clearPrompt()
        title,detail,expires="Cabin | waiting for RV to settle","Stay still briefly; retry the door action after it settles. End returns.",now+0.4
        return
    end
    if motion then return doorCall(animate,now) end
    local still=not walk and speed(h)<=0.08 and math.abs(v.z)<=0.08
        and math.sqrt(v.x*v.x+v.y*v.y)<=0.08 and readyPed(h)
    local front=still and Fleet.inside(q,P.exit.front)
    if t.arm then
        if not front or dist(t.arm.p,p)>0.08 or now-t.arm.at>=10 or key or request=="descent" then
            t.arm=nil
            return show("Manual exit cancelled","Return to center aisle to try again.")
        end
        local delay=now-t.arm.at
        title,detail,expires="Manual exit armed  |  / cancels","Hold still for one second.",now+0.4
        if delay>=0.8 then
            detail="Home opens door. Wait for Walk before moving."
            if request=="status" then
                t.arm=nil
                return doorCall(openDoor,now,true,p,true)
            end
        end
        return
    end
    if request=="descent" then
        request=nil
        if not front then note("Stand still in front center aisle before pressing /.")
        elseif clearPrompt() then
            t.arm={p=p,at=now}
            surveyUntil=0
            return show("Manual exit armed  |  / cancels","Hold still for one second.")
        end
    end
    if CONTEXT_ENTRY and not t.direct then
        -- Reuse the original prompt anchor and lifetime proven with Triangle
        -- in 0.7.2. Only actuate from the real doorway, not the driver area.
        local atDoor=still and Fleet.inside(q,P.exit.doorway)
        title,detail,expires=P.name.."  |  Cabin",atDoor and "Use Exit cabin or U. Walk out after the door opens." or "Use Exit cabin at the side door. End is emergency return.",now+0.35
        -- Keep the proven door prompt anchor, but never offer it at the rear
        -- facilities or driver seat. The native prompt must not compete there.
        if atDoor then
            if offer("exit","Exit cabin",P.entry.inside,now,key) then
                return doorCall(openDoor,now,true,p,true,true)
            end
        elseif promptKind=="exit" then
            clearPrompt()
        end
        cabinetSurvey(t,p,q,now,still,request)
        return
    end
    title,detail,expires=P.name.."  |  "..ACTION.." or prompt: exit    End: return","Home: clothing count    Mark wardrobe [,]    Mark storage [.]",now+0.35
    if t.direct then
        title=P.name.."  |  End returns directly"
        detail="/ in front aisle arms manual exit. End returns directly."
    elseif offer("exit","Exit cabin",P.entry.inside,now,key) then return doorCall(openDoor,now,true,p) end
    cabinetSurvey(t,p,q,now,still,request)
end
-- The release probe's live test confirmed a stable aisle after one placement.
-- Adopt only that verified state; no extra native calls mutate vehicle/player.
local function adoptSeatTransfer(t,f,now)
    if phase~="outside" or trial or watch or motion or player()~=t.ped then return false end
    if not clearPrompt() then return false end
    cabinLink=nil
    if not f.profile then return false end
    P=f.profile
    rig={h=t.h,ped=t.ped,p=f.p,x=f.x,y=f.y,profile=P}
    lastRV=rig.h
    -- The measured outside point is a ground-height reference for the walk-out
    -- checks only. Seat-origin sessions never use it for forced restoration.
    base={p=t.exteriorPoint or vec(f.p.x+P.entry.anchor.x*f.y+P.entry.anchor.y*f.x,
        f.p.y-P.entry.anchor.x*f.x+P.entry.anchor.y*f.y,f.p.z+P.entry.anchor.z)}
    trial={when=now,nextLog=now,tries=0,walks=0,span=0,support=true,lastTick=now,
        handoff=true,direct=false,seatOrigin=true}
    phase="inside"
    readyAt=now
    suppressUntil=now+.65
    if openSidePanel(rig.h,P) then
        trial.walkIn=true
        title,detail,expires="","",0
        log("Walk-in verified on parked RV")
        return true
    end
    log(t.side and "Moocher side entry verified on foot" or "SEAT TRANSFER adopted verified on-foot cabin; normal door and reboarding active")
    show("Standing inside the "..P.name,"Use Exit cabin at the side door. Walk out after it opens.")
    return true
end
-- Presentation only. All button reads remain in the original gameplay code.
local Hint=(function()
    local ok,D=pcall(require,"ui_kit_draw")
    local found,L=pcall(require,"ui_kit_look")
    local enabled=ok and found and type(D)=="table" and type(L)=="table" and L.hints~=nil
    local white,ink={249,249,249,1},{8,8,10,1}
    local active,usingGame,last,appear=nil,false,nil,0
    local names={tri="Triangle",square="Square",circle="Circle",up="D-pad Up",key="Ctrl+Shift+5"}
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
local seatHint={{"tri","Enter cabin"}}
local SeatTransfer=(function(adopt)
local ZERO=string.rep(string.char(0),16)
local test
local viewportReady,fadeEnd=false,0
local nextArm,candidate,blockedUntil=0,nil,0
local status,expires="",0
local function log(s) vise.log("[RHS] "..string.sub(s,1,236)) end
local function note(s) status,expires=s,vise.time.clock()+3;log(s) end
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function vec(x,y,z) if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end end
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2) end
local function pos(h) return vec(vise.native.call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)) end
local function exists(h) return vise.native.handle_valid(h) and vise.native.call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true end
local function player()
    local h=vise.native.call("PLAYER::PLAYER_PED_ID","->h")
    if exists(h) and vise.native.call("ENTITY::IS_ENTITY_DEAD","h->b",h)==false then return h end
end
local function speed(h)
    local n=vise.native.call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    return finite(n) and math.abs(n) or math.huge
end
local function free(h)
    return vise.native.call("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)==false
        and vise.native.call("ENTITY::_IS_ENTITY_FROZEN","h->b",h)==false
        and vise.native.call("ENTITY::IS_ENTITY_WAITING_FOR_WORLD_COLLISION","h->b",h)==false
        and vise.native.call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
end
local function riding(h) return vise.native.call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false) end
local function using(h) return vise.native.call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",h,false) end
local function driver(h) return vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1) end
local function boarding(h) return vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",h) end
local function brake(h) return brakeConfirmed(h) end
local function safePed(h)
    return free(h) and vise.native.call("ENTITY::IS_ENTITY_IN_AIR","h->b",h)==false
        and vise.native.call("PED::IS_PED_FALLING","h->b",h)==false
        and vise.native.call("PED::IS_PED_RAGDOLL","h->b",h)==false
        and vise.native.call("PED::IS_PED_JUMPING","h->b",h)==false
        and vise.native.call("PED::IS_PED_CLIMBING","h->b",h)==false
        and vise.native.call("PED::IS_PED_VAULTING","h->b",h)==false
end
-- Read the native collision state only; preserve all other physical guards.
-- Live 0.1.1 confirmed a single native collision-disable state at the
-- standing-height exit aisle. Baseline seated collision was enabled. Bound
-- observation to one known transition while the same native seat exits.
-- Never set collision. Post-release footing still requires free().
local function collisionDisabled(h)
    local v,e=vise.native.call("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)
    if not e and type(v)=="boolean" then return v end
end
local function preClearPed(t)
    local h=t.ped
    local collision=collisionDisabled(h)
    local frozen=vise.native.call("ENTITY::_IS_ENTITY_FROZEN","h->b",h)
    local waiting=vise.native.call("ENTITY::IS_ENTITY_WAITING_FOR_WORLD_COLLISION","h->b",h)
    local water=vise.native.call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)
    local air=vise.native.call("ENTITY::IS_ENTITY_IN_AIR","h->b",h)
    local falling=vise.native.call("PED::IS_PED_FALLING","h->b",h)
    local rag=vise.native.call("PED::IS_PED_RAGDOLL","h->b",h)
    local jump=vise.native.call("PED::IS_PED_JUMPING","h->b",h)
    local climb=vise.native.call("PED::IS_PED_CLIMBING","h->b",h)
    local vault=vise.native.call("PED::IS_PED_VAULTING","h->b",h)
    log(string.format("PED GUARD collisionDisabled=%s initial=%s transitions=%d frozen=%s waiting=%s water=%s air=%s fall=%s rag=%s jump=%s climb=%s vault=%s",tostring(collision),tostring(t.initialCollision),t.collisionChanges,tostring(frozen),tostring(waiting),tostring(water),tostring(air),tostring(falling),tostring(rag),tostring(jump),tostring(climb),tostring(vault)))
    if collision==nil or collision~=t.lastCollision then return false,"collision read changed or unknown" end
    local nativeDisabled=collision==true and ((t.initialCollision==true and t.collisionChanges==0)
        or (t.initialCollision==false and t.collisionChanges==1 and t.collisionChangeAt~=nil and t.rise~=nil))
    if collision~=false and not nativeDisabled then return false,"unexpected collision transition sequence" end
    if frozen~=false then return false,"ped frozen or unknown" end
    if waiting~=false then return false,"world collision waiting or unknown" end
    if water~=false then return false,"ped in water or unknown" end
    if air~=false or falling~=false or rag~=false or jump~=false or climb~=false or vault~=false then return false,"ped animation/airborne state unsafe or unknown" end
    if nativeDisabled then log("Observed native seat-exit collision disabled; no collision write") end
    return true
end
local function frame(h,searching)
    if not exists(h) then return nil,"vehicle missing" end
    local model=vise.native.call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    local profile=Fleet.get(model,h)
    if not profile or not profile.features.seatTransfer or (not searching and profile~=P) then return nil,"model mismatch" end
    if speed(h)>0.10 then return nil,"vehicle moving" end
    if not free(h) or vise.native.call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)~=true then return nil,"vehicle not grounded/free" end
    if vise.native.call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",h)~=1 then return nil,"vehicle locked" end
    local p,d=pos(h),vec(vise.native.call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",h))
    local up=vise.native.call("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",h)
    if not p or not d or not finite(up) or up<0.993 or math.abs(d.z)>0.09 then return nil,"vehicle not level" end
    local n=math.sqrt(d.x*d.x+d.y*d.y)
    if n<0.96 or n>1.04 then return nil,"orientation invalid" end
    return {profile=profile,p=p,x=d.x/n,y=d.y/n}
end
local function localPos(f,p)
    local dx,dy=p.x-f.p.x,p.y-f.p.y
    return {x=dx*f.y-dy*f.x,y=dx*f.x+dy*f.y,z=p.z-f.p.z}
end
local function layout(h)
    if vise.native.call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)~=P.doors.count then return nil,"door count" end
    local n=vise.native.call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",h)
    if not finite(n) or n%1~=0 or n<0 or n>15 then return nil,"seat count" end
    for i=0,n-1 do if vise.native.call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",h,i)~=true then return nil,"passenger seat occupied" end end
    for _,id in ipairs(P.doors.panels) do
        if vise.native.call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,id)~=true or vise.native.call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",h,id)~=false then return nil,"panel missing or damaged" end
        local a=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,id)
        if not finite(a) or a<0 or a>0.001 then return nil,"panel open or unknown" end
    end
    return true
end
local function seated(ped,h)
    return riding(ped)==true and using(ped)==h and driver(h)==ped and boarding(ped)==false
        and vise.native.call("PED::GET_SEAT_PED_IS_USING","h->i32",ped)==-1
        and vise.native.call("PED::IS_PED_ON_FOOT","h->b",ped)==false
end
local function stop(reason)
    local t=test;test=nil;candidate=nil;nextArm=vise.time.clock()+.65
    if t and t.fired then fadeEnd=vise.time.clock()+0.20 end
    note((t and t.fired and "Seat-transfer result: " or "Seat-rise stopped: ")..reason)
end
local function arm(now)
    if not vise.native.available() then candidate=nil;return end
    if not viewportReady then candidate=nil;return end
    local ped=player()
    if not ped then candidate=nil;return end
    local h=using(ped)
    if not exists(h) or not seated(ped,h) then candidate=nil;return end
    local f,why=frame(h,true)
    if not f then candidate=nil;return end
    if speed(h)>0.05 then candidate=nil;return end
    if vise.native.call("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then candidate=nil;return end
    local p=pos(ped)
    if not p then candidate=nil;return end
    local q=localPos(f,p)
    if not Fleet.inside(q,f.profile.driver.seated) then candidate=nil;return end
    P=f.profile
    local ok,reason=layout(h)
    if not ok then candidate=nil;return end
    local collision=collisionDisabled(ped)
    if collision~=false or not brake(h) then candidate=nil;return end
    if not candidate or candidate.ped~=ped or candidate.h~=h or dist(candidate.f.p,f.p)>.05 or dist(candidate.q,q)>.05 then
        candidate={ped=ped,h=h,f=f,q=q,at=now};return
    end
    if now-candidate.at<.40 then return end
    log("Seated baseline collisionDisabled="..tostring(collision))
    test={ped=ped,h=h,ref=f,at=now,lastAt=now,initial=q,nextLog=now,nextAt=now,initialCollision=collision,lastCollision=collision,collisionChanges=0}
    candidate=nil
    log("Parked driver ready for native Triangle seat-to-cabin transition")
end
local function tick(now)
    local t=test
    if not t then return end
    if now<t.nextAt then return end
    t.nextAt=now+.018
    if not vise.native.available() or player()~=t.ped then return stop("player or bridge changed") end
    local f,why=frame(t.h)
    if not f then return stop(why) end
    if dist(f.p,t.ref.p)>=.15 or f.x*t.ref.x+f.y*t.ref.y<=.9998 then return stop("RV moved or turned") end
    local screenIn=vise.native.call("CAMERA::IS_SCREEN_FADED_IN","->b")
    if screenIn~=true and not t.fired then return stop("screen state changed") end
    local p=pos(t.ped)
    if not p then return stop("player position unknown") end
    local q=localPos(t.ref,p)
    local dt=now-t.lastAt
    local r,u,d=riding(t.ped),using(t.ped),driver(t.h)
    local foot=vise.native.call("PED::IS_PED_ON_FOOT","h->b",t.ped)
    local hit=vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",t.ped,t.h)
    local brakeOn=brake(t.h)
    if (t.started or t.fired or t.collisionChanges>0) and now>=t.nextLog then
        log(string.format("SAMPLE t=%.3f R=%+.3f F=%+.3f Z=%+.3f in=%s use=%s driver=%s foot=%s touch=%s brake=%s",now-t.at,q.x,q.y,q.z,tostring(r),tostring(u==t.h),tostring(d==t.ped),tostring(foot),tostring(hit),tostring(brakeOn)))
        t.nextLog=now+.10
    end
    t.lastAt=now
    if t.fired then
        local inside=Fleet.inside(q,P.entry.settled)
        local released=r==false and u==ZERO and d==ZERO and foot==true and boarding(t.ped)==false
        local ready=released and safePed(t.ped) and speed(t.ped)<=.08 and brakeOn and layout(t.h)
            and vise.native.call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",t.h,-1)==true
            and vise.native.call("TASK::IS_PED_WALKING","h->b",t.ped)==false
        if t.placed or (ready and inside) then
            if now-t.fired>1.9 then
                -- Allow walking off the landing. Recovery only observes the same rig.
                if t.placed and released and brakeOn and hit==true and Fleet.inside(q,P.cabin.aisle) then
                    cabinLink={rv=t.h,ped=t.ped,ref=t.ref.p,expires=now+8}
                end
                return stop("cabin footing unconfirmed; no repeat placement")
            end
            if screenIn==true and ready and inside and hit==true and (not t.placed or (math.abs(q.x-P.entry.landing.x)<=.24 and math.abs(q.y-P.entry.landing.y)<=.24)) then
                if not t.settle or dist(p,t.settle.p)>.055 then t.settle={p=p,at=now} end
                if now-t.settle.at>=.45 then
                    local success = adopt(t,f,now)
                    return stop(success and "PASS: driver-to-cabin session adopted" or "cabin adoption unavailable; no repeat placement")
                end
            else t.settle=nil end
            return
        end
        if now-t.fired>.90 then return stop("release/transfer not confirmed; no placement") end
        -- Native warp live landed R+1.686 F-.086 Z-.256, on foot, no seat.
        -- Require a matching exterior position and fully restored collision.
        local exterior=q.x>=1.48 and q.x<=2.15 and q.y>=-.45 and q.y<=.25 and q.z>=-.52 and q.z<=.10
        if released and not exterior and not inside then return stop("unexpected release location; no placement") end
        if not ready or not exterior then return end
        if dist(f.p,t.ref.p)>.08 then return stop("RV shifted before transfer; no placement") end
        if not viewportReady or not t.coveredAt or now-t.coveredAt>.25 then return end
        local viewportOK,w,h=pcall(vise.ui.viewport_size)
        if not viewportOK or not finite(w) or not finite(h) or w<=0 or h<=0 then return end
        local screenKnown=screenIn==true or vise.native.call("CAMERA::IS_SCREEN_FADED_OUT","->b")==true
            or vise.native.call("CAMERA::IS_SCREEN_FADING_OUT","->b")==true or vise.native.call("CAMERA::IS_SCREEN_FADING_IN","->b")==true
        if not screenKnown then return stop("camera state unknown; no placement") end
        -- The original 0.3.0+ placement test settled at standing height from
        -- this known RV aisle coordinate; use current verified transform.
        local destination=landing(f)
        if not destination then return stop("destination unavailable") end
        t.exteriorPoint=p
        t.placed=now
        log(string.format("ONE aisle placement after confirmed native seat release from R=%+.3f F=%+.3f Z=%+.3f",q.x,q.y,q.z))
        local success,result,err=pcall(vise.native.call,"ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",t.ped,destination.x,destination.y,destination.z,false,false,false,0.0)
        if not success or result==false or err then return stop("placement request failed; no retry") end
        return note("Checking cabin contact after transfer; stay still")
    end
    if t.collisionChangeAt and not t.started and now-t.collisionChangeAt>5 then return stop("native rise not observed") end
    local collision=collisionDisabled(t.ped)
    if collision==nil then return stop("ped collision read unavailable") end
    if collision~=t.lastCollision then
        if not seated(t.ped,t.h) then return stop("collision transition without confirmed native seat") end
        t.collisionChanges=t.collisionChanges+1
        t.lastCollision=collision
        t.collisionChangeAt=now
        log(string.format("Native seated collision transition #%d disabled=%s R=%+.3f F=%+.3f Z=%+.3f",t.collisionChanges,tostring(collision),q.x,q.y,q.z))
        if t.collisionChanges>1 then return stop("unexpected collision transition sequence") end
    end
    if not seated(t.ped,t.h) then return stop("seat state changed before aisle; no intervention") end
    if dt<=0 or dt>.12 then
        if t.rise or t.started then return stop("sample gap; no intervention") end
        return
    end
    local ok,reason=layout(t.h)
    if not ok then return stop(reason) end
    -- Recognize the measured original seat-to-aisle movement in order.
    local start=P.driver.start
    if not t.started and q.x>start[1] and q.x<start[2] and q.y>start[3] and q.y<start[4] and q.z>start[5] and q.z<start[6] then
        t.started=now;log("Native seat rise observed")
    end
    if t.started and not t.rise and Fleet.inside(q,P.driver.rise) then
        t.rise=now;log("Native standing-height front aisle observed")
    end
    if t.started and now-t.started>4 then return stop("native exit window missed") end
    if q.x>P.driver.passX or q.y<P.driver.passY then return stop("passed aisle window; no intervention") end
    local forward=t.prev and t.prev.y-q.y>0 and t.prev.y-q.y<.22
    t.prev=q
    if not t.rise or not forward or not Fleet.inside(q,P.driver.capture) then return end
    if not brakeOn then return stop("last guard failed: parking brake not confirmed") end
    local pedOK,pedReason=preClearPed(t)
    if not pedOK then return stop("last guard failed: "..pedReason) end
    if not seated(t.ped,t.h) then return stop("last guard failed: driver seat changed") end
    local layoutOK,layoutReason=layout(t.h)
    if not layoutOK then return stop("last guard failed: "..layoutReason) end
    if speed(t.h)>.10 then return stop("last guard failed: vehicle moved") end
    if vise.time.clock()-now>.12 then return stop("sample stale; no intervention") end
    -- The previous immediate task clear left the seat assigned. Try a distinct
    -- native instead, once only. Community-decoded ABI: void(Ped), matches
    -- installed native profile hash 0x44C88ED01F49E127, RVA 0x04BFAA50.
    -- Native effects are unknown: it may move the player outside itself.
    -- No task clear. Only after verified unseating may the post-release branch place once.
    t.fired=now
    log(string.format("ONE native seat release while in aisle R=%+.3f F=%+.3f Z=%+.3f",q.x,q.y,q.z))
    local success,result,err=pcall(vise.native.call,"PED::_WARP_PED_OUT_OF_VEHICLE","h->",t.ped)
    if not success or result==false or err then return stop("Release request failed; no retry or placement") end
    local after=pos(t.ped)
    if after then
        local a=localPos(t.ref,after)
        log(string.format("IMMEDIATE READBACK R=%+.3f F=%+.3f Z=%+.3f in=%s zeroUse=%s emptyDriver=%s foot=%s",a.x,a.y,a.z,tostring(riding(t.ped)),tostring(using(t.ped)==ZERO),tostring(driver(t.h)==ZERO),tostring(vise.native.call("PED::IS_PED_ON_FOOT","h->b",t.ped))))
    end
    note("Seat-release native attempted | remain still while footing is checked")
end
    local function step(now,eligible,emergency)
        if emergency then
            if test then stop("End cancelled seat transfer") end
            blockedUntil=now+6
            candidate=nil
            return false
        end
        if not eligible then
            if test then stop("main interaction changed") end
            candidate=nil
            return false
        end
        if test then
            local ok,err=pcall(tick,now)
            if not ok then stop("read error: "..tostring(err)) end
            return true
        end
        if now>=blockedUntil and now>=nextArm then
            nextArm=now+.14
            local ok=pcall(arm,now)
            if not ok then candidate=nil;nextArm=now+.65 end
        end
        return test~=nil
    end
    local function draw()
        local now=vise.time.clock()
        local ok,w,h=pcall(vise.ui.viewport_size)
        viewportReady=ok and finite(w) and finite(h) and w>0 and h>0
        if viewportReady and test and test.fired and now-test.fired<2 then
            vise.ui.draw_rect(0,0,w,h,0,0,0,1,0)
            test.coveredAt=now
            return true
        elseif viewportReady and now<fadeEnd then
            vise.ui.draw_rect(0,0,w,h,0,0,0,math.min(1,(fadeEnd-now)/.20),0)
            return true
        end
        if test and not test.fired then
            Hint.fallback()
            return true
        end
        return false
    end
    return {step=step,draw=draw,busy=function() return test~=nil end,prompt=function() return test and not test.fired and seatHint or nil end,unload=function() test=nil;fadeEnd=0;candidate=nil end}
end)(adoptSeatTransfer)
-- Reserve the established cabin before the native story wardrobe is opened.
local wardrobeHold
local facilityHold
local wardrobeStatus="rolling_home.wardrobe.status.v1"
local wardrobeArm="rolling_home.wardrobe.arm.v1"
local wardrobeState="rolling_home.wardrobe.state.v1"
local wardrobePermit="rolling_home.wardrobe.permit.v1"
-- A physical interior check with a fresh vehicle transform. The wardrobe
-- controller may change the ped's outfit, direction, or precise coordinates.
-- This check never moves the player or the vehicle.
local function cabinFrame(rv,ped)
    if not vise.native.available() or player()~=ped or not readyPed(ped) or speed(ped)>.08
        or vehicle(ped)~=ZERO then return nil,"player not standing free" end
    local f,why=frame(rv,ped,.08,phase=="outside" and not trial and not watch and not motion)
    if not f then return nil,why end
    if vise.native.call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",rv)~=true
        or not brakeConfirmed(rv)
        or vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rv,-1)~=ZERO then
        return nil,"parked empty driver seat not confirmed"
    end
    if vise.native.call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",ped,rv)~=true then return nil,"cabin contact not confirmed" end
    local p=position(ped)
    if not p then return nil,"position unavailable" end
    local dx,dy=p.x-f.p.x,p.y-f.p.y
    local q=vec(dx*f.y-dy*f.x,dx*f.x+dy*f.y,p.z-f.p.z)
    if not Fleet.inside(q,f.profile.cabin.aisle) then
        return nil,q and string.format("not in clear aisle: R=%+.2f F=%+.2f Z=%+.2f",q.x,q.y,q.z) or "position unknown"
    end
    return f
end
local function recoverCabin(now)
    if phase~="outside" or trial or watch or motion or wardrobeHold or facilityHold or not vise.native.available() then
        return note("Cabin recovery available only with no active interaction")
    end
    local ok,mission=pcall(vise.story.is_mission_active)
    if not ok or mission~=false then return note("Cabin recovery is free-roam only") end
    local ped=player()
    if not ped then return note("Player unavailable") end
    local p=position(ped)
    if not p then return note("Stand still in the "..P.name.." aisle") end
    local h=vise.native.call("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
    local f,why=cabinFrame(h,ped)
    if not f then
        f=Fleet.nearby(p,function(candidate)
            local found=cabinFrame(candidate,ped)
            if found then h=candidate;return found end
        end)
    end
    if not f then return note("Cabin recovery refused: "..tostring(why)) end
    if adoptSeatTransfer({h=h,ped=ped},f,now) then
        log("RECOVERY attached verified cabin, no player or vehicle movement")
        return show("Cabin controls recovered","Go to the side door to exit, or the driver seat to drive.")
    end
    return note("Cabin adoption refused; no movement")
end
local function wardrobeFooting()
    if phase~="inside" or not rig or not trial or not trial.support or motion or watch
        or not vise.native.available() or not stable() then return false end
    local h=rig.ped
    if not readyPed(h) or not contact(h) or speed(h)>.08 or vehicle(h)~=ZERO
        or vise.native.call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",rig.h)~=true
        or not brakeConfirmed(rig.h)
        or vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",rig.h,-1)~=ZERO then return false end
    local p=position(h)
    if not p then return false end
    local q=relative(p)
    return Fleet.inside(q,P.cabin.wardrobe)
end
vise.exports.provide(wardrobeArm,function(rv,ped)
    if wardrobeHold or facilityHold or not rig or rig.h~=rv or rig.ped~=ped or not trial or trial.arm
        or not P.features.cabinet or not wardrobeFooting() then return false end
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false or not clearPrompt() then return false end
    local char=vise.native.call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
    if char~=0x072B3FF4 and char~=0xD058819F then return false end
    wardrobeHold={stage="await",since=vise.time.clock(),rv=rv,ped=ped,char=char}
    log("Wardrobe: reserved cabin; recovery and interactions paused")
    return true
end)
-- Off the Grid owns this one native scenario and the overlay transition.
-- The mattress anchor is explicitly aligned by the player; no world-space
-- coordinates are persisted. Never move the RV or change its collision.
local BED_HASH=0xFF422EED
local BENCH_HASH=0xA6268CB2 -- sit_bench_attable
local bedRecovery
local function bedCall(n,sig,...)
    return vise.native.call(n,sig,...)
end
local function scenarioBusy(ped)
    local a=bedCall("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",ped)
    local b=bedCall("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)
    local c=bedCall("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)
    if type(a)~="boolean" or type(b)~="boolean" or type(c)~="boolean" then return nil end
    return a or b or c
end
local function ourPose(ped)
    local hash=facilityHold and facilityHold.dining and BENCH_HASH or BED_HASH
    return bedCall("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",ped,hash)
end
local function phoneBusy(ped)
    return bedCall("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)
end
-- Key Lento: the native phone is the secondary interaction even during
-- the initial primary-only running flag. Observe it, never start an item.
local function bedHandset(ped)
    local primary=bedCall("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION","h,b->b",ped,false)
    local secondary=bedCall("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION","h,b->b",ped,true)
    if primary==false and secondary==false then return false end
    if primary or secondary then
        local id=bedCall("TASK::GET_ITEM_INTERACTION_ITEM_ID","h,b->u32",ped,true)
        if id==0x84648FA4 then return true end
    end
    return nil -- unknown or unrelated task, never authorize a forced exit
end
local function bedPhone(w)
    local api=vise.gameui and vise.gameui.phone
    local known,screen,app,gen=false,false,false,nil
    if api then
        if api.call_state then
            local ok,c=pcall(api.call_state)
            if ok and type(c)=="table" and (c.is_on_call or c.state=="ringing" or c.state=="connected") then
                w.recoverGen=nil
                return true,true,"call"
            end
        end
        if api.screen_state then
            local ok,s=pcall(api.screen_state)
            if ok and type(s)=="table" and type(s.home_active)=="boolean" then
                known=true
                gen=s.home_fill_generation or 0
                app=s.home_fill_active or s.native_overlay_busy or (s.focused_app_kind and s.focused_app_kind~="none")
                screen=s.home_active or app
            end
        end
        if not known and api.is_open then
            local ok,open=pcall(api.is_open)
            known=ok and type(open)=="boolean"
            screen,gen=known and open,0
        end
    end
    if w.confirmed and not w.dining and vise.native.available() and player()==w.ped then
        local ok,hand=pcall(bedHandset,w.ped)
        if ok and hand==true then
            w.recoverGen=nil
            return true,true,screen and "handset + UI" or "handset"
        end
        -- A registered home can linger without a phone in hand. A long
        -- deliberate exit may bypass only that same inactive home.
        if screen and known and ok and hand==false and not app and ourPose(w.ped)==true then
            if w.stage=="cover_exit" and w.recoverGen==gen then return false end
            return true,true,"home only",gen
        end
    end
    w.recoverGen=nil
    if screen then return true,true,app and "app" or "home" end
    if known and ourPose(w.ped)==true then return false end
    return phoneBusy(w.ped)~=false
end
local function bedPoseValid(q)
    return Fleet.pose(q,P.bed)
end
local function stableBed(w)
    if not vise.native.available() or player()~=w.ped then return nil,nil,"Player unavailable or changed" end
    if inVehicle(w.ped)~=false or vehicle(w.ped)~=ZERO then return nil,nil,"Player using vehicle" end
    local ok,mission=pcall(vise.story.is_mission_active)
    if not ok or mission~=false then return nil,nil,"Story state changed" end
    if not exists(w.rv) then return nil,nil,P.name.." unavailable" end
    if bedCall("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",w.rv,-1)~=ZERO then return nil,nil,"Driver seat changed" end
    local f,reason,kind=frame(w.rv,w.ped,.08)
    if kind=="tilt" and not w.dining and ourPose(w.ped)==true and brakeConfirmed(w.rv) then
        local p=position(w.rv)
        local now=vise.time.clock()
        w.tipSince=w.tipSince or now
        if p and dist(p,w.ref.p)<=.35 and now-w.tipSince<1.5 then return nil,"RV settling after bed entry" end
    elseif f then w.tipSince=nil end
    if not f then
        if kind=="speed" then
            local p=position(w.rv)
            if p and dist(p,w.ref.p)<=.35 then return nil,"RV moving slightly" end
        end
        return nil,nil,reason or P.name.." position unavailable"
    end
    local delta=dist(f.p,w.ref.p)
    local dot=f.x*w.ref.x+f.y*w.ref.y
    if delta>.35 or dot<.999 then return nil,nil,string.format(P.name.." moved %.2f m (dot %.5f)",delta,dot) end
    if bedCall("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",w.rv)~=true
        or bedCall("VEHICLE::_IS_VEHICLE_HANDBRAKE_ON","h->b",w.rv)~=true
        or bedCall("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return nil,"waiting for parked RV and screen" end
    if delta>.08 or dot<.9998 then
        -- Allow suspension settling only around the same confirmed bed.
        if (not w.confirmed and (w.dining or w.stage~="enter_wait")) or ourPose(w.ped)~=true then return nil end
        local now=vise.time.clock()
        if not w.sample or dist(w.sample.p,f.p)>.012 or w.sample.x*f.x+w.sample.y*f.y<.99999 then
            w.sample,w.sampleAt=f,now
        end
        if now-w.sampleAt<.4 then return nil,"RV settling" end
        w.ref,w.sample=f,nil
    else w.sample=nil end
    return f
end
local function bedWorld(f,q)
    return vec(f.p.x+q.x*f.y+q.y*f.x,f.p.y-q.x*f.x+q.y*f.y,f.p.z+q.z)
end
local function bedLocal(f,p)
    local dx,dy=p.x-f.p.x,p.y-f.p.y
    return vec(dx*f.y-dy*f.x,dx*f.x+dy*f.y,p.z-f.p.z)
end
local function bedStage(w,stage,now)
    w.stage,w.when,w.coveredAt=stage,now,nil
end
local function wakeInAisle(q)
    local b=P.bed
    return q and math.abs(q.x-b.wake.x)<=b.wakeRadius and math.abs(q.y-b.wake.y)<=b.wakeSpan
        and q.z>=b.wakeLow and q.z<=b.wakeHigh
end
local function recoveryAisle(q)
    return Fleet.inside(q,P.cabin.recovery)
end
local function bedRelease(w,why,adopt,now)
    local ended=w.dining and "Dinette" or "Bed interaction ended"
    local awake=w.stage=="cover_exit" or w.stage=="wake_wait" or w.stage=="settle" or w.stage=="reveal"
    local stableFrame=stableBed(w)
    local cf=adopt and stableFrame and scenarioBusy(w.ped)==false and phoneBusy(w.ped)==false
        and cabinFrame(w.rv,w.ped)
    local p=cf and position(w.ped)
    if awake and cf and not (p and wakeInAisle(bedLocal(cf,p))) then cf=nil end
    -- Leave the suspended session only after evaluating its physical footing.
    facilityHold=nil
    outside()
    bedRecovery=nil
    if cf and adoptSeatTransfer({h=w.rv,ped=w.ped},cf,now) then
        log(ended.."; cabin adoption confirmed")
        show(ended,why)
        return true
    end
    -- A wake or an otherwise recoverable bed exit may still be settling.
    -- Reattach only to this exact parked RV, and only on verified clear footing.
    -- No additional placement or input interception during recovery.
    if stableFrame and (awake or w.stage=="resting" or adopt) then
        bedRecovery={rv=w.rv,ped=w.ped,ref=w.ref,expires=now+10}
        log("Bed wake: waiting for verified cabin footing, no further placement")
        show(ended,why.."; checking cabin footing")
    else
        show(ended,why.."; no forced movement")
    end
    return true
end
local function bedRecoveryTick(now)
    local w=bedRecovery
    if not w then return false end
    if now>=w.expires or phase~="outside" or trial or watch or motion or wardrobeHold or facilityHold then
        bedRecovery=nil
        return false
    end
    local f=stableBed(w)
    if not f then bedRecovery=nil;return false end
    if scenarioBusy(w.ped)~=false or phoneBusy(w.ped)~=false then w.still=nil;return false end
    local p=position(w.ped)
    if not p or not recoveryAisle(bedLocal(f,p)) or not cabinFrame(w.rv,w.ped) then
        w.still=nil
        return false
    end
    w.still=w.still or now
    if now-w.still>=.35 and adoptSeatTransfer({h=w.rv,ped=w.ped},f,now) then
        bedRecovery=nil
        log("Bed wake recovery: verified aisle session restored without moving player")
        show("Cabin controls recovered","Wardrobe, driver seat and exit are available.")
        return true
    end
    return false
end
vise.exports.provide("rolling_home.bed.enter.v1",function(rv,ped,pose,kind)
    local dining=kind=="dinette"
    if facilityHold or wardrobeHold or not rig or rig.h~=rv or rig.ped~=ped or not trial or trial.arm
        or not trial.support or phase~="inside" or motion or watch then return false end
    if dining then
        if not P.features.dinette or not Fleet.pose(pose,P.dinette) or not stable() then return false end
    elseif not P.features.bed or not wardrobeFooting() or not bedPoseValid(pose) then return false end
    local ok,mission=pcall(vise.story.is_mission_active)
    if not ok or mission~=false or scenarioBusy(ped)~=false or phoneBusy(ped)~=false or not clearPrompt() then return false end
    local p=position(ped)
    local f=cabinFrame(rv,ped)
    if not p or not f then return false end
    local q=bedLocal(f,p)
    if dining then
        if not Fleet.inside(q,P.dinette.approach) or math.abs(q.y-pose.y)>1.65 then return false end
    elseif not Fleet.inside(q,P.bed.approach) then return false end
    local heading=bedCall("ENTITY::GET_ENTITY_HEADING","h->f32",ped)
    if not finite(heading) then return false end
    local now=vise.time.clock()
    bedRecovery=nil
    facilityHold={rv=rv,ped=ped,ref=f,returnQ=q,returnHeading=heading,pose=pose,stage="cover_entry",when=now}
    facilityHold.dining=dining
    log(dining and "Dinette seat reserved" or "Bed entry reserved; mattress anchor confirmed by player")
    return true
end)
vise.exports.provide("rolling_home.bed.state.v1",function()
    local w=facilityHold
    if not w then return "idle" end
    local p=position(w.ped)
    local stage=w.dining and w.stage=="resting" and "seated" or w.stage
    return stage,w.rv,w.ped,p and p.x,p and p.y,p and p.z,w.stage=="resting" and bedPhone(w) or false,
        stage=="seated" and w.pose.offset or nil,stage=="seated" and w.pose.x or nil,
        stage=="seated" and w.pose.y or nil
end)
vise.exports.provide("rolling_home.bed.leave.v1",function(rv,ped,h,m)
    local w=facilityHold
    if not w or w.stage~="resting" or w.rv~=rv or w.ped~=ped or bedPhone(w) then return false end
    local f,wait=stableBed(w)
    if not f and (not wait or h~=nil) then return false end
    if h~=nil then
        if w.dining then return false end
        if not finite(h) or not finite(m) or h%1~=0 or m%1~=0 or h<0 or h>23 or m<0 or m>59
            or bedCall("CLOCK::_IS_CLOCK_PAUSED","->b")~=false then return false end
        local ch,cm=bedCall("CLOCK::GET_CLOCK_HOURS","->i32"),bedCall("CLOCK::GET_CLOCK_MINUTES","->i32")
        if not finite(ch) or not finite(cm) or (ch==h and cm==m) then return false end
        w.wake={h=h,m=m,start=ch*60+cm,check=Fleet.restStart(ped,"sleep")}
    end
    if f then bedStage(w,"cover_exit",vise.time.clock())
    else w.leavePending=true end
    return true
end)
local function nearBench(w,q)
    return Fleet.inside(q,P.dinette.pose) and math.abs(q.y-w.pose.y)<=.90
end
-- Keep older calls valid. Live alignment can only change one axis on the
-- current bench. Choosing another bench still requires standing up.
vise.exports.provide("rolling_home.dinette.height.v1",function(rv,ped,offset,seatX,seatY)
    local w=facilityHold
    if not w or not w.dining or not w.confirmed or w.stage~="resting" or w.leavePending
        or w.rv~=rv or w.ped~=ped or not finite(offset) or bedPhone(w) then return false end
    local f=stableBed(w)
    local p=f and position(ped)
    if not p or not nearBench(w,bedLocal(f,p)) or ourPose(ped)~=true then return false end
    local a=w.pose
    if seatX==nil then seatX=a.x end
    if not finite(seatX) or math.abs(seatX-a.x)>.0501 or (seatX~=a.x and offset~=a.offset) then return false end
    if seatY==nil then seatY=a.y end
    if not finite(seatY) or math.abs(seatY-a.y)>.0501 then return false end
    if seatY~=a.y then
        if seatX~=a.x or offset~=a.offset then return false end
        local mid=P.dinette.mid
        if a.y<mid and seatY>mid-.15 or a.y>=mid and seatY<mid+.15 then return false end
    end
    local q={x=seatX,y=seatY,z=a.z,rot=a.rot,offset=offset}
    if not Fleet.pose(q,P.dinette) or math.abs(offset-a.offset)>.101 then return false end
    w.adjust=q
    bedStage(w,"cover_exit",vise.time.clock())
    return true
end)
local function startFacilityPose(w,f,now)
    local offset=w.pose.offset==nil and (w.dining and P.dinette.initial.offset or P.bed.initial.offset) or w.pose.offset
    local root={x=w.pose.x,y=w.pose.y,z=w.pose.z+offset}
    local dest=bedWorld(f,root)
    local hdg=bedCall("ENTITY::GET_ENTITY_HEADING","h->f32",w.rv)
    if not dest or not finite(hdg) then return false end
    bedStage(w,"enter_wait",now)
    if not w.dining then
        pcall(bedCall,"ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",w.ped,w.rv,true)
    end
    local ok,result,err=pcall(bedCall,"TASK::TASK_START_SCENARIO_AT_POSITION","h,u32,v3,f32,i32,b,b,i32,f32,b->",
        w.ped,w.dining and BENCH_HASH or BED_HASH,dest.x,dest.y,dest.z,hdg+w.pose.rot*math.pi,-1,false,true,0,-1.0,false)
    if not ok or result==false or err then return false end
    log(string.format((w.dining and "Dinette" or "Native bed pose").." requested under fade; surface Z=%.3f root Z=%.3f offset=%+.3f",
        w.pose.z,root.z,offset))
    return true
end
local function facilityTick(now)
    local w=facilityHold
    if not w then return false end
    -- A mattress collider can lever the parked RV up. Only ignore this pair
    -- for one frame at a time while the owned bed task is actually playing.
    if not w.dining and (w.stage=="enter_wait" or w.stage=="resting" or w.stage=="cover_exit")
        and vise.native.available() and player()==w.ped and exists(w.rv)
        and vise.story.is_mission_active()==false and inVehicle(w.ped)==false and vehicle(w.ped)==ZERO
        and bedCall("ENTITY::GET_ENTITY_MODEL","h->u64",w.rv)==P.model
        and brakeConfirmed(w.rv) and ourPose(w.ped)==true then
        local p,o=position(w.ped),position(w.rv)
        if p and o and dist(o,w.ref.p)<=.35 and Fleet.inside(bedLocal(w.ref,p),P.bed.pose) then
            pcall(bedCall,"ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",w.ped,w.rv,true)
        end
    end
    -- During a real phone screen, suspend the bed instead of interpreting
    -- temporary phone-related game state as a request to abandon the pose.
    -- Never reposition, clear tasks or advance the clock on this path.
    local same=w.stage=="resting" and w.confirmed and vise.native.available()
        and player()==w.ped and exists(w.rv)
    if same then
        local _,screen,kind,gen=bedPhone(w)
        if kind~=w.phoneKind then
            log("Bed phone: "..(kind or "closed"))
            w.phoneKind,w.backAt=kind,nil
        end
        if screen then
            w.phone,w.lost,w.resumeUntil=true,nil,now+.75
            if kind=="home only" and (vise.input.pad_is_down("CIRCLE") or vise.input.is_down(76)) then
                w.backAt=w.backAt or now
                if now-w.backAt>=1.25 and stableBed(w) and ourPose(w.ped)==true then
                    w.recoverGen,w.wake,w.leavePending,w.backAt=gen,nil,nil,nil
                    log("Bed phone: held back with no handset, requesting aisle exit")
                    bedStage(w,"cover_exit",now)
                end
            else w.backAt=nil end
            return true
        end
    end
    local f,wait,reason=stableBed(w)
    if not f and same and w.resumeUntil and now<w.resumeUntil then return true end
    w.resumeUntil=nil
    if wait and (w.stage=="wake_wait" or w.stage=="settle") and now-w.when<4 then
        w.still=nil
        return true
    end
    if wait and (w.stage=="resting" or w.stage=="cover_exit" or w.stage=="enter_wait") then
        -- Never clear a task, advance time or move anyone while unsteady.
        -- Return control and remove the fade if the game takes the screen.
        if not w.waiting then log("Bed paused: "..wait) end
        w.waiting,w.still=true,nil
        if w.stage=="cover_exit" then
            w.leavePending=true
            bedStage(w,"resting",now)
        elseif w.stage=="enter_wait" and now-w.when>2 then
            if ourPose(w.ped)==true then bedStage(w,"resting",now)
            else return bedRelease(w,"Entry interrupted",false,now) end
        end
        if vise.input.just_pressed("END") then w.leavePending=true end
        return true
    end
    if not f then return bedRelease(w,reason or wait or "Vehicle or player changed",false,now) end
    w.waiting=nil
    local age=now-w.when
    local p=position(w.ped)
    local q=p and bedLocal(f,p)
    if not q then return bedRelease(w,"Position unavailable",false,now) end
    -- Native animation origin can be below the visible mattress surface.
    -- The precise owned scenario and same stationary RV are checked separately.
    local inBed=Fleet.inside(q,P.bed.pose)
    if w.dining then
        inBed=nearBench(w,q)
        -- Ignore contact between this seated ped and this parked RV for a
        -- single frame. A bench collider can push the seated character up.
        if inBed and (w.stage=="enter_wait" or w.stage=="resting" or (w.stage=="cover_exit" and w.adjust))
            and ourPose(w.ped)==true then
            pcall(bedCall,"ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",w.ped,w.rv,true)
        end
    end
    if w.stage=="cover_entry" then
        -- Fade rendered in HUD; never move if no fresh fully-black frame.
        if age>2 then return bedRelease(w,"Fade not confirmed; no bed placement",true,now) end
        if not w.coveredAt or now-w.coveredAt>.25 then return true end
        if not readyPed(w.ped) or speed(w.ped)>.08 or scenarioBusy(w.ped)~=false
            or dist(q,w.returnQ)>.10 then return bedRelease(w,"Bed access footing changed",true,now) end
        if not startFacilityPose(w,f,now) then return bedRelease(w,"Scenario placement request failed",false,now) end
    elseif w.stage=="enter_wait" then
        if ourPose(w.ped)==true and inBed and bedCall("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",w.ped,true)==true then
            w.confirmed=true
            bedStage(w,"resting",now)
            log(string.format((w.dining and "Dinette seat" or "Native bed pose").." confirmed; root R=%+.3f F=%+.3f localZ=%+.3f",q.x,q.y,q.z))
        elseif age>5 then
            -- If it became our scenario, leave it with the usual controlled exit;
            -- otherwise do not clear unknown tasks or move the character.
            if ourPose(w.ped)==true and inBed then bedStage(w,"cover_exit",now)
            else return bedRelease(w,"Native bed pose not confirmed",cabinFrame(w.rv,w.ped)~=nil,now) end
        end
    elseif w.stage=="resting" then
        if w.dining and not w.sampled and age>.9 then
            w.sampled=true
            log(string.format("Dinette settled R=%.3f F=%.3f Z=%.3f commanded=%.3f",q.x,q.y,q.z,w.pose.z+w.pose.offset))
        end
        if not inBed then return bedRelease(w,w.dining and "Left dinette" or "Player left bed region",cabinFrame(w.rv,w.ped)~=nil,now) end
        if vise.input.just_pressed("END") then w.leavePending=true end
        if bedPhone(w) then
            if not w.phone then log("Bed: phone UI active; yielding controls") end
            w.phone,w.lost=true,nil
            return true
        end
        if w.phone then log("Bed: phone closed");w.phone=nil end
        local idle=scenarioBusy(w.ped)==false
        if idle or ourPose(w.ped)==true then
            w.lost=nil
            if w.leavePending or idle then
                w.leavePending=nil
                bedStage(w,"cover_exit",now)
            end
        else
            w.lost=w.lost or now
            if now-w.lost>1 then return bedRelease(w,"Another task replaced bed pose",false,now) end
        end
    elseif w.stage=="cover_exit" then
        if age>2 or bedPhone(w) then
            w.wake,w.adjust=nil,nil
            bedStage(w,"resting",now)
            return true
        end
        if not w.coveredAt or now-w.coveredAt>.25 then return true end
        if not inBed and not wakeInAisle(q) then return bedRelease(w,"Outside bed area",false,now) end
        local canAdjust=w.adjust and inBed and w.dining and ourPose(w.ped)==true
        if ourPose(w.ped)==true then
            -- End only this verified bed scenario under fade, avoiding its
            -- native get-up path across the mattress corner.
            local ok,result,err=pcall(bedCall,"TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",w.ped,false,false)
            if not ok or result==false or err then
                w.wake,w.adjust=nil,nil
                bedStage(w,"resting",now)
                return true
            end
        elseif scenarioBusy(w.ped)~=false then return bedRelease(w,"Different task active",false,now) end
        if canAdjust then
            w.pose,w.adjust,w.sampled=w.adjust,nil,nil
            if startFacilityPose(w,f,now) then return true end
            log("Seat adjustment failed. Returning to aisle")
        end
        -- Keep the verified black frame. Check the new position immediately,
        -- before the standing body can push against the mattress for a tick.
        w.stage,w.when,age="wake_wait",now,0
        f=stableBed(w)
        p=f and position(w.ped)
        q=p and bedLocal(f,p)
        if not q then return true end
    end
    if w.stage=="wake_wait" then
        if age>4 then return bedRelease(w,"Standing task not confirmed",false,now) end
        if scenarioBusy(w.ped)~=false or phoneBusy(w.ped)~=false then return true end
        if not w.coveredAt or now-w.coveredAt>.25 then return true end
        -- A native get-up may have already put Jason near the aisle. Only
        -- reposition inside the bed/rear aisle area of the unchanged RV.
        local rear=Fleet.inside(q,P.bed.release)
        if w.dining then rear=nearBench(w,q) or wakeInAisle(q) end
        if not rear or not onFoot(w.ped) or not free(w.ped) or falling(w.ped)
            or bedCall("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",w.ped)~=false
            or speed(w.ped)>.10 then return true end
        if not (wakeInAisle(q) and cabinFrame(w.rv,w.ped)) then
            local dest=bedWorld(f,P.bed.wake)
            if not dest then return bedRelease(w,"Return anchor unavailable",false,now) end
            local ok,result,err=pcall(bedCall,"ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",
                w.ped,dest.x,dest.y,dest.z,false,false,false,0.0)
            if not ok or result==false or err then return bedRelease(w,"Aisle return not confirmed",false,now) end
            pcall(bedCall,"ENTITY::SET_ENTITY_HEADING","h,f32->",w.ped,w.returnHeading)
            log(string.format("One masked wake placement to %s aisle R=%.2f F=%.2f Z=%.2f",
                P.name,P.bed.wake.x,P.bed.wake.y,P.bed.wake.z))
        end
        bedStage(w,"settle",now)
    elseif w.stage=="settle" then
        if age>4.5 then return bedRelease(w,"Wake footing not confirmed",false,now) end
        local cf=cabinFrame(w.rv,w.ped)
        if not cf or not wakeInAisle(q) or scenarioBusy(w.ped)~=false or phoneBusy(w.ped)~=false then
            w.still=nil;return true
        end
        w.still=w.still or now
        if now-w.still<.40 then return true end
        if w.wake and bedCall("CLOCK::_IS_CLOCK_PAUSED","->b")==false then
            local h,m=w.wake.h,w.wake.m
            local ch,cm=bedCall("CLOCK::GET_CLOCK_HOURS","->i32"),bedCall("CLOCK::GET_CLOCK_MINUTES","->i32")
            if finite(ch) and finite(cm) and (ch*60+cm-w.wake.start)%1440<(h*60+m-w.wake.start)%1440 then
                local ok,result,err=pcall(bedCall,"CLOCK::ADVANCE_CLOCK_TIME_TO","i32,i32,i32->",h,m,0)
                if ok and result~=false and not err then w.clock={h=h,m=m};log("Wake-up time requested")
                else log("Wake-up clock request unconfirmed; no retry") end
            end
        end
        bedStage(w,"reveal",now)
    elseif w.stage=="reveal" then
        if age>=.40 then
            local detail="Returned to aisle"
            if w.clock then
                local h,m=bedCall("CLOCK::GET_CLOCK_HOURS","->i32"),bedCall("CLOCK::GET_CLOCK_MINUTES","->i32")
                if finite(h) and finite(m) and (h*60+m-w.clock.h*60-w.clock.m)%1440<=3 then
                    Fleet.restFinish(w.wake.check)
                    detail=string.format("Rest complete; time %02d:%02d",h,m)
                else detail="Clock change unconfirmed" end
            end
            return bedRelease(w,detail,true,now)
        end
    end
    return true
end
vise.exports.provide(wardrobeState,function(rv,ped,fixture)
    -- A facility facing check can establish verified footing directly.
    -- It never fires a boarding task, placement, fade or door command.
    if rv and ped and phase=="outside" and not trial and not watch and not motion
        and not wardrobeHold and not facilityHold and not bedRecovery and not SeatTransfer.busy()
        and vise.native.available() and vise.story.is_mission_active()==false then
        local f=cabinFrame(rv,ped)
        -- A mapped bed or fridge can recover a closed-door session after a missed landing.
        local mapped=f and f.profile.id=="trotter" and (fixture=="bed" or fixture=="fridge")
        if f and (mapped or openSidePanel(rv,f.profile))
            and vise.native.call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS","h->i32",rv)==1
            and vise.native.call("VEHICLE::IS_VEHICLE_DOOR_DAMAGED","h,i32->b",rv,f.profile.doors.side)==false
            and phoneBusy(ped)==false and scenarioBusy(ped)==false then
            adoptSeatTransfer({h=rv,ped=ped},f,vise.time.clock())
        end
    end
    return facilityHold and "facility" or (wardrobeHold and wardrobeHold.stage or "idle"),
        (phase=="inside" and trial and trial.support and not motion and not watch and not wardrobeHold and not facilityHold) and rig.h or nil,
        (phase=="inside" and trial and trial.support and not motion and not watch and not wardrobeHold and not facilityHold) and rig.ped or nil
end)
vise.events.on(wardrobeStatus,function(s)
    if s=="pending" and wardrobeHold and wardrobeHold.stage=="await" then
        wardrobeHold.stage="pending"
    elseif s=="opening" or s=="active" then
        -- Never resume on an unexpected native session message.
        if not wardrobeHold then wardrobeHold={stage="unconfirmed",since=vise.time.clock()} end
        if wardrobeHold.stage~="unconfirmed" then wardrobeHold.stage=s end
    elseif s=="closed" or s=="refused" then
        if wardrobeHold then wardrobeHold.stage="closing";wardrobeHold.closed=vise.time.clock() end
    elseif s=="unconfirmed" or s=="disabled" then
        if wardrobeHold then wardrobeHold.stage="unconfirmed" end
    end
end)
local function wardrobeTick(now)
    local w=wardrobeHold
    if not w then return false end
    -- Suspend ALL recovery, entry, exit, and seat-transfer actions during wardrobe.
    if w.stage=="pending" then
        if now-w.since<2 and wardrobeFooting() then
            w.stage="permitted";w.permitAt=now
            vise.events.emit(wardrobePermit,true)
            log("Wardrobe: permitted native controller on verified footing")
        elseif now-w.since>=2 then
            -- No permit was sent. Preserve the pending state while transient
            -- native input/footing settles, then release without placement.
            w.stage="closing";w.closed=now
            log("Wardrobe: footing not confirmed before permit deadline")
        end
    elseif w.stage=="await" and now-w.since>3 then
        -- No permit was sent, so the bridge cannot invoke the controller.
        w.stage="closing";w.closed=now
        log("Wardrobe: no native permit; safely releasing reservation")
    elseif w.stage=="permitted" and now-w.permitAt>12 then
        w.stage="unconfirmed"
        log("Wardrobe: no start confirmation; recovery stays paused")
    elseif w.stage=="closing" then
        -- After closing, revalidate physical footing. If native code moved the
        -- player, release the session instead of forcing old recovery placement.
        local ped=player()
        local f,why
        if ped and w.rv and w.char==vise.native.call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0) then
            f,why=cabinFrame(w.rv,ped)
        else why="character or reserved RV changed" end
        if now-w.closed>.75 and f then
            -- Re-adopt using the current settled frame, not an old return point.
            -- No forced placement, including emergency return on this session.
            wardrobeHold=nil
            outside()
            if adoptSeatTransfer({h=w.rv,ped=ped},f,now) then
                show("Cabin resumed","Native wardrobe closed; footing verified.")
            else show("Wardrobe closed","Press Ctrl+Shift+8 while standing in the aisle.") end
        elseif now-w.closed>8 then
            log("Wardrobe return footing refused: "..tostring(why))
            wardrobeHold=nil
            outside()
            show("Wardrobe closed","If still inside, stand still and press Ctrl+Shift+8 to recover.")
        end
    elseif w.stage=="unconfirmed" then
        -- Only use after manually closing the native screen; never place player.
        if vise.input.is_down("CTRL") and vise.input.just_pressed("END") then
            wardrobeHold=nil
            outside()
            show("Wardrobe safety reset","No player movement. Restart before another wardrobe test.")
        end
    end
    return true
end
-- Reuse the physical checks from Ctrl+Shift+8. No placement or task changes.
local function resumeCabin(now)
    local c=cabinLink
    if not c then return false end
    if phase~="outside" or trial or watch or motion or wardrobeHold or facilityHold or bedRecovery then
        cabinLink=nil
        return false
    end
    if now<(c.next or 0) or now<suppressUntil or not vise.native.available() then return false end
    c.next=now+.16
    c.expires=c.expires or now+45
    if now>=c.expires then cabinLink=nil;return false end
    local ped=player()
    if not ped or (c.ped and c.ped~=ped) or inVehicle(ped)~=false then
        if c.ped then cabinLink=nil end
        return false
    end
    local ok,mission=pcall(vise.story.is_mission_active)
    local p=position(ped)
    if not ok or mission~=false or not p or not readyPed(ped) or speed(ped)>.08 then
        c.still=nil
        return false
    end
    local rv=c.rv or vise.native.call("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
    local f=cabinFrame(rv,ped)
    if not f and not c.rv then
        f=Fleet.nearby(p,function(candidate)
            local found=cabinFrame(candidate,ped)
            if found then rv=candidate;return found end
        end)
    end
    if not f or scenarioBusy(ped)~=false or phoneBusy(ped)~=false then c.still=nil;return false end
    if c.ref and dist(c.ref,f.p)>.15 then cabinLink=nil;return false end
    if not c.still or now-c.still.last>.50 or dist(c.still.p,p)>.07 then
        c.rv,c.ped,c.ref=rv,ped,c.ref or f.p
        c.still={p=p,at=now,last=now}
        return false
    end
    c.still.last=now
    if now-c.still.at<.30 then return false end
    if not adoptSeatTransfer({h=rv,ped=ped},f,now) then return false end
    log("Cabin prompts restored automatically on verified footing")
    return true
end
-- The Moocher has an independent driver door. Reserve only INPUT_ENTER
-- at the side prompt, before a native boarding task can take the driver seat.
do
    local enterId,fadeEnd=nil,0
    local function blockEntry()
        enterId=enterId or vise.joaat("INPUT_ENTER")
        local result,err=vise.native.call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,enterId,true)
        return result~=false and not err
    end
    function Moocher.release()
        -- A held entry button must not start a second trip to the wheel.
        if not Moocher.held then return end
        if phase=="inside" and rig==Moocher.held and vise.native.available()
            and player()==rig.ped and inVehicle(rig.ped)==false
            and (vise.input.pad_is_down("TRIANGLE") or vise.input.is_down("F")) then
            blockEntry()
        else Moocher.held=nil end
    end
    local function allowed(q)
        local h,ped=rig.h,rig.ped
        if P.id~="moocher" or not nearSide(q) or q.x<P.entry.watchMin
            or q.y<P.entry.prompt[3] or q.y>P.entry.prompt[4] or dist(q,P.entry.anchor)>P.entry.radius
            or vise.story.is_mission_active()~=false or not brakeConfirmed(h) or locked()
            or not readyPed(ped) or speed(ped)>.08 or vehicle(ped)~=ZERO
            or scenarioBusy(ped)~=false or phoneBusy(ped)~=false
            or vise.native.call("TASK::IS_PED_WALKING","h->b",ped)~=false
            or vise.native.call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)~=true
            or vise.native.call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)~=ZERO then return false end
        local w={h=h,count=P.doors.count,doors={}}
        for i,id in ipairs(P.doors.panels) do
            local angle=vise.native.call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",h,id)
            if not finite(angle) or angle<0 then return false end
            w.doors[i]={id=id,value=angle}
        end
        return safeLayout(w,true)
    end
    function Moocher.offer(now,p,q,key)
        if not allowed(q) then return end
        local w,h=vise.ui.viewport_size()
        if not finite(w) or not finite(h) or w<=0 or h<=0 or not blockEntry() then return end
        Moocher.prompt=seatHint
        if not (key or vise.input.just_pressed("F") or vise.input.pad_just_pressed("TRIANGLE")) then return end
        Moocher.prompt=nil
        Moocher.pending={side=true,h=rig.h,ped=rig.ped,exteriorPoint=p,at=now}
        log("Moocher side request "..describe(p))
    end
    local function finish(now,reason)
        local t=Moocher.pending
        Moocher.pending=nil
        if t.covered then fadeEnd=now+.20 end
        if reason then
            log("Moocher side stopped: "..reason)
            outside()
            if t.placed then cabinLink={rv=t.h,ped=t.ped,ref=t.ref,expires=now+8} end
        end
    end
    function Moocher.step(now,emergency)
        local t=Moocher.pending
        if emergency or not vise.native.available() or phase~="outside" or not rig or t.h~=rig.h
            or t.ped~=rig.ped or not stable() or not brakeConfirmed(t.h) or locked()
            or vise.story.is_mission_active()~=false or inVehicle(t.ped)~=false or vehicle(t.ped)~=ZERO
            or vise.native.call("PED::IS_PED_GETTING_INTO_A_VEHICLE","h->b",t.ped)~=false then
            return finish(now,"entry cancelled or state changed")
        end
        local p=position(t.ped)
        if not p or not blockEntry() then return finish(now,"position or input unavailable") end
        if not t.placed then
            if now-t.at>.85 or dist(t.exteriorPoint,p)>.12 then return finish(now,"moved or fade timed out") end
            if not t.covered or now-t.covered>.20 then return end
            if not allowed(relative(p)) then return finish(now,"door or occupant changed") end
            local f=frame(t.h,t.ped)
            if not f or dist(f.p,rig.p)>.08 then return finish(now,"vehicle shifted") end
            local target=landing(f)
            -- The measured Moocher walking root is 0.22 m higher than the Trotter.
            target.z=target.z+.22
            t.placed,t.ref=now,f.p
            local result,err=vise.native.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",
                t.ped,target.x,target.y,target.z,false,false,false,0.0)
            if result==false or err then return finish(now,"placement failed") end
            return
        end
        if now-t.placed>1.75 then return finish(now,"footing unconfirmed "..describe(p)) end
        local f=cabinFrame(t.h,t.ped)
        if not f or not Fleet.inside(relative(p),P.entry.settled) then t.still=nil;return end
        if not t.still or dist(t.still.p,p)>.055 then t.still={at=now,p=p};return end
        if now-t.still.at<.30 then return end
        if not adoptSeatTransfer(t,f,now) then return finish(now,"cabin unavailable") end
        Moocher.held=rig
        finish(now)
    end
    function Moocher.draw(now)
        local t=Moocher.pending
        if Moocher.prompt then Hint.fallback();return true end
        if not t and now>=fadeEnd then return false end
        local w,h=vise.ui.viewport_size()
        if not finite(w) or not finite(h) or w<=0 or h<=0 then return false end
        local alpha=t and math.min(1,(now-t.at)/.16) or math.min(1,(fadeEnd-now)/.20)
        vise.ui.draw_rect(0,0,w,h,0,0,0,alpha,0)
        if t and alpha>=.99 then t.covered=now end
        return true
    end
end
local function tick()
    local now=vise.time.clock()
    Moocher.prompt=nil
    if Moocher.pending then return Moocher.step(now,vise.input.just_pressed("END")) end
    Moocher.release()
    if facilityTick(now) then return end
    if bedRecoveryTick(now) then return end
    if wardrobeTick(now) then return end
    if vise.input.is_down("CTRL") and vise.input.is_down("SHIFT") and vise.input.just_pressed("8") then
        return recoverCabin(now)
    end
    local emergency=vise.input.just_pressed("END")
    if emergency then cabinLink=nil end
    local action=vise.input.just_pressed(ACTION)
    local calibrate=vise.input.just_pressed("LBRACKET")
    local doors=vise.input.just_pressed("SLASH")
    local modified=vise.input.is_down("CTRL") or vise.input.is_down("SHIFT") or vise.input.is_down("ALT")
    -- Observe the native exit only while the main session is idle/outside.
    -- No controller injection; the native Triangle action begins the rise.
    if CONTEXT_ENTRY and CONTEXT_SEAT_TRANSFER then
        local eligible=phase=="outside" and not trial and not watch and not motion
            and vise.native.available()
        if SeatTransfer.step(now,eligible,emergency) then return end
    end
    if cabinLink and not action and not doors and not calibrate and not modified and resumeCabin(now) then return end
    if emergency and vise.input.is_down("CTRL") then
        if not vise.native.available() then return show("Reset not available","Native bridge unavailable.") end
        if watch or motion then return show("Reset not available","Finish active boarding or door test. Ctrl+End never moves the player.") end
        if not trial then return show("No active cabin session","/ begins a new entry.") end
        if not outsideReset(true) then
            show("Reset not confirmed","Stand on ground, clear of the RV; then Ctrl+End.")
        end
        return
    end
    if trial and motion and motion.manualExit and phase=="inside" then
        local ok,err=pcall(descent,now,action and not modified,emergency)
        if not ok and motion then
            log("StepDown error: "..tostring(err))
            haltDescent(motion,"read error")
        end
        return
    end
    if watch then
        if not vise.native.available() then return stopWatch(now,"bridge unavailable") end
        if watch.fired then
            if emergency then watch.recover=true watch.nextAt=now end
        elseif emergency or (not modified and (action or doors)) then return stopWatch(now,"cancelled")
        elseif not watch.base and not modified and not calibrate and not vise.input.just_pressed("COMMA")
            and not vise.input.just_pressed("PERIOD") and vise.input.just_pressed("HOME") then
            watch.arm=true
            watch.nextAt=now
        end
        return sampleWatch(now)
    end
    if not vise.native.available() then
        abandon("bridge unavailable")
        if trial then
            if phase~="pending" then show("Return pending","Waiting for the native bridge.") end
            phase,trial.retryAt="pending",now
        else dismiss() end
        return
    end
    if emergency then
        if phase=="verify" then abandon("End") return end
        if trial then return restore("End") end
        if motion then return cancelDoor("End") end
        return
    end
    if phase=="outside" and motion then return doorCall(animate,now) end
    local request
    if not modified and not emergency and not action and not calibrate then
        local status=vise.input.just_pressed("HOME")
        local wardrobe=vise.input.just_pressed("COMMA")
        local storage=vise.input.just_pressed("PERIOD")
        if doors then
            if not status and not wardrobe and not storage then
                request=phase=="inside" and "descent" or "doors"
            end
        elseif status and not wardrobe and not storage then request="status"
        elseif wardrobe and not status and not storage then request="wardrobe"
        elseif storage and not status and not wardrobe then request="storage" end
    end
    if phase=="pending" then
        if CONTEXT_ENTRY and trial and rig and player()==rig.ped and inVehicle(rig.ped)==true then
            log("SESSION RESET seated during recovery; normal controls, no placement")
            outside()
            return show("Vehicle seating detected","Previous cabin session cleared without movement.")
        end
        if outsideReset(false) then return end
        if trial.tries<4 and now>=trial.retryAt then restore("retry") end
    elseif phase=="verify" then
        if now>=deadline then verify() end
    elseif phase=="inside" then
        observe(now,action and not modified,request)
    elseif now>=suppressUntil then
        if doors and request~="doors" then return end
        scan(now,action and not modified,calibrate and not modified,request=="status",request=="doors")
    end
end
vise.on_tick(function()
    local ok,err=pcall(tick)
    Hint.update(ok and not wardrobeHold and not facilityHold and (Moocher.prompt or SeatTransfer.prompt()) or nil)
    if ok then return end
    log("Tick error: "..tostring(err))
    Moocher.pending,Moocher.prompt=nil,nil
    if facilityHold then facilityHold=nil;bedRecovery=nil;outside();return end
    if bedRecovery then bedRecovery=nil end
    if wardrobeHold then wardrobeHold.stage="unconfirmed";return end
    watch=nil
    if not trial then
        outside()
        nextTick=vise.time.clock()+4
        return show("Interaction paused","Check [RH6] in vise.log")
    end
    if trial.tries<4 and pcall(restore,"runtime error") then return end
    phase="pending"
    trial.retryAt=vise.time.clock()+0.5
    show("Return unconfirmed. End retries.","Check original character and clear the exit area.")
end)
vise.on_unload(function(reason)
    SeatTransfer.unload()
    if reason=="shutdown" then return end
    if wardrobeHold or facilityHold then clearPrompt();return end
    if watch then stopWatch(vise.time.clock(),"unload") end
    if motion and motion.manualExit then
        stopDescent("unload")
        return
    end
    abandon("unload")
    if trial then pcall(restore,"unload") end
    clearPrompt()
end)
vise.ui.on_hud(function()
    if facilityHold then
        local w=facilityHold
        local now=vise.time.clock()
        local ok,vw,vh=pcall(vise.ui.viewport_size)
        if not ok or not finite(vw) or not finite(vh) or vw<=0 or vh<=0 then return end
        local alpha=0
        if w.stage=="cover_exit" then alpha=math.min(1,(now-w.when)/.16)
        elseif w.stage=="cover_entry" then alpha=math.min(1,(now-w.when)/.35)
        elseif w.stage=="enter_wait" or w.stage=="wake_wait" or w.stage=="settle" then alpha=1
        elseif w.stage=="resting" or w.stage=="reveal" then alpha=math.max(0,1-(now-w.when)/.35) end
        if alpha>0 then
            vise.ui.draw_rect(0,0,vw,vh,0,0,0,alpha,0)
            if alpha>=.99 then w.coveredAt=now end
        end
        return
    end
    if wardrobeHold then
        if wardrobeHold.stage=="unconfirmed" then
            Hint.line("Close wardrobe, then Ctrl+End. Restart before retrying.",3,false,true)
        end
        return
    end
    if Moocher.draw(vise.time.clock()) then return end
    if CONTEXT_ENTRY and CONTEXT_SEAT_TRANSFER and SeatTransfer.draw() then return end
    local now=vise.time.clock()
    if now<warningUntil then
        Hint.line("Check the door. If inside, press End to return.",4.4,false,true)
    end
    if now<surveyUntil and (phase=="outside" or phase=="inside") then
        Hint.line(surveyText,3.3,false)
        return
    end
    -- Let the existing native entrance and exit prompts stand on their own.
    if title==P.name.."  |  Cabin" or title==P.name.."  |  Normal vehicle entry"
        or title=="Off the Grid 0.14.34  |  Facility controls" then return end
    if trial and trial.walkIn then return end
    if not trial and now>expires then return end
    Hint.line(title,3.2,false)
    Hint.line(detail,2.2,false)
end)
show("Off the Grid 0.14.34  |  Facility controls", "Ctrl+Shift+8 in a parked RV aisle restores cabin controls.")
