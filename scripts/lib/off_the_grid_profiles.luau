-- Shared profile registry. No per-player or per-vehicle state lives here.
-- Register new calibrated modules below, one require per model.
local definitions={
    (require("off_the_grid_trotter")),
}
-- Shared starting dimensions only. No table or save namespace is shared.
local function copy(value)
    if type(value)~="table" then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
end
do
    local ok,model=pcall(function() return vise.mm3_64("moocher") end)
    if ok and type(model)=="string" and #model==18 and model:match("^0[xX]%x+$")
        and not model:match("^0[xX]0+$") and model:upper()~=definitions[1].model:upper() then
        local p=copy(definitions[1])
        p.id,p.name,p.model="moocher","Moocher",model
        p.seed="trotter"
        p.bed.fadeOnly=true
        p.doors={driver=0,side=2,count=3,panels={0,2,4}}
        -- The rear is an interaction point. Panel 4 isn't a trunk.
        p.rear.direct=true
        p.rear.z=-.05
        -- Moocher side entry, measured on the 0/2/4 layout. The walking
        -- root starts around -0.05, crosses X=0.8 at Z=0.83 and reaches
        -- Z=1.08 as the character turns forward into the aisle.
        p.entry.anchor.z=-.05
        p.entry.openZ=.06
        p.entry.step={1,1.60,.10,.56}
        p.entry.rise={.32,.88,.73,1.00}
        p.entry.capture={-.21,.10,.65,1.22,1.00,1.16}
        p.entry.settled[6]=1.20
        -- Keep the upper part of the aisle and doorway reachable after
        -- the native climb releases. No change to seat or furniture poses.
        p.cabin.aisle[6],p.cabin.doorSafe[6],p.cabin.facilities[6]=1.20,1.20,1.20
        -- The shared rear footing check also gates bed entry. Measured at
        -- 1.16 by the mattress and 1.15 at the rear aisle return point.
        p.cabin.wardrobe[6],p.cabin.recovery[6]=p.cabin.aisle[6],p.cabin.aisle[6]
        p.bed.wake.z,p.bed.wakeHigh=1.15,p.cabin.aisle[6]
        p.exit.aisle[6],p.exit.stairs[6],p.exit.step[4]=1.20,1.20,1.05
        p.exit.front[6],p.exit.doorway[6]=1.20,1.20
        -- Use the native driver's exit. It need not pass the Trotter aisle.
        p.features.seatTransfer=false
        p.features.nativeWardrobe=false
        p.hull.halfWidth,p.hull.halfLength=1.85,8
        p.search,p.cabinRadius=10,9
        p.rear.radius,p.rear.minY=10,-9.6
        definitions[#definitions+1]=p
    end
end
local Fleet={list={},byModel={},byId={}}

-- Name passed to the native hand task, then the label in the game list.
-- Both full-size fridges and the Journey cooler use these same servings.
Fleet.foods={
    {"Sandwich","Sandwich"},
    {"Apple","Apple"},
    {"Fuel Tank Protein Bar","Fuel Tank Protein Bar"},
}
Fleet.drinks={
    {"Pindayho","Pindayho Beer"},
    {"eCola","eCola Soda"},
    {"Bottled Water","Rainé Water"},
}
local function number(x) return type(x)=="number" and math.abs(x)<math.huge end
function Fleet.inside(q,b)
    return q and number(q.x) and number(q.y) and q.x>=b[1] and q.x<=b[2]
        and q.y>=b[3] and q.y<=b[4] and (not b[5] or (number(q.z) and q.z>=b[5] and q.z<=b[6]))
end
function Fleet.pose(q,s)
    if type(q)~="table" or not Fleet.inside(q,s.limits) or (q.rot~=0 and q.rot~=1) then return false end
    local offset=q.offset
    if offset==nil and not s.maxRoot then offset=s.initial.offset end
    return number(offset) and offset>=s.low and offset<=s.high and q.z+offset>=s.minRoot
        and (not s.maxRoot or q.z+offset<=s.maxRoot)
end
-- Resolve the actual door list before allowing a live Moocher interaction.
-- The driver panel is observed only. Never substitute a front door for a
-- missing cabin door. Cache by layout to keep the active profile stable.
local layouts={}
local lastVehicle,lastTime,lastLayout
local function survey(p,h)
    local now=vise.time.clock()
    if h==lastVehicle and now>=lastTime and now-lastTime<1 then return lastLayout end
    local call=vise.native.call
    local count,err=call("VEHICLE::GET_NUMBER_OF_VEHICLE_DOORS","h->i32",h)
    if err or not number(count) or count<1 or count>6 or count%1~=0 then return end
    local present,ids={},{}
    for id=0,5 do
        local found,e=call("VEHICLE::_DOES_VEHICLE_HAVE_DOOR","h,i32->b",h,id)
        if e or type(found)~="boolean" then return end
        present[id]=found
        if found then ids[#ids+1]=id end
    end
    local key=count.."/"..table.concat(ids,",")
    if layouts[key]==nil then
        local valid=count==#ids and present[p.doors.driver] and present[p.doors.side]
        local resolved=false
        if valid then
            resolved=copy(p)
            resolved.doors.count,resolved.doors.panels=count,ids
        end
        layouts[key]=resolved
        vise.log("[RH Moocher] model="..p.model.." count/doors="..key..
            (valid and " cabin + rear options" or " unrecognized layout, native controls retained").." | profile 0.14.8")
    end
    lastVehicle,lastTime,lastLayout=h,now,layouts[key] or nil
    return lastLayout
end
function Fleet.get(hash,h)
    if type(hash)~="string" then return end
    local p=Fleet.byModel[string.upper(hash)]
    if p and h and p.id=="moocher" then return survey(p,h) end
    return p
end
-- The id names a model's calibration. An inventory id names one live RV's pantry.
-- These preserve the original keys. Neither is a permanent vehicle identifier.
function Fleet.key(p,part)
    return p.id.."_"..part.."_v1"
end
function Fleet.pantry(p,inventory)
    return Fleet.key(p,"pantry").."_"..tostring(inventory)
end
function Fleet.nearby(point,visit,rear)
    for _,p in ipairs(Fleet.list) do
        if not rear or p.features.rear then
            local radius=rear and p.rear.radius or p.search
            local ok,h=pcall(vise.native.call,"VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",
                point.x,point.y,point.z,radius,p.model,0)
            if ok and h then
                local found=visit(h)
                if found then return found end
            end
        end
    end
end
local function check(p)
    assert(type(p.id)=="string" and p.id:match("^[a-z][a-z0-9_]*$"),"invalid profile id")
    assert(type(p.model)=="string" and #p.model==18 and p.model:match("^0[xX]%x+$")
        and not p.model:match("^0[xX]0+$"),"invalid model hash")
    assert(not Fleet.byId[p.id] and not Fleet.get(p.model),"duplicate Off the Grid profile")
    assert(number(p.search) and p.search>=p.cabinRadius and p.cabinRadius>0,"bad search radius")
    local d,seen=p.doors,{}
    for i,id in ipairs(d.panels) do
        assert(number(id) and id%1==0 and id>=0 and id<=5 and not seen[id]
            and (i==1 or id>d.panels[i-1]),"door IDs must be unique and in ascending order")
        seen[id]=true
    end
    assert(p.features.side and p.hull.halfWidth>0 and p.hull.halfLength>0,"missing cabin geometry")
    assert(#d.panels==d.count and (not p.features.side or seen[d.side])
        and (not p.features.rear or (p.rear.direct and d.rear==nil)
            or (not p.rear.direct and seen[d.rear] and d.side~=d.rear)),"door layout mismatch")
    assert(Fleet.inside(p.entry.anchor,p.entry.side) and Fleet.inside(p.entry.inside,p.cabin.aisle)
        and Fleet.inside(p.entry.landing,p.entry.settled),"invalid entry anchors")
    for _,id in ipairs({"bed","dinette"}) do
        if p.features[id] then assert(Fleet.pose(p[id].initial,p[id]),"invalid "..id.." pose") end
    end
    if p.features.bed then assert(Fleet.inside(p.bed.wake,p.cabin.aisle),"invalid wake point") end
    if p.features.camp then
        assert(p.features.rear and #p.camp>0,"no camp layout")
        local roles={}
        for _,prop in ipairs(p.camp) do
            assert(type(prop.model)=="string" and number(prop.x) and number(prop.y)
                and number(prop.heading) and type(prop.kind)=="string","invalid camp prop")
            if prop.kind=="fire" or prop.kind=="cooler" then
                assert(not roles[prop.kind],"duplicate camp interaction")
                roles[prop.kind]=true
            end
        end
    end
end
for _,p in ipairs(definitions) do
    if p.enabled==true then
        check(p)
        Fleet.list[#Fleet.list+1]=p
        Fleet.byId[p.id]=p
        Fleet.byModel[string.upper(p.model)]=p
    end
end
assert(#Fleet.list>0,"No enabled Off the Grid profiles")
-- Match the actor before and after a completed action. Nothing is granted
-- for opening the menu, getting out of bed, or starting an animation.
local function query(n,s,...)
    local ok,v,err=pcall(vise.native.call,n,s,...)
    if ok and not err then return v end
    return nil
end
local function focus(ped)
    if query("PLAYER::IS_SPECIAL_ABILITY_ENABLED","h,i32->b",ped,0)==true then
        local n=query("PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER","h,i32->f32",ped,0)
        if number(n) and n>=0 then return n end
    end
    return nil
end
local function stamina(ped)
    local level=query("PED::_GET_PED_STAMINA","h->f32",ped)
    local limit=query("PED::_GET_PED_MAX_STAMINA","h->f32",ped)
    if number(level) and number(limit) and limit>0 and level>=0 then return level,limit end
end
function Fleet.meters(ped)
    if query("PLAYER::PLAYER_PED_ID","->h")~=ped then return "actor changed" end
    local value,limit=stamina(ped)
    return "health="..tostring(query("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)).." focus="..tostring(focus(ped))
        .." stamina="..tostring(value).."/"..tostring(limit)
end
function Fleet.restStart(ped,kind)
    local actor=query("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
    local value,limit=stamina(ped)
    return {ped=ped,kind=kind,actor=actor,stamina=value,limit=limit,focus=focus(ped),health=query("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)}
end
-- 0.16.1. One native safehouse wake sequence. The recorded stamina cap
-- increased even though stamina was already full. The later food health
-- boost was separate. Do not set any caps, refresh on tick or set story stats.
local function wakeCall(label,native,signature,...)
    local ok,result,err=pcall(vise.native.call,native,signature,...)
    if ok and result~=false and not err then return true end
    vise.log("[RH Rest] "..label.." unavailable "..tostring(err or result))
    return false
end
local function wake(ped,hp,cap,t)
    wakeCall("Blood clear","PED::CLEAR_PED_BLOOD_DAMAGE","h->",ped)
    local value,limit=stamina(ped)
    -- If the game has already raised the limit during sleep, leave that boost alone.
    local raised=t.limit and limit and limit>t.limit+.01
    local boost=raised and "already raised" or "unavailable"
    if value and not raised then
        if wakeCall("Sleep stamina boost","PLAYER::_SET_PLAYER_STAMINA_BOOST_ACTIVE","h,b,b->",ped,true,true) then
            boost="requested"
        end
    end
    -- Use the live cap, never copy a character-specific health target.
    if hp<cap and cap%1==0 then
        local zero="0x0000000000000000"
        wakeCall("Health refill","ENTITY::SET_ENTITY_HEALTH","h,i32,u64,u64,b,b->",ped,cap,zero,zero,false,false)
    end
    if not wakeCall("Stamina restore","PED::_RESTORE_PED_STAMINA","h,f32->",ped,1.0) then
        local current,maximum=stamina(ped)
        if current and current<maximum then
            wakeCall("Stamina fallback","PED::CHANGE_PED_STAMINA","h,f32->b",ped,maximum-current)
        end
    end
    local f=focus(ped)
    if f and (not t.focus or f<=t.focus+.001) then
        wakeCall("Wake Focus","PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER","h,i32,f32,b,b->",ped,0,1.0,false,true)
    end
    local _,after=stamina(ped)
    vise.log("[RH Rest] 0.16.1 wake stamina boost="..boost.." cap="..tostring(t.limit).." -> "..tostring(after))
end
function Fleet.restFinish(t)
    if not t or t.finished then return end
    t.finished=true
    local ped=t.ped
    if (t.kind~="sleep" and t.kind~="wash") or (t.actor~=0x072B3FF4 and t.actor~=0xD058819F)
        or query("PLAYER::PLAYER_PED_ID","->h")~=ped
        or query("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)~=t.actor
        or query("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false then return end
    local ok,active=pcall(vise.story.is_mission_active)
    if not ok or active~=false then return end
    local hp=query("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
    local cap=query("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",ped,false)
    if not number(hp) or not number(cap) or hp<=0 or cap<=0 then return end
    if t.kind=="sleep" then
        wake(ped,hp,cap,t)
    elseif t.focus then
        -- The sink trace had two unit changes, separated by a meter read.
        -- Do not latch a boost flag without a known expiration. Skip the
        -- replay if the meter already moved during the wash.
        local initial=focus(ped)
        if initial and math.abs(initial-t.focus)<.001 then
            for _=1,2 do
                local okStep,result,err=pcall(vise.native.call,"PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER",
                    "h,i32,f32,b,b->",ped,0,1.0,false,true)
                if not okStep or result==false or err then
                    vise.log("[RH Rest] Wash Focus change unconfirmed")
                    break
                end
                local after=focus(ped)
                if not after or after<=initial then break end
                initial=after
            end
        end
    end
    vise.log("[RH Rest] "..t.kind.." health="..tostring(t.health).." focus="..tostring(t.focus).." stamina="..tostring(t.stamina).." -> "..Fleet.meters(ped))
end
return Fleet
