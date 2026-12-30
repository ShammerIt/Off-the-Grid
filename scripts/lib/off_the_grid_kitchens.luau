-- Map-wide fixture detection. No property file writes, entity changes or new props.
return function(Menu,note,same,pos,dist,stopped)
    local K={}
    local models={}
    local function add(kind,name,shared)
        local id=name:sub(1,2)=="0x" and name or vise.mm3_64(name)
        models[#models+1]={kind=kind,model=id,shared=shared}
    end
    add("grill","prop_am_bbq_08a",true)
    add("grill","prop_am_bbq_08b",true)
    add("grill","prop_am_beach_bbq_02a")
    add("fridge","0x4AB6E467100191DC") -- vise-validate: model-hash
    add("fridge","0x132342C7EEB5D4E3") -- vise-validate: model-hash
    add("fridge","0xC101B6CEC6215DFC") -- vise-validate: model-hash
    for _,n in ipairs({"01a","02a","03a","04a","05a","06a","07a","09a","smoker_01a"}) do add("grill","prop_am_bbq_"..n) end
    for _,n in ipairs({"01a","01c","01d","02a","half_01a","half_01b","chest_01a"}) do add("fridge","prop_am_fridge_"..n) end
    for _,n in ipairs({"hotel_fridge_01a","bar_fridge_01a","bar_fridge_02a","bar_fridge_03a","bar_fridge_04a","bar_fridge_05a","conv_fridge_01c","conv_fridge_02a",
        "wall_fridge_combo_03c","wall_fridge_combo_04a"}) do add("fridge","prop_am_"..n) end
    local bag=vise.mm3_64("prop_am_charcoal_bbq_fireking_01a")
    local call=vise.native.call
    local key="rolling_home_kitchen_marks_v1"
    local marks,editing,seen=nil,nil,nil
    local nextProbe,index,quiet=0,1,0
    local function valid(x) return type(x)=="number" and math.abs(x)<50000 end
    local function read()
        if marks then return true end
        local ok,t=pcall(vise.storage.get,key)
        if not ok or (t~=nil and type(t)~="table") then return false end
        for _,a in ipairs(t or {}) do
            if type(a)~="table" or not (a.kind=="grill" or a.kind=="fridge")
                or not valid(a.x) or not valid(a.y) or not valid(a.z) or not valid(a.dx) or not valid(a.dy) then return false end
        end
        marks=t or {}
        return true
    end
    local function nearest(p)
        local best,range=nil,.88
        if read() then
            for i,a in ipairs(marks) do
                local d=dist(a,p)
                if d<range then best,range=i,d end
            end
        end
        return best
    end
    local function facing(ped)
        local x,y=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",ped)
        if valid(x) and valid(y) and x*x+y*y>.8 then return x,y end
    end
    function K.shortcut()
        return (vise.input.is_down("CTRL") and vise.input.is_down("SHIFT") and vise.input.just_pressed("G"))
            or (vise.input.pad_is_down("L3") and vise.input.pad_just_pressed("DPAD_RIGHT"))
    end
    function K.open() return editing~=nil end
    function K.close()
        if editing then pcall(Menu.close);editing=nil end
    end
    function K.mark(r,event,choice,now)
        if not r or not stopped(r.ped) then return K.close() end
        if not editing then
            if not read() then return note("Kitchen marks unavailable") end
            local dx,dy=facing(r.ped)
            if not dx then return end
            local n=nearest(r.p)
            local rows={"Mark grill here","Mark fridge here",{text="Remove nearby mark",enabled=n~=nil},"Cancel"}
            if Menu.open(rows,{stay_open=false,x=r.p.x,y=r.p.y,z=r.p.z})==true then
                editing={p=r.p,ped=r.ped,dx=dx,dy=dy,at=now,n=n}
            end
            return
        end
        local t=editing
        if r.ped~=t.ped or dist(r.p,t.p)>.25 or now-t.at>35 or event=="back" then return K.close() end
        if event~="picked" then return end
        K.close();quiet=now+.45;seen=nil
        if choice~=1 and choice~=2 and choice~=3 then return end
        local out={}
        for i,a in ipairs(marks) do if i~=t.n then out[#out+1]=a end end
        local msg="Kitchen mark removed"
        if choice==3 then
            if not t.n then return end
        else
            if #out>=64 then return note("Kitchen marks full") end
            out[#out+1]={kind=choice==1 and "grill" or "fridge",x=t.p.x,y=t.p.y,z=t.p.z,dx=t.dx,dy=t.dy}
            msg=choice==1 and "Grill marked" or "Fridge marked"
        end
        if vise.storage.set(key,out)~=true then return note("Kitchen mark could not be saved") end
        marks=out;note(msg)
    end
    local function closest(p,model,range)
        local h=call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",p.x,p.y,p.z,range,model,0,false)
        if same(h,model) then return h end
    end
    local function station(ped,p,h,q,kind)
        return {home=true,h=h,ped=ped,p=p,q=q,grill=kind=="grill",fridge=kind=="fridge"}
    end
    local function inspect(ped,p,dx,dy,prop,exclude,active)
        if not prop or prop.h==exclude or not same(prop.h,prop.info.model) then return end
        local q=pos(prop.h)
        if not q or math.abs(q.z-p.z)>1.55 then return end
        local x,y=q.x-p.x,q.y-p.y
        local d=math.sqrt(x*x+y*y)
        if d>1.55 or (not active and (d<.35 or x*dx+y*dy<.68*d)) then return end
        if not stopped(prop.h) or call("ENTITY::IS_ENTITY_VISIBLE","h->b",prop.h)~=true then return end
        if not active and call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","h,h,b,b->b",ped,prop.h,true,false)~=true then return end
        -- Fish Basket places a bag next to its open/closed gas grills.
        if prop.info.shared and not active and closest(q,bag,2.3) then return end
        return station(ped,p,prop.h,q,prop.info.kind)
    end
    function K.find(ped,p,target,exclude)
        local now=vise.time.clock()
        if now<quiet then return end
        local active=target and target.st~=nil
        if target and (ped~=target.ped or dist(p,target.p)>.85) then return end
        if not active and not stopped(ped) then return end
        local dx,dy=facing(ped)
        if not dx then return end
        local n=nearest(p)
        if n then
            local a=marks[n]
            local id="kitchen:"..n
            if (not target or target.h==id) and (active or dx*a.dx+dy*a.dy>.72) then
                return station(ped,p,id,{x=a.x+a.dx,y=a.y+a.dy,z=a.z},a.kind)
            end
        end
        if seen then
            local r=inspect(ped,p,dx,dy,seen,exclude,active)
            if r and (not target or target.h==r.h) then return r end
            seen=nil
        end
        if target or now<nextProbe then return end
        nextProbe=now+.14
        -- Six probes per idle scan. Walking, driving and active jobs never run this loop.
        for _=1,6 do
            local info=models[index]
            index=index%#models+1
            local h=closest(p,info.model,2.25)
            if h and h~=exclude then
                local candidate={h=h,info=info}
                local r=inspect(ped,p,dx,dy,candidate,exclude,false)
                if r then seen=candidate;return r end
            end
        end
    end
    return K
end
