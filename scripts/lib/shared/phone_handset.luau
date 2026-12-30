-- Handset rendering. Public VISE native signatures and the 690x1206 phone
-- format are documented in dazacode/phone-kit (also credits vise-trailer
-- and Palmshift). This dealer draws the live rows directly with UI Kit.
-- The Back controls below are captured only while either app is open.
return function(app,NAME,fishing,log,onPaint)
    local call=vise.native.call
    local zero=string.rep(string.char(0),16)
    local function integer(n) return type(n)=="number" and n%1==0 end
    local function exists(h)
        return type(h)=="string" and h~=zero and vise.native.handle_valid(h)
            and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
    end
    local side=false
    -- The controller can report Circle on any of VISE UI Kit's menu,
    -- script-pad or frontend actions. The stock phone also listens for
    -- cellphone cancel. Do not let a single press reach both handlers.
    local actions={0x308588E6,0x22A3B800,0x156F7119,0xDD833287}
    local lastDown,releaseUntil,reported,pending=false,0,false,false
    local function blockActions(list)
        for _,id in ipairs(list) do
            for group=0,2,2 do
                local ok,value,why=pcall(call,"PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",group,id,false)
                if (not ok or why) and not reported then
                    reported=true
                    log("Phone control unavailable "..tostring(why or value))
                end
            end
        end
    end
    -- The phone app uses VISE keyboard and gamepad events directly. Keep the
    -- phone underneath it from also navigating or accepting the same input.
    -- No restriction is applied to the home grid or other phone apps.
    local phoneActions={
        -- Game menu, script pad and frontend mappings in ui_kit_game.
        0x43DBF61F,0x37933367,0xC7B5340A,
        0x911CB09E,0x0DC15ADD,0x6319DB71,
        0x4403F97F,0xB1DA5574,0x05CA7C52,
    }
    if fishing then
        for _,name in ipairs({"INPUT_PHONE","INPUT_CELLPHONE_SELECT","INPUT_CELLPHONE_UP",
            "INPUT_CELLPHONE_DOWN","INPUT_CELLPHONE_LEFT","INPUT_CELLPHONE_RIGHT"}) do
            local ok,id=pcall(vise.joaat,name)
            if ok and integer(id) and id~=0 then phoneActions[#phoneActions+1]=id end
        end
    end
    local function backDown()
        local input=vise.input
        if input and input.pad_is_down and input.pad_is_down("B") then return true end
        if input and input.pad_just_pressed and input.pad_just_pressed("B") then return true end
        for _,id in ipairs(actions) do
            if call("PAD::IS_CONTROL_PRESSED","i32,u32->b",0,id)==true then return true end
        end
        return false
    end
    local function updateBack(now)
        if not app.visible and now>=releaseUntil then lastDown=false;pending=false;return end
        local ok,held=pcall(backDown)
        if not ok then held=false end
        held=held or pending
        pending=false
        if app.visible or held or lastDown then blockActions(actions) end
        if held and not lastDown and app.visible and app._on_back then
            local from=app.subtitle or NAME
            releaseUntil=now+.45
            lastDown=true
            app._on_back()
            log("Circle: "..from.." -> "..(app.visible and (app.subtitle or NAME) or "grid"))
        end
        lastDown=held
    end
    -- The app's normal handler runs before step(). Reserve B for updateBack.
    -- Process raw selection and navigation exactly once. Also protect frames
    -- when the host skips handle_input during opening or a page transition.
    local captured,lastPage=false,nil
    local function capture()
        if not fishing or captured or not app.visible then return end
        captured=true
        blockActions(phoneActions)
    end
    local normal=app.handle_input
    if normal then
        app.handle_input=function(self)
            capture()
            local input=vise.input
            if input and input.pad_just_pressed and input.pad_just_pressed("B") then pending=true;return end
            local page=self.subtitle
            local action=normal(self)
            if fishing and action=="accept" then
                log("Select: "..tostring(page).." -> "..(self.visible and tostring(self.subtitle) or "grid"))
            end
            if not self.visible then lastPage=nil end
            return action
        end
    end
    local loaded,D=pcall(require,"ui_kit_draw")
    local available=loaded and type(D)=="table" and type(D.state)=="table"
    local screen,opened,failed,showOnPhone,art
    local navy,teal,paper={9,32,39,1},{16,70,76,1},{252,245,221,1}
    local cold,orange,card={180,215,208,1},{255,174,64,1},{22,54,61,1}
    if fishing then
        navy,teal,orange={9,24,46,1},{0,72,77,1},{255,201,47,1}
    end
    local function line(s,x,y,cap,color,width,right)
        local face="bold"
        local size=D.cap_size(cap,face)
        local length=D.measure(s,size,face)
        if length>width then size=size*math.max(.72,width/length) end
        D.text(s,x,y,{face=face,size=size,capline=true,max_width=width,
            align=right and "right" or "left",color=color})
    end
    local cells={dinghy=1,bombora=2,airgator=3,lurepredator=4,hemming=5,cretacean=6,kayak=7}
    local function preview(w,rows,sel)
        if not fishing then return false end
        local row=rows[sel]
        if not row or not row.species then
            for _,candidate in ipairs(rows) do
                if candidate.species then row=candidate;break end
            end
        end
        if row and row.species then
            if not row.portrait or not row.crop then return false end
            local width=math.min(w,608)
            local ok=pcall(D.image,row.portrait,(w-width)*.5,0,width,304,nil,row.crop)
            return ok
        end

        local key=(rows[sel] and rows[sel].boat) or (rows[1] and rows[1].listing)
        if key=="skivvy" then
            if not app.l20s then return false end
            return pcall(D.image,app.l20s,0,0,w,304)
        end
        if not app.boatSheet then return false end
        local slot=cells[key]
        if not slot then return false end
        local x,y=(slot%2)*.5,math.floor(slot/2)*.25
        local uv={x+.003,y+.003,x+.497,y+.247}
        local ok=pcall(D.image,app.boatSheet,0,0,w,304,nil,uv)
        if not ok then app.boatSheet=nil;log("Boat preview unavailable");return false end
        return true
    end
    local function menu()
        local w=D.width()
        local rows,n=app.rows,#app.rows
        local sel=app.selected or 1
        D.rect(0,0,w,1080,navy)
        D.rect(0,0,w,202,teal)
        local photo=preview(w,rows,sel)
        if photo then
            D.rect(0,304,w,8,orange)
            line(app.subtitle or NAME,26,340,25,paper,w-201)
            line((rows[sel] and rows[sel].species) and "CATCH" or "PREVIEW",w-26,344,17,cold,140,true)
        elseif fishing then
            if art then D.image(art,9,8,184,184) end
            line("FISHING",196,43,46,paper,w-214)
            line("LEONIDA",196,108,49,orange,w-214)
        elseif art then D.image(art,0,0,w,w/3)
        else line(NAME,34,75,48,paper,w-68) end
        if not photo then
            D.rect(0,202,w,8,orange)
            line(app.subtitle or NAME,30,242,29,paper,w-60)
        end
        local top=photo and 398 or 304
        local start=math.max(1,math.min(sel-6,n-6))
        local stride=math.min(110,(988-top)/math.max(1,math.min(n,7)))
        for i=start,math.min(n,start+6) do
            local row=rows[i]
            local y=top+(i-start)*stride
            local active=i==sel and row.kind~="info"
            local ink=active and navy or (row.kind=="info" and cold or paper)
            if row.kind~="info" then D.rect(22,y,w-44,stride-10,active and orange or card) end
            local name,amount=row.label:match("^(.-)%s+/%s+(.+)$")
            local mid=y+(stride-10)*.5
            if fishing and row.detail and row.detail~="" then
                line(row.label,45,mid-30,23,ink,w-90)
                line(row.detail,45,mid+6,18,active and navy or cold,w-90)
            elseif name and not fishing then
                line(name,45,mid-13,26,ink,w-283)
                line(amount,w-45,mid-12,24,active and navy or orange,172,true)
            else
                line(row.label,45,mid-13,27,ink,w-90)
            end
        end
        D.rect(0,1002,w,78,teal)
        line("Select   /   Back",32,1030,20,cold,335)
        line(tostring(sel).." / "..n,w-32,1030,20,paper,150,true)
    end
    local function heldPhone()
        local ped=call("PLAYER::PLAYER_PED_ID","->h")
        if not exists(ped) then return end
        local model=call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED","h->u32",ped)
        if not integer(model) or model==0 then return end
        local function isPhone(h)
            return exists(h) and call("ENTITY::GET_ENTITY_MODEL","h->u32",h)==model
        end
        local right=call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND","h->h",ped)
        if isPhone(right) then return right end
        local left=call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND","h->h",ped)
        if isPhone(left) then return left end
    end
    local function assigned()
        return call("HUD::_GET_ENTITY_RENDER_TARGET_ID","h,i32->i32",screen.object,0)
    end
    local function bindScreen(id)
        -- Build 1.0.2.1 dispatches this request and returns a constant.
        -- The held phone may still report its home ID while showing the app.
        local result,err=call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY","h,i32,i32->i32",screen.object,0,id)
        if err or result==false then error("phone screen assignment failed") end
    end
    local function retire(now)
        local s=screen
        if not s or not vise.native.available() then return end
        s.closing=true
        if s.bound and exists(s.object) then
            local active=assigned()
            if not integer(active) or active<0 then return end
            if active==s.id or (active==s.original and not s.undo) then
                -- Restore once even on a stale home ID. Only retry while
                -- our own target is still reported. Leave other apps alone.
                s.freeAt=nil
                if not s.undo or now-s.undo>.25 then bindScreen(s.original);s.undo=now end
                return
            end
        end
        s.freeAt=s.freeAt or now+.65
        if now<s.freeAt then return end
        local _,err=call("GRAPHICS::_DEALLOCATE_RENDER_TARGET","i32->",s.id)
        if not err then screen=nil end
    end
    local function paint()
        -- On the supported 1.0.2.1 build the default HUD target is always 0.
        local base=0
        local sw,sh=D.state.screen_w,D.state.screen_h
        D.begin_frame()
        if D.backend()~="game" then D.end_frame();error("game drawing unavailable") end
        if D.state.skipped then D.end_frame();return false end
        local before=D.state.faults
        local ok,err=pcall(function()
            D.set_screen(690,1206)
            local result,why=call("HUD::SET_TEXT_RENDER_ID","i32->",screen.id)
            if why or result==false then error("cannot select phone surface") end
            menu()
        end)
        -- The next script must always get the normal game HUD, even when
        -- drawing a menu row or loading an image failed.
        local back,result,why=pcall(call,"HUD::SET_TEXT_RENDER_ID","i32->",base)
        D.set_screen(sw,sh)
        D.end_frame()
        if not back or result==false or why then
            pcall(call,"HUD::SET_TEXT_RENDER_ID","i32->",base)
            error("HUD restore failed")
        end
        if not ok then error(err) end
        if D.state.faults~=before then error("phone sprite failed") end
        return true
    end
    local function display(now)
        local device=heldPhone()
        if not device then
            if not screen and now-opened<1.25 then return end
            error("phone not in hand")
        end
        if not screen then
            if art==nil then
                if fishing then art=D.picture("fishing_leonida/app_icon.png","fl_bass_header") or false
                else art=D.picture("off_the_grid_crazy_als_banner.png","rolling_home_dealer_banner") or false end
            end
            local id=call("GRAPHICS::_ALLOCATE_RENDER_TARGET","i32,i32,i32,b->i32",690,1206,28,false)
            if not integer(id) or id<=0 then error("phone allocation unavailable") end
            screen={id=id,object=device,frames=0}
        end
        local s=screen
        if s.object~=device then error("phone changed") end
        local drawn=paint()
        if drawn then s.frames=s.frames+1;s.lastPaint=now end
        if now-(s.lastPaint or opened)>2 then error("phone drawing stalled") end
        if not s.bound and s.frames<4 and now-opened>2 then error("phone frames unavailable") end
        if not s.bound and s.frames>=4 then
            local previous=assigned()
            if not integer(previous) or previous<=0 or previous==s.id then error("unknown original phone screen") end
            s.original,s.bound=previous,now
            bindScreen(s.id)
        end
        if not s.bound then return end
        local active=assigned()
        if active==s.id then
            if not s.confirmed then log("Handset confirmed for "..NAME) end
            s.confirmed=true
        elseif active==s.original then
            -- Both host scripts check that the phone is open, the grid is
            -- current and the overlay still belongs to this app each tick.
            -- Keep drawing into the original allocation without rebinding.
            if not s.reported and now-s.bound>=.25 then
                s.reported=true
                log("Handset staying active for "..NAME.." (home "..s.original..", app "..s.id..")")
            end
        elseif integer(active) and active>0 then
            error("another display owns the phone ("..active..")")
        else
            error("phone display unavailable: "..tostring(active))
        end
        if drawn and (s.confirmed or now-s.bound>=.25) then onPaint() end
    end
    local function step(now)
        showOnPhone=false
        if lastPage and not app.visible then log("Phone lost focus on "..lastPage) end
        capture()
        captured=false
        local okBack,errBack=pcall(updateBack,now)
        lastPage=fishing and app.visible and app.subtitle or nil
        if not okBack and not reported then reported=true;log("Circle input: "..tostring(errBack)) end
        if app.visible and vise.input and vise.input.is_down and vise.input.just_pressed
            and vise.input.is_down("CTRL") and vise.input.just_pressed(77) then
            side=not side
            opened,failed=nil,nil
        end
        if not app.visible or side then
            opened,failed=nil,nil
            if screen then pcall(retire,now) end
            return
        end
        if screen and screen.closing then pcall(retire,now);return end
        if not available or failed then
            if screen then pcall(retire,now) end
            return
        end
        opened=opened or now
        local ok,reason=pcall(display,now)
        if ok then showOnPhone=true;return end
        failed=true
        log("Handset fallback: "..tostring(reason))
        if screen then pcall(retire,now) end
    end
    return {step=step,active=function() return showOnPhone end,stop=function() pcall(retire,vise.time.clock()) end}
end
