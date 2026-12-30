-- Off the Grid 0.16.15 | Crazy Al's RV's | order and ownership controller
local Fleet=require("off_the_grid_profiles")
local UI=require("game_ui")
local PhoneApp=require("phone_app")
local cfg=require("off_the_grid_lots")
local api=vise.gameui
local phone=api.phone
local call=vise.native.call
local clock=vise.time.clock
local ZERO=string.rep(string.char(0),16)
local NAME="Crazy Al's RV's"
local tile,icon,app,view,guard,refresh,rendered
local homeEpoch,nextRegister=0,0
local function log(s) vise.log("[Crazy Al] "..tostring(s)) end
local function finite(n) return type(n)=="number" and math.abs(n)<math.huge end
local function integer(n) return finite(n) and n%1==0 end
local function point(x,y,z)
    if finite(x) and finite(y) and finite(z) and math.abs(x)<32768 and math.abs(y)<32768 and math.abs(z)<2700 then
        return {x=x,y=y,z=z}
    end
end
local function distance(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
local function copy(t)
    local v={}
    for k,a in pairs(t) do v[k]=a end
    return v
end
local function pos(h) return point(call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)) end
local function exists(h)
    return type(h)=="string" and h~=ZERO and vise.native.handle_valid(h)
        and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function player()
    if not vise.native.available() or vise.story.is_mission_active()~=false then return end
    local ped=call("PLAYER::PLAYER_PED_ID","->h")
    if not exists(ped) or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
        or call("CAMERA::IS_SCREEN_FADED_IN","->b")~=true then return end
    return ped,pos(ped)
end
local function character()
    local n=call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)
    if n==0x072B3FF4 or n==0xD058819F then return n end
end
local function driver(ped,h)
    return ped and h and call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)==h
        and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ped
end
local function inventory(h)
    local id=call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_VEHICLE","h->i32",h)
    if integer(id) and id~=0 and id~=-1 and call("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",id)==true
        and call("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",id)==h then return id end
    return 0
end

local function close()
    if view and tile and phone.overlay_set then pcall(phone.overlay_set,tile,false) end
    view=nil;rendered=false
    if app then app.visible=false end
end
-- Retain a small procedural fallback if the game cannot register the PNG.
local function picture()
    local ok,key=pcall(api.picture_load,"off_the_grid_crazy_als_icon.png","rolling_home_als")
    if ok and type(key)=="string" and #key>0 then return key end
    local pixels=buffer.create(64*64*4)
    for y=0,63 do
        for x=0,63 do
            local c=0xFF534418
            if (x-41)^2+(y-22)^2<225 then c=0xFF629DFF end
            if y>=43 then c=0xFF3A2D10 end
            if y>=49 and y<51 and x>=8 and x<55 then c=0xFF5699EA end
            if x>=7 and x<=46 and y>=21 and y<=43 or x>=46 and x<=55 and y>=28 and y<=43 and x-46<y-25 then
                c=0xFFE3F4FF
                if y>=25 and y<=32 and ((x>=11 and x<=21) or (x>=25 and x<=34) or (x>=39 and x<=43))
                    or x>=47 and y>=30 and y<=35 and x<53 then c=0xFF604621 end
                if y>=36 and y<=38 then c=0xFF3750E9 end
            end
            for _,cx in ipairs({17,46}) do
                local d=(x-cx)^2+(y-43)^2
                if d<=25 then c=d<6 and 0xFFD8F3FF or 0xFF2A2218 end
            end
            if (x-31.5)^2+(y-31.5)^2>810 then c=0 end
            buffer.writeu32(pixels,(y*64+x)*4,c)
        end
    end
    return api.picture_rgba("rolling_home_als",64,64,pixels)
end
local function money(n)
    local s=tostring(n)
    return "$"..s:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","")
end
local function page(id)
    view=id;guard=clock()+.26;refresh=true;rendered=false
    app.visible=true;app.selected=1
end
local function main() page("main") end

