-- Off the Grid | one grill portion per playable character, owned by the rear script.
-- No inventory GUIDs, cabinet keys, spawned food objects or Fishing Leonida save edits.
return function(note,Menu)
    local M={}
    local Kit=require("off_the_grid_provisions")(note)
    M.kit=Kit
    local call=vise.native.call
    local ZERO=string.rep(string.char(0),16)
    local KEY="Rolling Home cookout v1"
    local slots={[0x072B3FF4]=1,[0xD058819F]=2}
    local SCENARIO=0x53DFBB0E -- prop_flattopgrill_cook_meat
    local api=vise.gameui
    local jump,reload=vise.joaat("INPUT_JUMP"),vise.joaat("INPUT_RELOAD")
    local enter=vise.joaat("INPUT_ENTER")
    local sprint=vise.joaat("INPUT_SPRINT")
    local labels={["0"]="Take grill pack",R="Return grill pack",B="Take burger",C="Take charred burger",
        H="Take hot dog",D="Take charred hot dog",U="Undercooked burger",W="Undercooked hot dog"}
    local function meal(code)
        if code=="B" or code=="C" or code=="U" then return "burger" end
        if code=="H" or code=="D" or code=="W" then return "hot dog" end
    end
    -- The single portion may hold an unclaimed meal from an earlier session.
    -- Leave it at the grill until the player explicitly trades it for a pack.
    local function stockLabel(code)
        if meal(code) then return "Swap meal for grill pack" end
        return labels[code]
    end
    local hints,homeHints={},{}
    for v in pairs(labels) do
        local label=stockLabel(v)
        hints[v]={{"square",label},{"tri","Take Pindayho"}}
        homeHints[v]={{"square",label}}
    end
    local grillRows={{"tri","Use grill"}}
    local job,blockUntil=nil,0
    local function state(ped)
        if not api or not api.save_get or not api.save_set or not vise.native.available()
            or vise.story.is_mission_active()~=false or call("PLAYER::PLAYER_PED_ID","->h")~=ped then return end
        local i=slots[call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)]
        if not i then return end
        local gen,s,err=api.save_get(KEY)
        if type(gen)~="number" or err then return end
        if s==nil then s="00" end
        if type(s)~="string" or not s:match("^[0RBCHDUW][0RBCHDUW]$") then return end
        return {gen=gen,i=i,s=s,food=s:sub(i,i),token=tostring(gen)..":"..i..":"..s}
    end
    local function change(ped,st,value)
        local fresh=state(ped)
        if not fresh or fresh.token~=st.token then return false end
        local s=st.s:sub(1,st.i-1)..value..st.s:sub(st.i+1)
        return api.save_set(KEY,st.gen,s)==true
    end
    local function handsFree(ped)
        return call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","h->h",ped)==ZERO
            and call("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK","h,b->b",ped,true)==false
    end
    M.handsFree=handsFree
    local function idle(ped)
        return handsFree(ped) and call("TASK::PED_HAS_USE_SCENARIO_TASK","h->b",ped)==false
            and call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",ped,true)==false
            and call("TASK::IS_PED_EXITING_SCENARIO","h,b->b",ped,true)==false
    end
    function M.handed(ped,token)
        local st=state(ped)
        if not st or st.token~=token or not meal(st.food) then return false end
        return change(ped,st,"0")
    end
    local function takeCooked(ped,st)
        local kind=meal(st.food)
        if kind and M.serve and M.serve(ped,kind,st.token,vise.time.clock(),nil,st.food=="U" or st.food=="W") then return "Taking "..kind end
        return "Meal saved. Free your hands first"
    end
    local function stock(ped,st)
        if job or not idle(ped) then return "Finish the current action first" end
        local take=st.food~="R"
        if not change(ped,st,take and "R" or "0") then return "No change. Check story save" end
        return take and "Grill pack ready. Choose burger or hot dog at the grill" or "Grill pack returned"
    end
    -- A menu opened before a save load or character change cannot spend the new portion.
    function M.fridge(ped,expected)
        local st=state(ped)
        if not st or job then return nil end
        if expected==nil then return stockLabel(st.food),st.token end
        if st.token~=expected then return "Check the fridge again" end
        return stock(ped,st)
    end
    local function block(button)
        local result,err=call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,button,true)
        return result~=false and not err
    end
    local function square()
        local a,b=block(jump),block(reload)
        return vise.input.just_pressed("G") or (a and b and vise.input.pad_just_pressed("SQUARE"))
    end
    function M.cooler(ped,now,home)
        local st=state(ped)
        if not st then return end
        if square() and now>=blockUntil then
            blockUntil=now+.5
            note(stock(ped,st))
            return nil,true
        end
        return home and homeHints[st.food] or hints[st.food]
    end
    local function own(ped)
        return call("PED::IS_PED_USING_SCENARIO_HASH","h,u32->b",ped,SCENARIO)==true
    end
    function M.stop(why)
        local t=job
        if not t then return end
        job=nil
        if t.picking then pcall(Menu.close) end
        blockUntil=vise.time.clock()+.55
        if t.asked then
            pcall(function()
                if vise.native.available() and call("PLAYER::PLAYER_PED_ID","->h")==t.ped
                    and vise.story.is_mission_active()==false and api.save_get(KEY)==t.st.gen
                    and slots[call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)]==t.st.i
                    and call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",t.ped,false,false,false)==false
                    and own(t.ped) then
                    -- A normal exit can keep the cook loop running through the
                    -- entire pickup window. Only interrupt our own grill task.
                    local ok,result,err=pcall(call,"TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",t.ped,false,false)
                    if not ok or result==false or err then
                        call("TASK::CLEAR_PED_TASKS","h,b->",t.ped,true)
                    end
                end
            end)
        end
        if why then note(why) end
    end
    function M.active() return job end
    local function fish(cmd,t,index)
        if not vise.exports or not vise.exports.call then return false,"Fishing Leonida link unavailable" end
        local ok,a,b=pcall(vise.exports.call,"rolling_home.fish.v1",cmd,t.ped,t.ticket or "",index or 0)
        if not ok or a==nil then return false,"Install the matching Fishing Leonida script" end
        return a,b
    end
    local function fireRows(t,rows,choices)
        local function add(text,key,enabled)
            rows[#rows+1]={text=text,enabled=enabled}
            choices[#rows]=key
        end
        local function count(i) return Kit.count(t.supplies,i,t.tent) end
        add("Roast hot dog   x"..count(1),"hot dog",count(1)>0)
        if t.st.food=="R" then add("Roast hot dog   /   Grill pack","pack",true) end
        add("Cook fish sandwich   /   Fishing Leonida","fish",true)
        add(t.tent and "Brew coffee   x"..count(2) or "Brew coffee   /   RV","brew",not t.tent or count(2)>0)
        if count(3)>0 then add("Baked beans   x"..count(3).."   (stored)",nil,false) end
        if count(4)>0 then add("Marshmallows   x"..count(4).."   (stored)",nil,false) end
        add("Cancel","cancel",true)
    end
    local function display(t,page)
        local rows,choices={},{}
        if page then
            local first=(page-1)*9+1
            for i=first,math.min(#t.fish,first+8) do
                rows[#rows+1]=t.fish[i];choices[#rows]=i
            end
            if page>1 then rows[#rows+1]="Previous";choices[#rows]="prev" end
            if first+8<#t.fish then rows[#rows+1]="Next";choices[#rows]="next" end
            rows[#rows+1]="Back";choices[#rows]="back"
        elseif t.fire then fireRows(t,rows,choices)
        else
            if meal(t.st.food) then
                rows={labels[t.st.food],"Fish from cooler","Cancel"}
                choices={"retrieve","fish","cancel"}
            else
                rows={"Burger","Hot dog","Fish from cooler","Cancel"}
                choices={"burger","hot dog","fish","cancel"}
            end
        end
        if not Menu or Menu.open(rows,{stay_open=false})~=true then return M.stop("Grill menu unavailable") end
        t.page,t.choices=page,choices
    end
    function M.grill(r,now,trigger)
        if not trigger or now<blockUntil or job then return grillRows end
        local st=state(r.ped)
        if not st then return note("Grill unavailable. Check story save") end
        if not idle(r.ped) then return note("Free your hands first") end
        pcall(call,"STREAMING::_REQUEST_SCENARIO_TYPE_FOR_PED","h,u32,i32,i32->i32",r.ped,SCENARIO,0,0)
        job={h=r.h,ped=r.ped,p=r.p,grill=true,home=r.home,st=st,at=now,start=now,picking=true}
        display(job)
    end
    function M.fire(r,now,tent)
        if job or now<blockUntil or not idle(r.ped) then return end
        local st=state(r.ped)
        if not st then return note("Campfire unavailable. Check story save") end
        job={h=r.h,ped=r.ped,p=r.p,fire=true,tent=tent,st=st,at=now,start=now,picking=true,
            supplies=Kit.stock(r.ped)}
        display(job)
    end
    local function order(t,r,now)
        block(enter);block(jump);block(reload)
        if not idle(r.ped) then return M.stop("Free your hands first") end
        local event,i=Menu.update()
        if event~="picked" and event~="back" then return end
        local action=event=="back" and (t.page and "back" or "cancel") or t.choices[i]
        Menu.close()
        if not action or action=="cancel" then return M.stop() end
        if action=="retrieve" then M.stop();return note(takeCooked(t.ped,t.st)) end
        if action=="brew" and t.fire then
            local token=t.tent and Kit.receipt(t.supplies,2,true) or nil
            M.stop()
            if t.tent and (not token or not token.valid()) then return note("Check coffee supplies") end
            return M.brew(r,now,token)
        end
        if action=="fish" then
            local ticket,rows=fish(t.fire and "camp_list" or "list",t)
            if type(ticket)~="string" or type(rows)~="string" then return M.stop(rows or "No raw fish") end
            t.ticket,t.fish=ticket,{}
            for row in rows:gmatch("[^|]+") do t.fish[#t.fish+1]=row end
            if #t.fish==0 then return M.stop("No raw fish in your cooler") end
            return display(t,1)
        end
        if action=="back" then return display(t) end
        if action=="prev" then return display(t,t.page-1) end
        if action=="next" then return display(t,t.page+1) end
        local dx,dy=r.q.x-r.p.x,r.q.y-r.p.y
        local x,y=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",r.ped)
        local range=math.sqrt(dx*dx+dy*dy)
        if not x or not y or range<.4 or dx*x+dy*y<range*.50 then return M.stop("Stand back and face the grill") end
        if type(action)=="number" then
            local ok,why=fish("select",t,action)
            if ok~=true then return M.stop(why or "Select a raw fish again") end
            t.fishIndex=action
            if t.fire then
                t.receipt={valid=function() return fish("camp_check",t,t.fishIndex)==true end,
                    commit=function() return fish("camp_take",t,t.fishIndex)==true end}
            end
            action="fish"
        elseif t.fire then
            if action=="pack" and t.st.food=="R" then
                t.receipt={valid=function()
                    local st=state(t.ped)
                    return st and st.token==t.st.token
                end,
                commit=function() return change(t.ped,t.st,"0") end}
            elseif action=="hot dog" then t.receipt=Kit.receipt(t.supplies,1,t.tent) end
            if not t.receipt or not t.receipt.valid() then return M.stop("Check hot dog supplies") end
            action="hot dog"
        elseif t.st.food~="R" then return M.stop("Get a grill pack from the fridge or cooler") end
        t.picking,t.kind,t.side,t.start,t.at=nil,action,1,now,now
        t.flip={{"cross","Flip "..action}}
        t.serve={{"cross","Finish "..action}}
        if t.fire then
            -- Never request or clear a scenario for a standing cook.
            t.confirmed=true
            vise.log("[RH Fire] Cooking "..action)
            return t.flip
        end
        local heading=call("ENTITY::GET_ENTITY_HEADING","h->f32",r.ped)
        if type(heading)=="number" then
            -- Skip the entrance sequence. Bound the loop even on script unload.
            local ok,result,err=pcall(call,"TASK::TASK_START_SCENARIO_IN_PLACE_HASH",
                "h,u32,i32,b,u32,f32,b->",r.ped,SCENARIO,18000,false,0,heading,false)
            t.asked=ok and result~=false and not err
        end
        if not t.asked then return M.stop("Could not start grilling") end
        vise.log("[RH Grill] Requested "..action)
    end
    function M.tick(r,now)
        local t=job
        if not t then return end
        if not r or (t.fire and (not r.fire or not idle(r.ped))) or (not t.fire and not r.grill) or r.h~=t.h or r.ped~=t.ped or now<t.at or now-t.start>(t.picking and 60 or 17.75)
            or not handsFree(t.ped) then return M.stop("Grilling stopped") end
        local st=state(t.ped)
        if not st or st.token~=t.st.token then return M.stop("Grilling stopped") end
        if t.picking then return order(t,r,now) end
        block(enter);block(jump);block(reload)
        local masked=block(sprint)
        if t.fire and vise.input.pad_just_pressed("CIRCLE") then return M.stop("Cooking cancelled") end
        local cooking=t.fire or (own(t.ped) and call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",t.ped,true)==true)
        if not t.confirmed then
            -- A scenario request can precede the actual animation by seconds.
            if now-t.start>5 then return M.stop("Grill animation did not start") end
            if not cooking then t.seen=nil;return end
            t.seen=t.seen or now
            if now-t.seen<.35 then return end
            t.confirmed,t.at=true,now
            vise.log(string.format("[RH Grill] Active after %.2fs",now-t.start))
        elseif not cooking then
            -- The cook loop can briefly report no scenario between clips.
            -- Freeze the bar through a short gap, never through another task.
            t.gap=t.gap or now
            if call("TASK::IS_PED_ACTIVE_IN_SCENARIO","h,b->b",t.ped,true)~=false or now-t.gap>.45 then return M.stop("Grilling interrupted") end
            return
        elseif t.gap then
            t.at=t.at+(now-t.gap)
            t.gap=nil
        end
        local age=now-t.at
        local pressed=(masked and vise.input.pad_just_pressed("CROSS")) or vise.input.just_pressed("G")
            or (t.side==2 and vise.input.just_pressed("T"))
        -- Ignore carry-over input from the flip. A fresh take during
        -- the orange part of the second side is intentionally underdone.
        local early=t.side==2 and age>=.40 and age<3 and pressed
        if early or age>=6 or (age>=3 and pressed) then
            if age>=6 then t.charred=true end
            if t.side==1 then
                t.side=2;t.at=now
                vise.log(string.format("[RH Grill] Flip %.2fs",age))
                return t.serve
            end
            vise.log(string.format("[RH Grill] Finish %.2fs",age))
            if t.fire then
                M.stop()
                if early and t.fishIndex then return note("Undercooked. Fish is still in your cooler") end
                local token=t.receipt
                if not token or not token.valid() then return note("Ingredients changed. Try again") end
                local dish=t.fishIndex and "Sandwich" or "hot dog"
                if not M.serve(t.ped,dish,token,now,nil,early,false,t.tent) then
                    return note("Free your hands. Ingredients kept")
                end
                if early then note("Undercooked. Eating this may cost health") end
                return
            end
            if t.fishIndex then
                if early then return M.stop("Undercooked. Raw fish stayed in your cooler") end
                local ok,why=fish("finish",t,t.fishIndex)
                M.stop()
                if ok==true then return note("Grilled fish returned to your cooler") end
                return note(why or "Fishing Leonida unavailable. Check your catch")
            end
            local result=t.kind=="hot dog" and (t.charred and "D" or "H") or (t.charred and "C" or "B")
            if early then result=t.kind=="hot dog" and "W" or "U" end
            local done=change(t.ped,t.st,result)
            M.stop()
            if not done then return note("Could not save meal. Check your grill pack") end
            local fresh=state(t.ped)
            if fresh and fresh.i==t.st.i and fresh.gen==t.st.gen and fresh.food==result then
                if M.serve and M.serve(t.ped,t.kind,fresh.token,now,nil,early,true) then
                    if early then note("Undercooked. Eating this may cost health") end
                    return
                end
            end
            return note(labels[result].." at the grill")
        end
        return t.side==1 and t.flip or t.serve
    end
    function M.hud(line)
        local t=job
        if not t or t.picking then return end
        if not t.confirmed then return line("Preparing grill...",1,false) end
        local dt=(t.gap or vise.time.clock())-t.at
        local w,h=vise.ui.viewport_size()
        if not w or not h or w<320 or h<200 then return end
        local width=math.floor(math.min(.27*w,.43*h))
        local x,y=math.floor((w-width)/2),math.floor(h*.83)
        local rect=vise.ui.draw_rect
        local height=math.max(6,math.floor(h*.009))
        rect(x-4,y-4,width+8,height+8,.02,.02,.02,.94,3)
        rect(x,y,width/2,height,.76,.39,.12,1,0)
        rect(x+width/2,y,width/2,height,.16,.69,.39,1,0)
        rect(x+math.max(0,math.min(1,dt/6))*width-2,y-4,4,height+8,1,1,1,1,1)
        if t.side==2 and dt<3 then
            line("UNDERCOOKED   |   Wait for green before finishing",1,false)
            return
        end
        local action=t.side==1 and "Flip [X / G]" or "Finish [X / G]"
        line((t.side==1 and "FIRST SIDE" or "SECOND SIDE").."    "..action..(dt>=3 and " now" or " in the green"),1,false)
    end
    return M
end