-- Only the calibrated Trotter participates in cabin and cabinet code.
-- The sale catalogue is independent of cabin profiles and the player's truck.
local entries,byId={},{}
local current,dispatch,previousList,pickupRoute
local function offerModel(group,id,name,price,length,width)
    local trailer=group=="Trailers"
    local profile=Fleet.byId[id] or {id=id,name=name,model=vise.mm3_64(id),
        hull={halfLength=length,halfWidth=width}}
    local item={group=group,id=id,name=name,price=price,trailer=trailer,profile=profile}
    assert(not byId[id])
    entries[#entries+1]=item
    byId[id]=item
end
offerModel("Motorhomes","trotter","1995 Trotter",cfg.price,7.25,1.74)
offerModel("Motorhomes","journey","1978 Journey",4500,7.25,1.8)
offerModel("Motorhomes","moocher","1983 Moocher",8500,8,1.85)
-- Towable camper. Keep the original model ID for existing paid orders.
offerModel("Trailers","voyager","Voyager camper",10000,7.25,1.8)
offerModel("Trailers","trailercar","Car trailer",2500,7.5,1.8)
offerModel("Trailers","trailermotorbike","Motorcycle trailer",1250,4.6,1.6)
offerModel("Trailers","trailersmall","Small utility",750,4,1.55)
offerModel("Trailers","trailerbox","Box trailer",2000,6.5,1.8)
offerModel("Trailers","trailerboats1","Boat trailer",1750,7.5,1.8)
offerModel("Trailers","trailergooseneck","Gooseneck",4000,9,1.9)

-- Keep v1 Trotter saves readable in both directions. Pack all other orders
-- under one new name because VISE limits the number shared by all mods.
local LEGACY="Rolling Home RV order v1"
local GARAGE="Rolling Home fleet v1"
local garage,garageGen,garageBad,checked
local function readOrder(id)
    if id=="trotter" then return api.save_get(LEGACY) end
    if not checked then
        local g,payload,why=api.save_get(GARAGE)
        if not integer(g) or why=="not_read" then return false end
        if garageGen~=g then
            local nextData={}
            local valid=payload==nil or (type(payload)=="string" and payload:sub(1,3)=="F1\n")
            if valid and payload then
                local total=3
                for line in payload:sub(4):gmatch("([^\n]+)\n") do
                    local key=line:match("^1|([a-z0-9_]+)|")
                    if not key or not byId[key] or key=="trotter" or nextData[key] then valid=false;break end
                    nextData[key]=line
                    total=total+#line+1
                end
                valid=valid and total==#payload
            end
            garage,garageGen,garageBad=nextData,g,not valid
        end
        checked=true
    end
    if garageBad then return garageGen,"invalid" end
    return garageGen,garage[id]
end
local function writeOrder(id,g,payload)
    if id=="trotter" then return api.save_set(LEGACY,g,payload) end
    if garageBad or not checked or not garage or garageGen~=g then return false end
    local nextData=copy(garage)
    nextData[id]=payload
    if payload=="empty" then nextData[id]=nil end
    local rows={"F1"}
    for _,item in ipairs(entries) do
        local line=nextData[item.id]
        if line then rows[#rows+1]=line end
    end
    local out=table.concat(rows,"\n").."\n"
    if #out>4096 or api.save_set(GARAGE,g,out)~=true then return false end
    garage=nextData
    return true
end

local function catalog()
    current=nil
    page("catalog")
end
local function browse(group)
    current=nil
    page(group)
end
local function back()
    if view=="catalog" then close()
    elseif not current then catalog()
    elseif view=="main" then browse(previousList or current.group)
    elseif view=="checkout" then page("lots")
    else main() end
end

-- Each model has its own receipt, position, marker and pending request.
-- Share a single dispatch queue so two orders never target one parking spot.
local function bind(item)
    local trailer,listing=item.trailer,item.profile
    local label=trailer and "trailer" or "RV"
    local selectedLot=1
    local gen,record,unit,task,blip,blipPoint
    local blipHandle,returning,routeAdjusted,heldQuote,coordinateOnly
    local warnedNearby=false
    local unavailable=true
    local fault,status,unread="",nil,nil
    local nearAt,trackAt,blockedUntil=0,0,0
    local seatAt=0
    local recoveryUntil,deliver=0,false
    local parking,collection,heldUnit
    local proposedHome,automaticHome
    local camper=not trailer or item.id=="voyager"
    local boatRack=item.id=="trailerboats1"
    -- Read only the current story generation. The fleet owns the linkage.
    local function loadedRack()
        if not boatRack or not record or record.phase~="owned" then return false end
        local ok,g,s,err=pcall(api.save_get,"Fishing Leonida fleet 1")
        if not ok or err or g~=gen then return true end
        if s==nil or s=="" then return false end
        if type(s)~="string" or not s:match("^B[123]") then return true end
        return s:find(",T:"..tostring(record.receipt)..":",1,true)~=nil
    end
    local function stored() return record and record.phase=="stored" end
    local function owned() return record and (record.phase=="owned" or stored()) end
    local function notify(s)
        status=s;log(item.name.." / "..s)
        -- Native hints can take input while the player's vehicle keeps moving.
        -- Keep just the latest update per listing. Never open UI on arrival.
        if view and current==item then
            unread=nil
            if view=="main" then refresh=true end
        else
            unread=s
        end
    end

    local function matches(h,profile)
        if not exists(h) then return false end
        local id=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
        return type(id)=="string" and string.upper(id)==string.upper(profile.model)
    end
    local function stable(h)
        local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
        return finite(speed) and math.abs(speed)<.12 and
            ((trailer and call("ENTITY::IS_ENTITY_IN_AIR","h->b",h)==false)
            or (not trailer and call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS","h->b",h)==true))
            and call("ENTITY::IS_ENTITY_IN_WATER","h->b",h)==false
            and call("ENTITY::IS_ENTITY_DEAD","h->b",h)==false
    end
    -- A slot contains one order. Only serializable values go in the story save.
    -- The runtime handle never survives a script reload or a story load.
    local function encode(r)
        if not r then return "empty" end
        local a={ "1",r.model,r.phase,r.lot,tostring(r.buyer),tostring(r.price),tostring(r.before),
            string.format("%.3f",r.x),string.format("%.3f",r.y),string.format("%.3f",r.z),
            string.format("%.6f",r.heading),tostring(r.inv),tostring(r.receipt)}
        for _,name in ipairs(cfg.stock) do a[#a+1]=tostring(r.stock[name] or 0) end
        return table.concat(a,"|")
    end
    local function decode(s)
        if s==nil or s=="empty" then return nil,true end
        if type(s)~="string" then return end
        local a={}
        for value in (s.."|"):gmatch("([^|]*)|") do a[#a+1]=value end
        if #a~=13+#cfg.stock or a[1]~="1" or a[2]~=item.id or not cfg.byId[a[4]]
            or not ({billing=true,ordered=true,delivered=true,owned=true,stored=camper})[a[3]] then return end
        local r=point(tonumber(a[8]),tonumber(a[9]),tonumber(a[10]))
        if not r then return end
        r.model,r.phase,r.lot=a[2],a[3],a[4]
        r.buyer,r.price,r.before=tonumber(a[5]),tonumber(a[6]),tonumber(a[7])
        r.heading,r.inv,r.receipt=tonumber(a[11]),tonumber(a[12]),tonumber(a[13])
        if not integer(r.buyer) or not integer(r.price) or r.price<0 or r.price>999999999 or not integer(r.before)
            or r.before<r.price or not finite(r.heading) or math.abs(r.heading)>7
            or not integer(r.inv) or not integer(r.receipt) then return end
        r.stock={}
        for i,name in ipairs(cfg.stock) do
            local count=tonumber(a[13+i])
            if not integer(count) or count<0 or count>24 then return end
            r.stock[name]=count
        end
        return r,true
    end
    local function save(r)
        if unavailable or not gen or fault~="" then return false end
        local ok,done=pcall(writeOrder,item.id,gen,encode(r))
        if not ok or done~=true then log("Story save refused update");return false end
        record=r
        refresh=true
        return true
    end
    local function removeMarker()
        if blip then pcall(UI.remove_blip,blip) end
        blip=nil;blipPoint=nil;blipHandle=nil
    end
    local function marker(at,h)
        if not at then return removeMarker() end
        if not trailer or coordinateOnly==h then h=nil end
        if h and blipHandle==h then return end
        if not blipHandle and blipPoint and distance(blipPoint,at)<(trailer and .75 or 6) and not h then return end
        removeMarker()
        if h then
            local ok,id=pcall(UI.blip,{entity=h,text=item.name,scale=.85})
            if ok and integer(id) and id>0 then blip,blipHandle=id,h;return end
            coordinateOnly=h
        end
        local ok,id=pcall(UI.blip,{coords=at,text=item.name,scale=.85})
        if ok and integer(id) and id>0 then blip,blipPoint=id,at end
    end
    local function route(at)
        local ok,done=pcall(UI.map.destination.set_coords,at)
        if not ok or not done then return notify("GPS unavailable") end
        -- The game has one shared destination. Another purchase or a manual
        -- waypoint must survive collection of a different vehicle.
        pickupRoute={item=item,receipt=record.receipt,gen=gen,x=at.x,y=at.y}
        notify("Route set")
        return true
    end
    local function clearPickupRoute(prior)
        local target=pickupRoute
        if target then
            if target.item~=item or target.receipt~=prior.receipt or target.gen~=gen then return end
            pickupRoute=nil
        end
        local gps=UI.map.destination
        local ok,at=pcall(gps.get)
        if not ok or type(at)~="table" or not finite(at.x) or not finite(at.y) then return end
        if target then
            if distance(at,target)>.75 then return end
        else
            -- A pre-update pickup can retain the old lot pin across reloads.
            -- Only accept the exact saved delivery or lot coordinates here.
            if distance(at,cfg.byId[prior.lot])>.05 and distance(at,prior)>.05 then return end
        end
        local ran,off=pcall(gps.clear)
        log(ran and off and "Pickup GPS cleared" or "Pickup GPS clear unavailable")
    end
    -- Move only the route we set. A subsequent waypoint belongs to the player.
    local function refineRoute(at)
        local r=pickupRoute
        if not trailer or record.phase~="delivered" or not r or r.item~=item
            or r.gen~=gen or r.receipt~=record.receipt or distance(r,at)<.75 then return end
        local gps=UI.map.destination
        local ok,q=pcall(gps.get)
        if not ok or type(q)~="table" or not finite(q.x) or not finite(q.y) or distance(q,r)>.75 then return end
        local sent,done=pcall(gps.set_coords,at)
        if sent and done then r.x,r.y=at.x,at.y end
    end
    local function release()
        if dispatch==item then dispatch=nil end
        if task then pcall(call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",task.profile.model) end
        task=nil
    end
    local function sync()
        local ok,g,payload,reason=pcall(readOrder,item.id)
        if not ok or not integer(g) or reason=="not_read" then
            if not unavailable then close() end
            unavailable=true;return false
        end
        if unavailable then refresh=true end
        if g~=gen then
            close();release();removeMarker();trackAt=0;warnedNearby=false
            if pickupRoute and pickupRoute.item==item then pickupRoute=nil end
            seatAt=0;collection=nil;heldUnit=nil
            returning,routeAdjusted,heldQuote,coordinateOnly=nil,nil,nil,nil
            proposedHome,automaticHome=nil,false
            unit=nil;gen=g;fault="";status=nil;unread=nil;blockedUntil=0;deliver=false;nearAt=clock()+5;recoveryUntil=clock()+8
            local valid
            record,valid=decode(payload)
            -- Restore motorhomes and the boat rack once per story load.
            -- Losing sight of a live vehicle during play never arms a respawn.
            parking=nil
            if valid and owned() and not stored() and (not trailer or boatRack) then
                parking={}
                log(string.format("%s saved parking %.2f %.2f %.2f heading %.3f",item.name,record.x,record.y,record.z,record.heading))
            end
            if not valid then fault="Order data unavailable"
            elseif record and record.phase=="billing" then fault="Payment needs review" end
            log(item.name.." story loaded: "..(record and record.phase or "no order"))
        end
        unavailable=false
        return fault==""
    end
    local function cash(delta)
        local ok,n=pcall(call,"VISE::_ADD_CASH","u32,i64->i64",cfg.account,delta)
        if ok and n==-1 then return nil,"declined" end
        if ok and integer(n) and n>=0 and n<=999999999 then return n end
    end
    local function purchase(lot,buyer,expectedGen)
        if gen~=expectedGen then return notify("Order expired") end
        if not sync() or gen~=expectedGen or record or not player() or not buyer or buyer~=character() then return notify("Order unavailable") end
        local price=item.price
        if not integer(price) or price<0 or price>999999999 or not listing then return notify("Listing unavailable") end
        if not vise.native.resolve("VISE::_CREATE_VEHICLE")
            or call("STREAMING::IS_MODEL_VALID","u64->b",listing.model)~=true then
            return notify("Delivery unavailable")
        end
        local before=price==0 and 0 or cash(0)
        if not before then return notify("Balance unavailable") end
        if before<price then return notify("Not enough in "..cfg.accountName) end
        local r={model=item.id,phase="billing",lot=lot.id,price=price,buyer=buyer,before=before,
            x=lot.x,y=lot.y,z=lot.z,heading=0,inv=0,receipt=math.floor(clock()*1000)%1000000000,stock={}}
        if not save(r) then return notify("Order unavailable") end
        -- Persist intent first. Never repeat a debit when the native's result is ambiguous.
        local after,why=before,nil
        if price>0 then after,why=cash(-price) end
        if after~=before-price then
            if (after==before or why=="declined") and save(nil) then return notify("Payment declined") end
            fault="Payment needs review";return notify(fault)
        end
        local paid=copy(r);paid.phase="ordered"
        if not save(paid) then
            local ok,latestGen=pcall(api.save_get,item.id=="trotter" and LEGACY or GARAGE)
            if ok and latestGen==gen and character()==buyer and (price==0 or (cash(0)==after and cash(price)==before)) then
                if save(nil) then return notify("Order cancelled. No charge") end
            end
            fault="Payment needs review";return notify(fault)
        end
        route(lot);notify("Pickup: "..lot.name)
    end

    -- Search only near the streamed destination. Each tick examines one candidate.
    -- Never clear the world, evict a driver, warp the player or delete a vehicle.
    local function ground(x,y,high)
        local out=buffer.create(4)
        if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,u64->b",x,y,high,out,0)~=true then return end
        local z=buffer.readf32(out,0)
        if not finite(z) or z<high-13 or z>high-1 then return end
        local water=call("WATER::GET_WATER_HEIGHT_NO_WAVES","v3,buf->b",x,y,z+2,out)
        if water==nil or (water and buffer.readf32(out,0)>=z-.12) then return end
        return z
    end
    -- A driveway can be a collision surface above the terrain. Use a short
    -- downward map probe if the ground native misses or sees a roof below us.
    local function surfaceRay(x,y,reference)
        local id=call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
            "v3,v3,i32,h,i32->i32",x,y,reference+.6,x,y,reference-1.65,1,ZERO,7)
        if not finite(id) or id==0 then return end
        local hit,p,n,h=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
        if call("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",id,hit,p,n,h,false)~=2
            or buffer.readu8(hit,0)~=1 then return end
        local z,up=buffer.readf32(p,8),buffer.readf32(n,8)
        if finite(up) and up>.93 and finite(z) and z>=reference-1.6 and z<=reference+.15 then return z end
    end
    local function parkingGround(x,y,reference)
        local groundZ,normal=buffer.create(16),buffer.create(16)
        local z,last
        for _,height in ipairs({1,2,5,15}) do
            local ok,hit=pcall(call,"MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",
                x,y,reference+height,groundZ,normal)
            if not ok or hit~=true then
                hit=call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,u64->b",x,y,reference+height,groundZ,0)
            end
            if hit==true then
                local floor=buffer.readf32(groundZ,0)
                if finite(floor) then
                    last=floor
                    if floor>=reference-1.6 and floor<=reference+.15 then z=floor;break end
                end
            end
        end
        if not z then
            local ok,ray=pcall(surfaceRay,x,y,reference)
            if ok then z=ray end
        end
        if not z then
            if last then return nil,string.format("ground %.2f vs saved %.2f",last,reference) end
            return nil,"no ground collision"
        end
        local level=buffer.create(16)
        local wet=call("WATER::GET_WATER_HEIGHT_NO_WAVES","v3,buf->b",x,y,z+1,level)
        if wet==nil then wet=call("WATER::GET_WATER_HEIGHT","v3,buf->b",x,y,z+1,level) end
        if wet~=false then
            local w=buffer.readf32(level,0)
            if wet~=true or not finite(w) then return nil,"water query unavailable" end
            if w>=z-.12 then return nil,string.format("water %.2f vs ground %.2f",w,z) end
        end
        return z
    end
    local function find(at,p,radius)
        if trailer then
            local clear=false
            for _,flags in ipairs({0,70,127}) do
                local ok,h,err=pcall(call,"VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",at.x,at.y,at.z,radius,p.model,flags)
                if ok and not err and h==ZERO then clear=true
                elseif ok and not err and matches(h,p) then return h,true end
            end
            return nil,clear
        end
        local h,err=call("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",at.x,at.y,at.z,radius,p.model,0)
        if err or type(h)~="string" then return nil,false end
        if h==ZERO then return nil,true end
        if not matches(h,p) then return nil,false end
        return h,true
    end
    -- Read actual bumper extents, since cabin search radii include walk-up space.
    local function body(model)
        local lo,hi=buffer.create(16),buffer.create(16)
        local _,err=call("MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",model,lo,hi)
        if err then return end
        local l,r=buffer.readf32(lo,0),buffer.readf32(hi,0)
        local back,front=buffer.readf32(lo,4),buffer.readf32(hi,4)
        if finite(l) and finite(r) and finite(back) and finite(front)
            and l<-.8 and r>.8 and r-l<4.6 and back< -1 and front>1
            and front-back>4 and front-back<18 then
            local low,high=buffer.readf32(lo,8),buffer.readf32(hi,8)
            local height=finite(low) and finite(high) and high-low or 0
            return back,front,math.max(-l,r),height>2 and height<5 and height or 3.6
        end
    end
    -- A broad query may count a driveway, kerb, or scenery just beyond a
    -- bumper. Confirm suspected hits in vehicle coordinates above the floor.
    -- Every ray must complete. Never treat a failed query as an empty space.
    local function footprint(x,y,z,fx,fy,back,front,width,height)
        local hits,ends,normals,entities=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
        local function ray(u,v,a,r,f,b)
            local id=call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
                "v3,v3,i32,h,i32->i32",x+u*fy+v*fx,y-u*fx+v*fy,z+a,
                x+r*fy+f*fx,y-r*fx+f*fy,z+b,31,ZERO,7)
            if not finite(id) or id==0 then return nil end
            buffer.writei32(hits,0,-1)
            local state=call("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",
                id,hits,ends,normals,entities,false)
            if state~=2 then return nil end
            local hit=buffer.readu8(hits,0)
            if hit==0 then return true end
            if hit==1 then return false end
        end
        local function test(u,v,a,r,f,b)
            local clear=ray(u,v,a,r,f,b)
            if clear==nil then return false,"clearance unreadable" end
            if not clear then return false,string.format("obstruction R%.1f F%.1f Z%.1f",u,v,a) end
            return true
        end
        for _,u in ipairs({0,-width,width,-width*.5,width*.5}) do
            for _,h in ipairs({.43,1.15,2.05,height-.15}) do
                local ok,why=test(u,back,h,u,front,h)
                if not ok then return false,why end
            end
        end
        local count=math.ceil((front-back)/1.15)
        for i=0,count do
            local v=back+(front-back)*i/count
            for _,u in ipairs({0,-width+.08,width-.08}) do
                local ok,why=test(u,v,height,u,v,.28)
                if not ok then return false,why end
            end
            local ok,why=test(-width,v,.78,width,v,.78)
            if not ok then return false,why end
        end
        return true
    end
    local function vacancy(t,me)
        local n=t.i
        local angle=(n%12)*math.pi/6
        local reach=(n==0 and 0 or 9+math.floor((n-1)/12)*7)
        local x,y=t.site.x+math.cos(angle)*reach,t.site.y+math.sin(angle)*reach
        local range=distance(me,{x=x,y=y})
        if range<10 or range>86 then return end
        local hdg=t.site.heading or 0
        if n%2==1 then hdg=hdg+math.pi*.5 end
        local high=(t.restore and t.site.z or me.z)+5
        local z,reason
        if t.restore then
            z,reason=parkingGround(x,y,t.site.z)
            if not z then return nil,reason end
        else
            z=ground(x,y,high)
            if not z or math.abs(z-me.z)>4 then return nil,"ground or water" end
        end
        if (t.site.chapter or t.restore) and call("INTERIOR::IS_COLLISION_MARKED_OUTSIDE","v3->b",x,y,z+1)~=true then return nil,"not outdoors" end
        if t.restore then
            -- Do not drop an elevated parking spot onto a road below it.
            if math.abs(t.site.z-z)>1.6 then return nil,"height mismatch" end
            if call("PATH::IS_POINT_ON_ROAD","v3,h->b",x,y,z+.25,ZERO)~=false then return nil,"road" end
            -- Include the centre in the oriented clearance test below.
        end
        local fx,fy=-math.sin(hdg),math.cos(hdg)
        local len=t.profile.hull.halfLength
        local wide=t.profile.hull.halfWidth
        local rear,tip,roof=-len,len,3.6
        local broad=false
        if t.restore then
            local centre=call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",x,y,z+1.6,1.55,
                false,true,true,true,false,ZERO,false)
            if type(centre)~="boolean" then return nil,"centre unreadable" end
            broad=centre
        end
        local samples={0,-len+.5,len-.5,-len*.48,len*.48}
        if (not trailer or boatRack) and (t.restore or t.site.chapter) then
            if not t.extents then t.extents={pcall(body,t.profile.model)} end
            local e=t.extents
            if e[1] and e[2] then
                local back,front=e[2],e[3]
                wide=e[4]
                rear,tip,roof=back,front,e[5]
                samples={0,back+.6,front-.6,back*.5,front*.5}
            end
        end
        for _,dy in ipairs(samples) do
            local cx,cy=x+dy*fx,y+dy*fy
            for _,dx in ipairs({-wide,wide}) do
                local floor,why
                if t.restore then
                    floor,why=parkingGround(cx+dx*fy,cy-dx*fx,z+.65)
                    if not floor then return nil,"edge: "..tostring(why) end
                else floor=ground(cx+dx*fy,cy-dx*fx,high) end
                if not floor or math.abs(floor-z)>.38 then return nil,"uneven ground" end
            end
            if call("PATH::IS_POINT_ON_ROAD","v3,h->b",cx,cy,z+.25,ZERO)~=false then return nil,"road edge" end
            local occupied=call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",cx,cy,z+2.1,2.02,
                false,true,true,true,false,ZERO,false)
            if type(occupied)~="boolean" then return nil,"footprint unreadable" end
            if occupied and not t.restore then return nil,"vehicle footprint occupied" end
            broad=broad or occupied
        end
        if t.restore and broad then
            local ok,clear,why=pcall(footprint,x,y,z,fx,fy,rear,tip,wide,roof)
            if not ok or not clear then return nil,ok and why or "clearance unavailable" end
            log(string.format("%s driveway clear after broad hit: %.2fm x %.2fm at z %.2f",item.name,wide*2,tip-rear,z))
        end
        local result={x=x,y=y,z=z+.6,heading=hdg%(2*math.pi)}
        local other,known=find(result,t.profile,14)
        if not known or other then return end
        return result
    end
    local function attach(h)
        parking=nil
        unit=h
        warnedNearby=false
        refresh=true
        if record.phase=="owned" then
            pcall(call,"VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER","h,b->",h,true)
        end
    end
    local function located(h,at)
        local p=pos(h)
        return p and distance(p,at)<4.0 and math.abs(p.z-at.z)<3
    end
    local function updateRecord(h,phase)
        local p=pos(h)
        local hdg=call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
        if not p or not finite(hdg) then return false end
        local r=copy(record)
        r.phase=phase;r.x,r.y,r.z=p.x,p.y,p.z;r.heading=hdg%(2*math.pi);r.inv=inventory(h)
        return save(r)
    end
    local function canMove(h,ped,collecting)
        if loadedRack() then return false end
        if not matches(h,listing) or not stable(h) then return false end
        if trailer then
            if call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)~=false then return false end
            local p,me=pos(h),pos(ped)
            if not p or not me or (not collecting and distance(me,p)<=12) or call("ENTITY::IS_ENTITY_ATTACHED","h->b",h)~=false
                or (record.inv~=0 and inventory(h)~=record.inv) then return false end
            -- Refuse a live move near cargo, other vehicles or people. Ignore only this trailer.
            local hdg=call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
            if not finite(hdg) then return false end
            for i=-3,3 do
                local dy=i*listing.hull.halfLength/3
                if call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",
                    p.x-math.sin(hdg)*dy,p.y+math.cos(hdg)*dy,p.z+1,2.1,
                    false,true,true,true,false,h,false)~=false then return false end
            end
            return true
        end
        if record.inv~=0 and inventory(h)~=record.inv then return false end
        if call("VEHICLE::IS_VEHICLE_ATTACHED_TO_TRAILER","h->b",h)~=false
            or call("ENTITY::IS_ENTITY_ATTACHED","h->b",h)~=false
            or call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",ped,h)~=false then return false end
        local n=call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",h)
        if not integer(n) or n<0 or n>15 then return false end
        for i=-1,n-1 do
            if call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,i)~=ZERO then return false end
        end
        local p,me=pos(h),pos(ped)
        return p and me and (collecting or distance(me,p)>10)
    end
    local function knownHandle()
        if record.inv==0 then return end
        if call("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",record.inv)~=true then return end
        local h=call("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",record.inv)
        if matches(h,listing) and inventory(h)==record.inv then return h end
    end
    -- A protected unit may survive DELETE_VEHICLE. Keep it in a separate,
    -- frozen space until streamed out or returned to a checked parking spot.
    local bayZ=({journey=-165,moocher=-185,trotter=-205,voyager=-225})[item.id]
    local function nearPoint(h,q)
        local p=pos(h)
        return p and distance(p,q)<1 and math.abs(p.z-q.z)<1
    end
    local function change(n,sig,...)
        local ok,v,err=pcall(call,n,sig,...)
        return ok and v~=false and not err
    end
    local function position(h,p)
        return change("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,p.x,p.y,p.z,false,false,false,0.0)
    end
    local function physical(h)
        change("ENTITY::SET_ENTITY_VISIBLE","h,b->",h,true)
        change("ENTITY::SET_ENTITY_COLLISION","h,b,b->",h,true,true)
        change("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
    end
    local function suspend(h,p)
        if not change("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true) then return false end
        if not change("ENTITY::SET_ENTITY_COLLISION","h,b,b->",h,false,false)
            or not change("ENTITY::SET_ENTITY_VISIBLE","h,b->",h,false)
            or not position(h,p) then return false end
        return true
    end
    local function bayHandle()
        if not stored() or not bayZ or record.z~=bayZ then return end
        local h=heldUnit
        if not h or not exists(h) then h=knownHandle() end
        if not h then
            local possible,ok=find(record,listing,2)
            if not ok then return nil,true end
            if possible and nearPoint(possible,record) then h=possible end
        end
        if not h then return end
        if not matches(h,listing) or not nearPoint(h,record)
            or (record.inv~=0 and inventory(h)~=record.inv)
            or call("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)~=true
            or call("ENTITY::IS_ENTITY_VISIBLE","h->b",h)~=false then return nil,true end
        heldUnit=h
        return h
    end
    local function recover()
        if unit then return end
        local h=knownHandle()
        -- A tow in progress may be far from the last parking coordinates.
        -- Do not move or reissue an ambiguous vehicle after a save load.
        if h and (located(h,record) or (owned() and trailer
            and call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)==true)) then
            attach(h);notify(item.name.." located")
        end
    end
    local function start(site,automatic,restore)
        if not restore and loadedRack() then deliver=false;return notify("Unload boat first") end
        if dispatch or not record or task or (unit and not deliver) or unavailable or fault~="" or clock()<blockedUntil then return end
        local ped,me=player()
        if not me or distance(me,site)>85 then return notify("Get closer to the marker") end
        local who=character()
        if not who or (not owned() and who~=record.buyer) then return notify("Switch to the buyer") end
        if deliver and unit and not canMove(unit,ped) then deliver=false;return notify(trailer and "Unhitch and clear trailer" or "Park and empty the RV") end
        local profile=listing
        if not profile or call("STREAMING::IS_MODEL_VALID","u64->b",profile.model)~=true then return notify("Model unavailable") end
        dispatch=item
        task={profile=profile,site=copy(site),i=0,at=clock(),phase="loading",auto=automatic,moving=unit,restore=restore}
        call("STREAMING::REQUEST_MODEL","u64->",profile.model)
        if not restore then notify("Finding parking for "..label) end
    end
    local function idleTask(reason)
        if task and task.restore and parking then parking.status=reason end
        if task and task.phase=="waiting" then recoveryUntil=clock()+90 end
        release();deliver=false;refresh=true
        blockedUntil=clock()+15
        notify(reason)
    end
    local function parkingStatus(msg)
        if parking and parking.status~=msg then
            parking.status=msg
            notify(msg)
        end
    end
    local function canRestore(me,ped)
        if not parking or parking.sent or unit or deliver or not owned() or (trailer and not boatRack) then return false end
        local range=distance(me,record)
        if range<10 then return false,(boatRack and "Step back 10 m from trailer spot" or "Step back 10 m from RV spot") end
        if range>76 or not character() then return false end
        if math.abs(me.z-record.z)>5 then return false,(boatRack and "Go to the trailer parking level" or "Go to the RV parking level") end
        if call("INTERIOR::IS_COLLISION_MARKED_OUTSIDE","v3->b",me.x,me.y,me.z)~=true then
            return false,(boatRack and "Go outside to restore trailer" or "Go outside to restore RV")
        end
        if call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false then
            return false,(boatRack and "Get out to restore trailer" or "Get out to restore RV")
        end
        -- A live inventory link elsewhere, or an inconclusive lookup, is
        -- insufficient evidence that the old vehicle has disappeared.
        if record.inv~=0 then
            local valid=call("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID","i32->b",record.inv)
            if valid~=false then
                if valid~=true then return false,(boatRack and "Checking saved trailer" or "Checking saved RV") end
                local h=call("INVENTORY::_WORLD_GET_ENTITY_FROM_INVENTORY_ID","i32->h",record.inv)
                if h~=ZERO then return false,(boatRack and "Check existing trailer" or "Check existing RV") end
            end
        end
        return true
    end
    local function probeParking(now,me,ped)
        if not parking or parking.sent or dispatch or now<recoveryUntil then return end
        local ok,msg=canRestore(me,ped)
        if not ok then
            parking.since=nil
            if msg then parkingStatus(msg) end
            return
        end
        -- Wait for the local traffic and collision to stream in. Require
        -- consecutive empty searches and a final check after model loading.
        if not parking.last or now-parking.last>1.6 or not parking.since then parking.since=now end
        parking.last=now
        if parking.since==now then
            pcall(call,"STREAMING::REQUEST_COLLISION_AT_COORD","v3->",record.x,record.y,record.z)
        end
        if now-parking.since<2 then return end
        parking.since=nil
        start(record,true,true)
    end
    local function nearbyParking()
        if not parking or not parking.block or parking.sent or dispatch or task or deliver or unit
            or not owned() or trailer or unavailable or fault~="" or clock()<recoveryUntil then
            return notify("Wait for the parking check")
        end
        local ped,me=player()
        if not me then return notify("Check parking on foot") end
        local ok,msg=canRestore(me,ped)
        if not ok then return notify(msg or "Return to the RV marker") end
        local h,known=find(record,listing,24)
        if not known or h or knownHandle() then return notify("Check existing RV first") end
        blockedUntil=0
        start(record,false,true)
        if task and task.restore then
            task.nearby=true;task.i=1
            parkingStatus("Checking nearby parking")
        end
    end
    local function pollTask(now,me,ped)
        local t=task
        if t.phase=="release" then
            if now>t.at+3 then release();refresh=true end
            return
        end
        if t.phase=="returning" then
            local h=t.moving
            if not matches(h,listing) or (record.inv~=0 and inventory(h)~=record.inv) then
                return idleTask("Check stored vehicle")
            end
            if not nearPoint(h,t.spot) then
                if now<t.at+2 then return end
                position(h,record)
                return idleTask("Return unconfirmed")
            end
            local pending=copy(record)
            pending.x,pending.y,pending.z,pending.heading=t.spot.x,t.spot.y,t.spot.z,t.spot.heading
            pending.phase="owned"
            if not save(pending) then
                position(h,record)
                return idleTask("Save busy. Try again")
            end
            change("ENTITY::SET_ENTITY_HEADING","h,f32->",h,t.spot.heading)
            physical(h)
            heldUnit=nil;attach(h)
            t.phase="waiting";t.at=now
            return
        end
        if t.phase=="waiting" then
            local h,known
            if t.moving and matches(t.moving,t.profile) then
                h,known=t.moving,true
            else h,known=find(t.spot,t.profile,6) end
            if known and h and (not t.moving or h==t.moving) and located(h,t.spot) and stable(h)
                and (trailer or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)==ZERO) then
                if updateRecord(h,record.phase=="owned" and "owned" or "delivered") then
                    attach(h);t.phase="release";deliver=false
                    marker(record,h)
                    refineRoute(record)
                    notify(t.nearby and "RV parked nearby" or t.restore and (boatRack and "Boat trailer restored" or "RV back at saved spot") or (record.phase=="owned" and "Your "..label.." is ready" or "Ready for pickup"))
                    return
                end
            end
            if now>t.at+15 then
                -- A queued spawn can still arrive. Keep the order locked, never spawn a second RV on a timer.
                if not t.notice then notify("Checking delivery");t.notice=true end
                if now>t.at+90 then idleTask("Delivery unconfirmed") end
            end
            return
        end
        local who=character()
        if not me or distance(me,t.site)>90 or not who or (not owned() and who~=record.buyer) then return idleTask("Delivery paused") end
        if t.site.chapter and call("INTERIOR::IS_COLLISION_MARKED_OUTSIDE","v3->b",me.x,me.y,me.z)~=true then
            return idleTask("Request again outside")
        end
        if now-t.at>15 then return idleTask("Try delivery again") end
        if not call("STREAMING::HAS_MODEL_LOADED","u64->b",t.profile.model) then return end
        if t.restore then
            -- Automatic recovery stays at the saved coordinates. Extra spots
            -- require an explicit request and use the same clearance checks.
            if t.nearby and t.nextSpot and now<t.nextSpot then return end
            local ok,msg=canRestore(me,ped)
            local h,known=find(record,listing,24)
            if not ok or h or not known or knownHandle() then
                release()
                if msg then parkingStatus(msg) end
                return
            end
            local spot,why=vacancy(t,me)
            if not spot and t.nearby then
                if t.i>=24 then
                    release();blockedUntil=now+6
                    return parkingStatus("No clear parking nearby")
                end
                t.i=t.i+1;t.nextSpot=now+.15
                return
            end
            if not spot then
                release()
                blockedUntil=now+6
                if parking.block~=why then
                    parking.block=why
                    log(string.format("%s parking check: %s | target %.2f %.2f %.2f | player z %.2f distance %.1f",
                        item.name,tostring(why),record.x,record.y,record.z,me.z,distance(me,record)))
                end
                return parkingStatus("Parking: "..tostring(why))
            end
            -- Mark before issuing the asynchronous request. A late result
            -- or an exception must never trigger a second automatic spawn.
            parking.sent=true
            parking.spot=spot
            t.spot,t.at,t.phase=spot,now,"waiting"
            local taken=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",listing.model,spot.x,spot.y,spot.z,spot.heading)
            if taken==0 or taken==-1 then
                parking=nil
                return idleTask("Restore failed. Try delivery")
            end
            log(string.format("%s queued for recovery %.2f %.2f %.2f",item.name,spot.x,spot.y,spot.z))
            parkingStatus(boatRack and "Restoring boat trailer" or "Restoring parked RV")
            return
        end
        if t.i>(t.site.chapter and 96 or 48) then return idleTask("No clear space. Try again") end
        local spot=vacancy(t,me)
        t.i=t.i+1
        if not spot then return end
        if t.moving then
            if t.moving~=unit or not canMove(t.moving,ped) then return idleTask(trailer and "Unhitch and clear trailer" or "Park and empty the RV") end
            t.spot,t.at,t.phase=spot,now,"waiting"
            local _,err=call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",unit,spot.x,spot.y,spot.z,false,false,false,0.0)
            if not err and located(unit,spot) then call("ENTITY::SET_ENTITY_HEADING","h,f32->",unit,spot.heading) end
            return
        end
        if stored() then
            local h,ambiguous=bayHandle()
            if ambiguous then return idleTask("Check stored camper") end
            if h then
                if not position(h,spot) then return idleTask("Return unavailable") end
                t.spot,t.at,t.phase,t.moving=spot,now,"returning",h
                log(item.name.." returning stored vehicle")
                return
            end
        end
        if unit or knownHandle() then return idleTask("Check existing "..label) end
        if record.phase~="ordered" and not stored() then
            local nearby,known=find(record,listing,18)
            if nearby or not known then return idleTask("Check last parked spot") end
        end
        local prior=record
        local pending=copy(record)
        pending.x,pending.y,pending.z,pending.heading,pending.inv=spot.x,spot.y,spot.z,spot.heading,0
        if prior.phase=="ordered" then pending.phase="delivered" end
        -- Commit the destination before the queued spawn. A rejected
        -- request restores the stored receipt using the normal rollback.
        if prior.phase=="stored" then pending.phase="owned" end
        if not save(pending) then return idleTask("Save busy. Try again") end
        parking=nil
        t.spot,t.at,t.phase=spot,now,"waiting"
        local taken=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",t.profile.model,spot.x,spot.y,spot.z,spot.heading)
        if taken==0 or taken==-1 then
            save(prior)
            return idleTask("Delivery busy. Try again")
        end
        if prior.phase=="stored" and not trailer then
            parking={sent=true,spot=spot}
        end
        if trailer and pending.phase=="delivered" then
            marker(pending)
            refineRoute(pending)
        end
        log(item.name.." queued at "..string.format("%.1f %.1f %.1f",spot.x,spot.y,spot.z))
    end
    local function live()
        if unit and record and matches(unit,listing)
            and (record.inv==0 or inventory(unit)==record.inv) then return unit end
    end
    -- A script reload forgets the previous spawn request. A parked
    -- motorhome can also be absent from the closest-vehicle query. Read
    -- the actual vehicle at the saved roof before requesting a replacement.
    local function roofVehicle(at,along)
        local x,y=at.x-math.sin(at.heading)*along,at.y+math.cos(at.heading)*along
        local probe=call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE",
            "v3,v3,i32,h,i32->i32",x,y,at.z+5,x,y,at.z-.3,2,ZERO,7)
        if not finite(probe) or probe==0 then return end
        local hit,p,n,out=buffer.create(8),buffer.create(16),buffer.create(16),buffer.create(16)
        buffer.writei32(hit,0,-1)
        local state=call("SHAPETEST::GET_SHAPE_TEST_RESULT","i32,buf,buf,buf,buf,b->u32",probe,hit,p,n,out,false)
        if state==2 and buffer.readu8(hit,0)==1 then return buffer.readstring(out,0,16) end
    end
    local function reconnectParked(ped,me,manual)
        if not me or trailer or not owned() or stored() or unit or deliver or collection or not character()
            or (task and not task.restore) then return end
        local at=parking and parking.spot or record
        if distance(me,at)>76 or math.abs(me.z-at.z)>6 then return end
        local known=knownHandle()
        local function accept(h,source)
            if not matches(h,listing) or (known and known~=h) or not stable(h) then return end
            local p=pos(h)
            if not p or math.abs(p.z-at.z)>1.2 or distance(p,at)>1.25 then return end
            local angle=call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
            if not finite(angle) or not finite(at.heading) or math.cos(angle-at.heading)<.98 then return end
            local inv=inventory(h)
            local sameInventory=record.inv~=0 and record.inv==inv
            local recent=source=="driver" or source=="last vehicle"
            local precise=distance(p,at)<.48 and math.abs(p.z-at.z)<.75 and math.cos(angle-at.heading)>.997
            if not sameInventory and not recent and not (parking and parking.sent) then
                -- Never adopt a different known inventory on a model match.
                if not precise or (record.inv~=0 and inv~=record.inv) then return end
                if record.inv==0 and not manual then return end
            end
            if source=="driver" then
                if not driver(ped,h) or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=true then return end
            elseif call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)~=ZERO then return end
            if not updateRecord(h,"owned") then return end
            release();attach(h);blockedUntil=0;recoveryUntil=0
            if source=="driver" then removeMarker() else marker(p) end
            log(item.name.." reconnected via "..source)
            notify("Parked RV connected")
            return h
        end
        local h=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
        if accept(h,"driver") then return h end
        if known and accept(known,"inventory") then return known end
        local ok,last=pcall(call,"PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
        if ok and accept(last,"last vehicle") then return last end
        if not manual and not (parking and (parking.block or parking.sent)) then return end
        local near=find(at,listing,6)
        if accept(near,"saved location") then return near end
        for _,offset in ipairs({0,-1.4,1.4}) do
            local read,candidate=pcall(roofVehicle,at,offset)
            if read and accept(candidate,"roof check") then return candidate end
        end
        if manual then log(item.name.." no verified camper at stored position") end
    end
    local function finishPickup(h)
        local prior=record
        if not updateRecord(h,"owned") then
            notify("Claim could not be saved")
            return false
        end
        -- End a pending spawn check before it can restore the pickup marker.
        release()
        attach(h)
        removeMarker()
        clearPickupRoute(prior)
        notify(item.name.." is yours")
        return true
    end
    local function collectDriver(ped,now)
        if character()~=record.buyer or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=true then return false end
        local h=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
        if not matches(h,listing) or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)~=ped then return false end
        -- A known identity takes precedence over proximity. When the spawn
        -- scan timed out before attaching, use the queued parking spot only.
        if unit and exists(unit) and h~=unit then return false end
        if record.inv~=0 then
            if inventory(h)~=record.inv then return false end
        elseif h~=unit and not located(h,record) then return false end
        unit=h
        if not finishPickup(h) then seatAt=now+1 end
        return true
    end
    local function towing(ped)
        local tow=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
        if not exists(tow) or not driver(ped,tow) then return end
        local buf=buffer.create(16)
        local ok,attached=pcall(call,"VEHICLE::GET_VEHICLE_TRAILER_VEHICLE","h,buf->b",tow,buf)
        if not ok or attached~=true then return end
        local h=buffer.tostring(buf)
        if matches(h,listing) then return h end
    end
    local function collectTow(ped,now)
        if character()~=record.buyer then return false end
        local h=towing(ped)
        if not h then return false end
        if unit and exists(unit) and h~=unit then return false end
        if record.inv~=0 then
            if inventory(h)~=record.inv then return false end
        elseif unit~=h and not located(h,record) then return false end
        if not finishPickup(h) then seatAt=now+2 end
        return true
    end
    -- A reloaded trailer may have no inventory ID. Verify model, position
    -- and height at the queued spot. No broad search around the player.
    local function parkedPickup()
        if not trailer or not record or record.phase~="delivered" then return end
        local h=live() or knownHandle()
        if h then return h end
        if record.inv~=0 then return end
        local candidate=find(record,listing,4)
        if candidate and located(candidate,record) then return candidate end
        for _,along in ipairs({0,-1.1,1.1}) do
            local ok,c=pcall(roofVehicle,record,along)
            if ok and matches(c,listing) and located(c,record) then return c end
        end
    end
    local function claim()
        if not trailer or not record or record.phase~="delivered" or character()~=record.buyer then return notify("Check your order") end
        local ped,me=player()
        if not me then return notify("Check your position") end
        if collectTow(ped,clock()) then return end
        local h=parkedPickup()
        if not h then return notify("No matching trailer at pickup") end
        local p=pos(h)
        if not p or distance(me,p)>8 or math.abs(me.z-p.z)>3
            or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false then
            return notify("Stand beside the trailer")
        end
        if not stable(h) then return notify("Park the "..label.." first") end
        if call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)==true then return notify("Drive the truck to claim") end
        finishPickup(h)
    end
    local function follow(now)
        local checkSeat=record.phase=="delivered" and now>=seatAt
        local reconnect=parking and parking.sent and (not deliver or (task and task.phase=="waiting" and not task.moving)) and now>=seatAt
        if not checkSeat and not reconnect and not task and now<trackAt then return end
        local ped,me=player()
        if checkSeat then
            seatAt=now+(trailer and .25 or .10)
            if me and trailer and collectTow(ped,now) then return end
            if me and not trailer and collectDriver(ped,now) then return end
        end
        -- The empty-vehicle search can miss a streamed motorhome. Accept
        -- the actual driver at our queued spot, including after a timeout.
        if reconnect and me then
            seatAt=now+.10
            local h=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
            if matches(h,listing) and driver(ped,h) and located(h,parking.spot or record)
                and call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)==true
                and updateRecord(h,"owned") then
                deliver=false;release();attach(h);removeMarker();notify("Parked RV connected")
                return
            end
        end
        if me and parking and not unit and not deliver and now>=(parking.relinkAt or 0)
            and (not task or task.restore) then
            parking.relinkAt=now+1.25
            if reconnectParked(ped,me,false) then return end
        end
        if task and me then pollTask(now,me,ped) end
        if stored() and not deliver then removeMarker();return end
        if not record or now<trackAt or not me then return end
        trackAt=now+.65
        if unit and not live() then unit=nil;refresh=true end
        if not stored() and not task and not unit and now>=nearAt then recover() end
        if trailer and record.phase=="delivered" and not unit and not task and distance(me,record)<80 then
            local found=parkedPickup()
            if found and stable(found) and call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",found)==false then
                attach(found)
                log(item.name.." reconnected at paid pickup")
            end
        end
        if deliver and not task then
            local home=deliver
            marker(home)
            if distance(me,home)<=home.radius and now>=nearAt and now>=blockedUntil then
                if not character() then return end
                if call("INTERIOR::IS_COLLISION_MARKED_OUTSIDE","v3->b",me.x,me.y,me.z)~=true then
                    if not home.waiting then home.waiting=true;notify("Meet Al outside") end
                    return
                end
                local here=unit and pos(unit)
                if here and distance(here,home)<65 then
                    deliver=false;notify("Already at the safehouse");return
                end
                if not unit then
                    local other,known=find({x=home.x,y=home.y,z=me.z},listing,70)
                    if other and stored() and other==bayHandle() then other=nil end
                    if other or not known then deliver=false;notify("Check the "..label.." at home");return end
                end
                start(home,false)
            end
            return
        end
        if unit then
            local p=pos(unit)
            if not p then return end
            if not task and stable(unit) then
                local changed=distance(p,record)>3
                if (not trailer or boatRack) and owned() and (boatRack or not driver(ped,unit)) then
                    local hdg=call("ENTITY::GET_ENTITY_HEADING","h->f32",unit)
                    changed=changed or distance(p,record)>.4 or (finite(hdg) and math.cos(hdg-record.heading)<.998)
                end
                if changed then updateRecord(unit,record.phase) end
            end
            if trailer and record.phase=="delivered" and routeAdjusted~=unit then
                refineRoute(p);routeAdjusted=unit
            end
            if (not trailer and driver(ped,unit)) or (trailer and owned() and towing(ped)==unit) then
                removeMarker()
            else marker(p,unit) end
            return
        end
        if task then return end
        marker(record)
        if distance(me,record)>76 or now<blockedUntil or (not owned() and character()~=record.buyer) then return end
        if now<nearAt then return end
        if record.phase=="ordered" then
            start(record,true)
        else
            local h,known=find(record,listing,24)
            if not known then
                if parking then parking.since=nil end
                return
            end
            if h then
                if parking then parking.since=nil end
                if record.inv~=0 and inventory(h)==record.inv and located(h,record) then
                    attach(h);notify(item.name.." located")
                elseif not warnedNearby then
                    warnedNearby=true
                    notify(owned() and "Check last parked spot" or "Nearby. Check pickup")
                end
                return
            end
            warnedNearby=false
            if parking then probeParking(now,me,ped) end
        end
    end

    if item.id=="trotter" then
        -- Cabinet counts follow this order, even when a replacement has a new inventory.
        vise.exports.provide("rolling_home.order.pantry.v1",function(h,key,counts)
            if unavailable or fault~="" or not record or h~=unit or not live() then return end
            local id=table.concat({record.model,tostring(gen),tostring(record.receipt)},":")
            if key==nil then return id,record.stock end
            if key~=id or type(counts)~="table" then return false end
            local nextRecord=copy(record)
            nextRecord.stock={}
            for _,name in ipairs(cfg.stock) do
                local n=counts[name]
                if not integer(n) or n<0 or n>24 then return false end
                nextRecord.stock[name]=n
            end
            return save(nextRecord)
        end)
    end
    local function suggestHome()
        proposedHome=cfg.storyHome()
        automaticHome=proposedHome~=nil
        page(proposedHome and "home" or "homes")
    end
    local function redeliver()
        if not record or record.phase~="delivered" or task or unit or not player() or character()~=record.buyer then return notify("Check buyer and "..label) end
        if clock()<recoveryUntil then return notify("Wait for delivery check") end
        recover()
        if unit then return end
        local lot=cfg.byId[record.lot]
        local _,me=player()
        if dispatch then return notify("Wait for other delivery") end
        if not me or distance(me,record)>76 then route(record);return end
        if trailer and parkedPickup() then return notify("Trailer present. Hitch or claim") end
        local h,known=find(lot,listing,65)
        if h or not known then return notify("Check the nearby "..label) end
        start(lot,false)
    end
    -- Some trailers have no inventory. Reconnect only on an explicit on-foot
    -- check at the saved position, never to a random nearby trailer.
    local function confirmParked()
        if not trailer or not record or unit or task or deliver or record.inv~=0
            or (not owned() and record.phase~="delivered") or not character()
            or (not owned() and character()~=record.buyer) then return notify("Check the order") end
        local ped,me=player()
        if not me or distance(me,record)>8 or math.abs(me.z-record.z)>3
            or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false then
            return notify("Stand by parked trailer")
        end
        local h=find(record,listing,2)
        if not h or not located(h,record) or not stable(h)
            or call("VEHICLE::_IS_TRAILER_ATTACHED","h->b",h)~=false then
            return notify("Check parked trailer")
        end
        if not updateRecord(h,record.phase) then return notify("Check save") end
        attach(h);notify("Trailer located")
    end
    local function requestHome(home,fromStory,expectedGen)
        if loadedRack() then return notify("Unload boat before delivery") end
        if not owned() or not player() or task or deliver or not character() or expectedGen~=gen
            or not home or cfg.homes[home.chapter]~=home then return notify("Check delivery details") end
        if fromStory and cfg.storyHome()~=home then return notify("Recheck your safehouse") end
        if clock()<recoveryUntil then return notify("Checking last delivery") end
        if not trailer and unit and driver(player(),unit) then return notify("Leave the RV first") end
        -- A confirmed order keeps its displayed destination, even if the next
        -- active story node changes while the player is driving there.
        deliver=copy(home);blockedUntil=0
        if route(home) then notify("Meet Al in "..home.area) end
    end
    -- Storage removes a stationary vehicle. Keep redelivery's larger
    -- movement radius separate from the physical footprint used here.
    local function clearance(h,ped,me)
        local inside=call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)
        if inside==nil then return "Check your position" end
        if inside then
            local car=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
            if car==h or not exists(car) then return "Exit the camper first" end
            local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",car)
            if not finite(speed) or math.abs(speed)>.08 then return "Stop your vehicle first" end
            if call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",car,h)~=false then return "Move your vehicle clear" end
        end
        local p=pos(h)
        local hdg=call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
        if not p or not finite(hdg) then return "Check the parked camper" end
        local x,y=me.x-p.x,me.y-p.y
        local right=x*math.cos(hdg)+y*math.sin(hdg)
        local forward=y*math.cos(hdg)-x*math.sin(hdg)
        local ok,back,front,width=pcall(body,listing.model)
        if not ok or not back then
            width=listing.hull.halfWidth;front=listing.hull.halfLength;back=-front
        end
        log(string.format("%s storage position %.2f right %.2f forward, hull %.2f %.2f %.2f",
            item.name,right,forward,width,back,front))
        if math.abs(right)<width+.45 and forward>back-.45 and forward<front+.45 then
            return "Stand clear of the camper"
        end
        if call("ENTITY::IS_ENTITY_TOUCHING_ENTITY","h,h->b",ped,h)~=false then return "Step away from the camper" end
    end
    local function holdProtected(t,now)
        local h=t.h
        if not bayZ or not matches(h,listing) or unit~=h
            or (t.prior.inv~=0 and inventory(h)~=t.prior.inv) then return false end
        if t.bay then
            local ok=nearPoint(h,t.bay)
            local hidden=call("ENTITY::IS_ENTITY_VISIBLE","h->b",h)==false
            local clear=call("ENTITY::GET_ENTITY_COLLISION_DISABLED","h->b",h)==true
            local p=pos(h)
            log(string.format("%s hold z=%s moved=%s hidden=%s collisionOff=%s",item.name,
                tostring(p and p.z),tostring(ok),tostring(hidden),tostring(clear)))
            if ok and hidden and clear then
                local hold=copy(record)
                hold.x,hold.y,hold.z,hold.inv=t.bay.x,t.bay.y,t.bay.z,inventory(h)
                if save(hold) then heldUnit=h;return true end
            end
            position(h,t.origin);physical(h);return false
        end
        local ped,me=player()
        if not me or not nearPoint(h,t.origin) or clearance(h,ped,me) or not canMove(h,ped,true) then return false end
        local valid,free=pcall(vise.exports.call,"off_the_grid.camp_clear.v1",item.id,h,gen)
        if not valid or free~=true then return false end
        local target=point(t.origin.x,t.origin.y,bayZ)
        log(item.name.." protected vehicle, trying storage move")
        if not suspend(h,target) then
            position(h,t.origin);physical(h)
            return false
        end
        t.bay=target;t.untilAt=now+.65
        return nil
    end
    local function finishCollection(now)
        local t=collection
        if not t then return end
        local h=t.h
        if vise.native.handle_valid(h) and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)~=false then
            if now<t.untilAt then return end
            local ok,held=pcall(holdProtected,t,now)
            if ok and held==nil then return end
            if not ok then
                log("Storage verification failed: "..tostring(held))
                if t.bay and matches(h,listing) then position(h,t.origin);physical(h) end
            end
            if not ok or not held then
            if not save(t.prior) then
                fault="Storage needs review"
                collection=nil
                return notify(fault)
            end
            collection=nil
            notify("Removal unconfirmed. Check RV")
            if current==item and view=="main" then page("storageBlocked") end
            return
            end
        end
        collection=nil;unit=nil;parking=nil;warnedNearby=false;blockedUntil=0;recoveryUntil=0
        removeMarker()
        if pickupRoute and pickupRoute.item==item then clearPickupRoute(t.prior) end
        notify("In storage. Delivery is free")
    end
    -- Store only a confirmed live camper, never a nearby vehicle found by model.
    local function storeCamper(g,receipt,h)
        local ped,me=player()
        if not camper or not owned() or stored() or g~=gen or receipt~=record.receipt
            or unavailable or fault~="" or task or deliver or not me or not character() then
            return notify("Check the order and try again")
        end
        -- Recheck on confirmation as well as in free roam. Never switch
        -- from a previously confirmed live camper to a different one.
        if not h and not trailer then h=live() or reconnectParked(ped,me,true) end
        if not h or live()~=h then
            return notify(trailer and "Confirm parked trailer first" or "Sit in driver seat at RV marker")
        end
        local why=clearance(h,ped,me)
        if why then return notify(why) end
        if not stable(h) then return notify("Park the camper first") end
        if not canMove(h,ped,true) then return notify("Empty and unhitch camper") end
        if not vise.exports or not vise.exports.call then return notify("Camp check unavailable") end
        local ok,clear=pcall(vise.exports.call,"off_the_grid.camp_clear.v1",item.id,h,g)
        if not ok or clear==nil then return notify("Camp check unavailable") end
        if clear~=true then return notify("Pack up the RV campsite first") end
        -- Use the full native handle buffer, just as the camp props do.
        local origin=pos(h)
        if not origin then return notify("Check camper position") end
        local handle=buffer.fromstring(h)
        local prior=record
        local parked=copy(prior)
        parked.phase="stored";parked.inv=0
        if not save(parked) then return notify("Save busy. Camper left parked") end
        -- The engine can finish deletion on a later frame. Block all
        -- deliveries and recovery until removal is confirmed or rolled back.
        local now=clock()
        collection={prior=prior,h=h,origin=origin,untilAt=now+2}
        local okDelete,result,err=pcall(function()
            if live()~=h or (prior.inv~=0 and inventory(h)~=prior.inv) or not canMove(h,ped,true) then
                return false,"camper state changed"
            end
            local accepted,problem=call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true)
            if accepted==false or problem then return false,problem end
            return call("VEHICLE::DELETE_VEHICLE","buf->",handle)
        end)
        log(item.name.." vehicle collection sent="..tostring(okDelete and result~=false and not err)
            .." detail="..tostring(okDelete and err or result))
        finishCollection(now)
        if collection then notify("Collecting camper") end
    end
    -- Keep the original receipt in the existing payment-review state during
    -- collection. A reload must never replay a possibly completed payment.
    local function amountFor(r)
        if r.phase=="ordered" or r.phase=="delivered" then return r.price end
        return math.floor((r.price*9+5)/10)
    end
    local function abortReturn(t,msg)
        returning=nil
        if not save(t.prior) then fault="Return needs review";return notify(fault) end
        if t.h and not exists(t.h) then
            unit=nil
            if not trailer and owned() and not stored() then parking={} end
        end
        notify(msg)
    end
    local function finishReturn(now)
        local t=returning
        if not t then return end
        if t.h and vise.native.handle_valid(t.h)~=false and call("ENTITY::DOES_ENTITY_EXIST","h->b",t.h)~=false then
            if now<t.untilAt then return end
            return abortReturn(t,"Collection failed. No payment")
        end
        if not character() or not player() then return end
        local ok,g=pcall(api.save_get,item.id=="trotter" and LEGACY or GARAGE)
        if not ok or g~=t.g or gen~=t.g then return end
        if character()~=t.buyer then return abortReturn(t,"Buyer changed. Check order") end
        local before=cash(0)
        if not before or before+t.amount>999999999 then return abortReturn(t,"Check bank balance") end
        -- No further tick may attempt this credit, even if a native fails.
        returning=nil
        fault="Payment needs review"
        local after,why=cash(t.amount)
        if after~=before+t.amount then
            if after==before or why=="declined" or cash(0)==before then
                fault="";return abortReturn(t,"Payment refused. Order retained")
            end
            if cash(0)~=before+t.amount then return notify(fault) end
        end
        fault=""
        if not save(nil) then
            if cash(0)==before+t.amount and cash(-t.amount)==before then
                return abortReturn(t,"Save busy. Payment reversed")
            end
            fault="Payment needs review";return notify(fault)
        end
        release()
        unit,heldUnit,parking,deliver,routeAdjusted=nil,nil,nil,false,nil
        warnedNearby=false;blockedUntil=0;recoveryUntil=0;nearAt=0
        removeMarker()
        if not t.sale or (pickupRoute and pickupRoute.item==item) then clearPickupRoute(t.prior) end
        notify((t.sale and "Sold for " or "Refunded ")..money(t.amount))
    end
    local function returnHandle()
        if stored() then return bayHandle() end
        if record.phase=="ordered" then return end
        local h=live() or knownHandle()
        if h then return h end
        if trailer and record.phase=="delivered" then return parkedPickup() end
    end
    local function confirmReturn(q)
        if loadedRack() then return notify("Unload boat before sale") end
        if not q or q~=heldQuote or current~=item or view~="returnOrder" then return end
        heldQuote=nil
        local ped,me=player()
        if not me or gen~=q.g or not sync() or gen~=q.g or not record or record.receipt~=q.receipt
            or record.phase~=q.phase or character()~=record.buyer or character()~=q.buyer
            or collection or returning or deliver or q.amount~=amountFor(record) or q.amount<=0 then
            return notify("Reopen the order as the buyer")
        end
        if task and task.phase~="release" and record.phase~="ordered" then
            return notify("Wait for delivery check")
        end
        local h,unsafe=returnHandle()
        if unsafe or h~=q.h then return notify("Vehicle changed. Check again") end
        if not h and owned() and not stored() then return notify("Locate your "..label.." first") end
        if h then
            if not matches(h,listing) or (record.inv~=0 and inventory(h)~=record.inv) then return notify("Check vehicle identity") end
            if not stored() then
                local p=pos(h)
                if not p or distance(me,p)>70 or math.abs(me.z-p.z)>8 then return notify("Move closer to your "..label) end
                if h~=unit and not located(h,record) then return notify("Check pickup location") end
                if trailer and record.phase=="delivered" and record.inv==0 and not located(h,record) then
                    return notify("Check trailer at pickup")
                end
                if not stable(h) or not canMove(h,ped,true) then
                    return notify(trailer and "Unhitch, unload and step clear" or "Park and empty your RV")
                end
                if camper then
                    local why=clearance(h,ped,me)
                    if why then return notify(why) end
                    local ok,clear=pcall(vise.exports.call,"off_the_grid.camp_clear.v1",item.id,h,gen)
                    if not ok or clear~=true then return notify("Pack up the campsite first") end
                end
            end
        elseif record.phase=="delivered" then
            -- Unconfirmed or streamed-out order. Never remove an unidentified
            -- vehicle. The receipt is surrendered and no replacement is sent.
            if trailer and towing(ped) then return notify("Unhitch the trailer first") end
            local nearby=find(record,listing,6)
            if nearby then return notify("Check vehicle at pickup first") end
        end
        local before=cash(0)
        if not before or before+q.amount>999999999 then return notify("Check bank balance") end
        local prior=record
        local lock=copy(prior)
        lock.phase="billing"
        local buf=h and buffer.fromstring(h)
        if not save(lock) then return notify("Save busy. Order unchanged") end
        release()
        returning={g=gen,buyer=q.buyer,prior=prior,sale=q.sale,h=h,amount=q.amount,untilAt=clock()+4}
        if h then
            if not matches(h,listing) or (prior.inv~=0 and inventory(h)~=prior.inv)
                or (prior.phase~="stored" and not canMove(h,ped,true)) then
                return abortReturn(returning,"Vehicle moved. Check again")
            end
            if not change("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true) then
                return abortReturn(returning,"Collection refused")
            end
            pcall(call,"VEHICLE::DELETE_VEHICLE","buf->",buf)
        end
        finishReturn(clock())
    end
    local function quoteReturn()
        if not record or returning or collection or deliver then return end
        local h,unsafe=returnHandle()
        if unsafe then return notify("Check stored camper") end
        heldQuote={phase=record.phase,receipt=record.receipt,g=gen,buyer=character(),
            amount=amountFor(record),sale=owned(),h=h}
        page("returnOrder")
    end
    function item.draw()
        local rows={}
        local function add(name,fn,detail)
            rows[#rows+1]={kind=fn and "action" or "info",label=name,detail=detail,on_select=fn}
        end
        local function goHome() status=nil;main() end
        local function act(fn)
            return function() status=nil;fn();main() end
        end
        local title=item.name
        app.subtitle=status or "Runs great. Mostly downhill."
        if view~="returnOrder" then heldQuote=nil end
        if unavailable or fault~="" then
            add(fault~="" and fault or "Waiting for story save")
            add("Back to listings",back)
        elseif returning then
            app.subtitle="Crazy Al's"
            add("Collecting "..label.."...")
            add("Back to listings",back)
        elseif collection then
            app.subtitle="Storage"
            add("Collecting camper...")
            add("Back to listings",back)
        elseif view=="returnOrder" and heldQuote and record then
            local q=heldQuote
            app.subtitle=q.sale and ("Sell "..title.."?") or "Cancel this order?"
            add(title)
            add((q.sale and "Sale price   " or "Full refund   ")..money(q.amount))
            if q.h then add("Remove all cargo first")
            elseif q.phase=="delivered" then add("Unlinked vehicle will stay in world") end
            add(q.sale and "Keep "..label or "Keep order",goHome)
            add(q.sale and "Confirm sale" or "Confirm cancellation",act(function() confirmReturn(q) end))
        elseif not record then
            if view=="lots" then
                app.subtitle="Choose pickup location"
                for i,lot in ipairs(cfg.lots) do
                    local idx=i
                    add(lot.name,function() selectedLot=idx;page("checkout") end)
                end
                add("Back",goHome)
            elseif view=="checkout" then
                local lot=cfg.lots[selectedLot]
                local buyer,g=character(),gen
                app.subtitle=title.."   "..money(item.price)
                add(lot.name.." pickup")
                add(lot.hint)
                if trailer then add("Matching hitch required") end
                add("Change location",function() page("lots") end)
                add("Pay "..money(item.price).." from "..cfg.accountName,act(function() purchase(lot,buyer,g) end))
                add("Cancel",goHome)
            else
                add(title,nil)
                add("Price   "..money(item.price))
                add("Choose pickup",function() page("lots") end)
                add("Back to listings",back)
            end
        else
            local lot=cfg.byId[record.lot]
            local modelName=item.name
            local function locate()
                local h=live() or knownHandle()
                local at=h and pos(h) or record
                if route(at) and not h and parking then
                    notify(parking.status or "Last parked spot")
                end
            end
            if view=="storage" and camper and owned() and not stored() and not deliver and not task then
                local g,receipt,h=gen,record.receipt,live()
                if not h and not trailer then
                    local ped,me=player()
                    h=reconnectParked(ped,me,true)
                end
                app.subtitle="Store "..modelName.."?"
                add("Unload all cargo and gear first")
                add("Loose items may be lost")
                add("Cancel",goHome)
                add("Confirm storage",function()
                    status=nil
                    storeCamper(g,receipt,h)
                    if collection or stored() then main() else page("storageBlocked") end
                end)
            elseif view=="storageBlocked" then
                app.subtitle="Camper still parked"
                add(status or "Check camper and try again")
                add("Back to camper",goHome)
            elseif view=="homes" and owned() and not deliver then
                app.subtitle="Choose safehouse"
                for _,h in ipairs(cfg.homes) do
                    local dest=h
                    add(dest.name,function()
                        proposedHome=dest;automaticHome=false;page("home")
                    end)
                end
                add("Cancel",goHome)
            elseif view=="home" and owned() and proposedHome and not deliver then
                local home,auto,g=proposedHome,automaticHome,gen
                app.subtitle=auto and ("Story  /  Chapter "..home.chapter) or "Selected safehouse"
                add(home.name)
                add(home.area.."   /   Free")
                add("Change destination",function() page("homes") end)
                add(trailer and "Send empty trailer" or "Request delivery",act(function() requestHome(home,auto,g) end))
                add("Cancel",goHome)
            elseif owned() then
                app.subtitle=status or ((stored() and "Stored   /   " or "Owned   /   ")..modelName)
                if not stored() then add("Locate my "..label,act(locate)) end
                if deliver then
                    add(deliver.name)
                    add("Route home",act(function() if deliver then route(deliver) end end))
                    if not task then add("Cancel delivery",act(function()
                        deliver=false
                        if stored() then
                            removeMarker()
                            if pickupRoute and pickupRoute.item==item then clearPickupRoute(record) end
                        end
                        notify("Delivery cancelled")
                    end)) end
                elseif loadedRack() then add("Unload via My boats")
                elseif not task then add("Deliver to safehouse",suggestHome) end
                if not boatRack and parking and parking.block and not parking.sent and not unit and not task and not deliver then
                    add("Try nearby parking",act(nearbyParking))
                end
                if camper and not stored() and not deliver and not task then
                    add("Place RV in Storage",function() page("storage") end)
                end
                if trailer and not stored() and not unit and record.inv==0 and not task and not deliver then
                    add("Confirm parked trailer",act(confirmParked))
                end
                if not task and not deliver and not loadedRack() then add("Sell "..label,quoteReturn) end
                add("Back to listings",back)
            else
                app.subtitle=status or ("Paid   /   "..money(record.price))
                add(lot.name.." pickup")
                add("Route to pickup",act(function()
                    if record.phase=="delivered" then locate() else route(lot) end
                end))
                if unit then
                    if trailer then
                        add("Hitch to claim automatically")
                        add("Claim beside trailer",act(claim))
                    else add("Sit in driver seat to claim") end
                elseif task then add("Preparing your "..label)
                elseif record.phase=="delivered" then
                    add("Check pickup again",act(redeliver))
                    if trailer then add("Claim beside trailer",act(claim)) end
                end
                if record.phase=="ordered" and not task then
                    add("Switch pickup lot",function() page("switch") end)
                    if view=="switch" then
                        rows={};app.subtitle="Move your paid order"
                        for _,l in ipairs(cfg.lots) do
                            local dest=l
                            if l.id~=record.lot then
                                add(l.name,act(function()
                                    if not record or task or record.phase~="ordered" or character()~=record.buyer then return end
                                    local r=copy(record)
                                    r.lot=dest.id;r.x,r.y,r.z=dest.x,dest.y,dest.z
                                    if save(r) then blockedUntil=0;route(dest) end
                                end))
                            end
                        end
                        add("Cancel",goHome)
                    end
                end
                if view=="main" and (record.phase=="ordered" or record.phase=="delivered") then
                    add("Cancel order",quoteReturn)
                end
                add("Back to listings",back)
            end
        end
        app:set_rows(rows)
        refresh=false
    end

    -- The campsite can bind only to the verified live vehicle for this order.
    function item.campLink(pin)
        if trailer or unavailable or fault~="" or not owned() or stored() or deliver then return end
        local h=live()
        if not h then return end
        if pin and (h~=pin or not stable(h) or not updateRecord(h,"owned")) then return end
        return h,record.receipt,gen
    end
    function item.summary()
        if unavailable then return "Loading" end
        if fault~="" then return "Review" end
        if collection or returning then return "Collecting" end
        if stored() then return "Stored" end
        if owned() then return "Owned" end
        if record then return "Pickup" end
        return money(item.price)
    end
    function item.open()
        previousList=view
        current=item
        status,unread=unread,nil
        main()
    end
    function item.tick(now)
        if sync() and record then
            if returning then finishReturn(now)
            elseif collection then finishCollection(now) else follow(now) end
        end
    end
    function item.stop()
        if task and task.phase=="returning" and stored() and matches(task.moving,listing)
            and nearPoint(task.moving,task.spot) then position(task.moving,record) end
        release()
        removeMarker()
    end

end
for _,item in ipairs(entries) do bind(item) end
vise.exports.provide("off_the_grid.motorhome.v1",function(id,pin)
    local item=byId[id]
    if item then return item.campLink(pin) end
end)
log("0.16.14 ready. Trailer pickup and buyback active.")

local function kitRequest(which)
    local ok,why=pcall(vise.events.emit,"rolling_home.backcountry.v1",which)
    if not ok or why==false then log("Camp Kit unavailable");return end
    close()
end
local function drawPage()
    if current then return current.draw() end
    local rows={}
    local function add(text,fn)
        rows[#rows+1]={kind="action",label=text,on_select=fn}
    end
    if view=="catalog" then
        app.subtitle="Runs great. Mostly downhill."
        add("Motorhomes",function() browse("Motorhomes") end)
        add("Trailers",function() browse("Trailers") end)
        add("My purchases",function() browse("My purchases") end)
        add("Backcountry",function() browse("Backcountry") end)
        add("Close",close)
    elseif view=="Backcountry" then
        app.subtitle="Backcountry"
        add("Open Camp Kit",function() kitRequest("open") end)
        add("Add Camp Kit to wheel",function() kitRequest("wheel") end)
        add("Back",catalog)
    else
        app.subtitle=view
        for _,item in ipairs(entries) do
            local detail=item.summary()
            if view==item.group or (view=="My purchases" and (detail=="Owned" or detail=="Stored" or detail=="Collecting" or detail=="Pickup" or detail=="Review")) then
                add(item.name.."   /   "..detail,item.open)
            end
        end
        if #rows==0 then rows[1]={kind="info",label="No purchases yet"} end
        add("Back",catalog)
    end
    app:set_rows(rows)
    refresh=false
end
-- Keep the copy and highlight live. The banner is exactly 3:1.
local function storefront(x,y,w,h)
    local ui=vise.ui
    local th=app.theme
    local count=#app.rows
    local height=math.min(w/3,h-count*32-10)
    if height>=36 then
        local ok,drawn=pcall(ui.draw_image,"off_the_grid_crazy_als_banner.png",x+(w-3*height)/2,y,3*height,height,1,1,1,1)
        if ok and drawn then y=y+height+10;h=h-height-10 end
    end
    local step=math.min(40,math.floor(h/math.max(1,count)))
    for i,row in ipairs(app.rows) do
        local selected=i==app.selected
        local color=th.text
        if row.kind=="info" then
            color=i==2 and th.accent or th.muted
        else
            local fill=selected and th.row_selected or th.row_bg
            ui.draw_rect(x+2,y,w-4,step-4,fill[1],fill[2],fill[3],1,6)
            if selected then ui.draw_rect(x+2,y+2,4,step-8,1,.63,.22,1,2) end
        end
        ui.draw_text(x+12,y+math.max(0,(step-20)/2),row.label,color[1],color[2],color[3],1)
        y=y+step
    end
end
local function phoneTick(now)
    if not tile and now>=nextRegister then
        nextRegister=now+3
        if not api or not phone or not vise.ui.available() then return end
        if not icon then icon=picture() end
        if not icon then return end
        local id,why=phone.app_add("rolling_home.crazy_als",NAME,icon)
        if type(id)~="number" or id==0 then log(why);return end
        tile=id;log("Phone tile registered")
    end
    if not tile then return end
    local id,why=phone.app_poll(tile)
    if why=="not_found" then close();tile=nil;return end
    if id~=tile and not view then return end
    local state=phone.screen_state()
    if not phone.is_open() or type(state)~="table" or not state.home_active or state.home_fill_active then close();return end
    if not view then
        if state.native_overlay_busy and state.overlay_token~=tile then return end
        if not phone.overlay_set(tile,true,NAME) then return end
        homeEpoch=state.home_clear_generation
        catalog()
    elseif homeEpoch~=state.home_clear_generation or (state.overlay_token and state.overlay_token~=tile) then
        close();return
    end
    if refresh then drawPage();return end
    if not rendered or now<guard then return end
    app:handle_input()
    if view and refresh then drawPage() end
end
app=PhoneApp.create_app({
    id="rolling_home.crazy_als",title=NAME,on_back=back,
    theme={bg={.045,.12,.15,1},header_bg={.05,.26,.29,1},accent={1,.63,.22,1},
        row_bg={.085,.20,.23,1},row_selected={.16,.35,.36,1},
        text={1,.96,.86,1},muted={.86,.90,.82,1}}
})
local hasScreen,handset=pcall(function()
    return require("shared/phone_handset")(app,NAME,false,log,function() rendered=true end)
end)
if not hasScreen then log("Handset unavailable "..tostring(handset));handset=nil end
local nextError=0
local function tick()
    local now=clock()
    if not vise.native.available() then close();return end
    checked=false
    for _,item in ipairs(entries) do item.tick(now) end
    phoneTick(now)
end
vise.on_tick(function()
    local ok,err=pcall(tick)
    if not ok then
        close()
        if clock()>=nextError then log(err);nextError=clock()+6 end
    end
    if handset then handset.step(clock()) end
end)
vise.ui.on_hud(function()
    if view and app.visible and not (handset and handset.active()) then
        local ok=pcall(function()
            local branded=(view=="main" or view=="catalog") and PhoneApp.screen_pixels().h>=112+#app.rows*26
            app:draw(branded and storefront or nil)
        end)
        rendered=ok
    end
end)
vise.on_unload(function()
    close()
    if handset then handset.stop() end
    for _,item in ipairs(entries) do item.stop() end
    if tile then pcall(phone.app_remove,tile) end
    if icon then pcall(api.picture_release,icon) end
end)

