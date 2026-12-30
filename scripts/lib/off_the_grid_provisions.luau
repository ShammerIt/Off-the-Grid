-- Off the Grid 0.16 | Each character has a pack and a tent stash in this story save.
-- No native inventory grants, vehicle references or entity handles in the payload.
return function(note)
    local M={}
    local api=vise.gameui
    local call=vise.native.call
    local key="Rolling Home trail provisions v1"
    local slots={[0x072B3FF4]=0,[0xD058819F]=8}
    local names={"Hot dogs","Coffee","Baked beans","Marshmallows"}
    local bundle={6,6,4,12}
    local initial="ok"..string.rep(",0",16)
    local function read(ped)
        if not api or not api.save_get or not api.save_set or vise.story.is_mission_active()~=false
            or call("PLAYER::PLAYER_PED_ID","->h")~=ped then return end
        local base=slots[call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)]
        if not base then return end
        local ok,g,s,err=pcall(api.save_get,key)
        if not ok or err or type(g)~="number" then return end
        if s==nil or s=="" then s=initial end
        if type(s)~="string" or #s>200 then return end
        local status=s:match("^(%a+),")
        if status~="ok" and status~="billing" then return end
        local q={}
        for v in s:gmatch(",(%d+)") do
            if #v>9 then return end
            q[#q+1]=tonumber(v)
        end
        if #q~=16 or status..","..table.concat(q,",")~=s then return end
        return {g=g,base=base,q=q,status=status,token=tostring(g).."/"..base.."/"..s,ped=ped}
    end
    local function same(st)
        local a=st and read(st.ped)
        return a and a.token==st.token
    end
    local function save(st,status,q)
        if not same(st) then return false end
        local ok,v=pcall(api.save_set,key,st.g,status..","..table.concat(q,","))
        return ok and v==true
    end
    function M.stock(ped)
        local st=read(ped)
        if st and st.status=="ok" then return st end
    end
    function M.buy(st,bank)
        if not same(st) or st.status~="ok" then return note("Reopen Camping Provisions") end
        local before=bank(0)
        if not before or before<0 then return note("Bank unavailable") end
        if before<25 then return note("Need $25 in the bank") end
        local q={}
        for i,n in ipairs(st.q) do
            q[i]=n+(bundle[i-st.base] or 0)
            if q[i]>999999999 then return note("Cannot save that many provisions") end
        end
        if not save(st,"billing",st.q) then return note("Order not saved") end
        local order=read(st.ped)
        if not order or order.status~="billing" or order.g~=st.g or order.base~=st.base
            or table.concat(order.q,",")~=table.concat(st.q,",") then return note("Order interrupted") end
        local after=bank(-25)
        if after==before-25 then
            if save(order,"ok",q) then return note("Camping Provisions added to pack") end
            if same(order) and bank(0)==after and bank(25)==before and save(order,"ok",order.q) then
                return note("Could not save provisions. Payment refunded")
            end
        elseif (after==-1 or after==before) and save(order,"ok",order.q) then
            return note("Payment declined")
        end
        note("Check provisions payment before retrying")
    end
    function M.count(st,i,tent)
        if not st then return 0 end
        return st.q[st.base+i]+(tent and st.q[st.base+i+4] or 0)
    end
    function M.receipt(st,i,tent)
        if M.count(st,i,tent)<1 then return end
        local index=st.base+i
        if tent and st.q[index+4]>0 then index=index+4 end
        return {valid=function() return same(st) end,commit=function()
            local q={}
            for k,v in ipairs(st.q) do q[k]=v end
            q[index]=q[index]-1
            return q[index]>=0 and save(st,"ok",q)
        end}
    end
    -- Each transfer is one save write. Neither side can change on its own.
    function M.storage(ped,open,r)
        local st=M.stock(ped)
        if not st then return note("Check provisions save or pending payment") end
        local rows,actions={},{}
        for i,name in ipairs(names) do
            local n=st.base+i
            rows[i]=name.."   Pack "..st.q[n].."   Tent "..st.q[n+4]
            actions[i]={st=st,i=i}
        end
        rows[5]="Weapons";actions[5]={weapons=true}
        rows[6]="Close"
        open("storage",rows,actions,r)
    end
    function M.transfer(a,open,r)
        if not a then return end
        local st,i=a.st,a.i
        if st.ped~=r.ped or not same(st) then return note("Reopen tent storage") end
        local n=st.base+i
        if not a.from then
            local rows,actions={},{}
            local function row(label,from,to,qty)
                if qty<1 then return end
                rows[#rows+1]=label.." "..names[i].."  x"..qty
                actions[#rows]={st=st,i=i,from=from,to=to,qty=qty}
            end
            for _,s in ipairs({{"Stow",n,n+4},{"Retrieve",n+4,n}}) do
                local qty=st.q[s[2]]
                row(s[1],s[2],s[3],math.min(qty,1))
                if qty>1 then row(s[1],s[2],s[3],qty) end
            end
            if #rows==0 then return note("Buy Camping Provisions at grocery shelves") end
            rows[#rows+1]="Cancel"
            return open("storage",rows,actions,r)
        end
        if st.q[a.from]<a.qty or st.q[a.to]+a.qty>999999999 then return note("Transfer unavailable") end
        local q={}
        for k,v in ipairs(st.q) do q[k]=v end
        q[a.from],q[a.to]=q[a.from]-a.qty,q[a.to]+a.qty
        if not save(st,"ok",q) then return note("Could not save transfer") end
        M.storage(r.ped,open,r)
    end
    local labels={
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
        [0xCC393D09]="Deever Tech",
        [0x3B209582]="Deever Tech DSG",
        [0xF8633A63]="Deever Tech DSG SMG",
        [0x7115D13A]="Deever Tech GLR40",
        [0x9BADFC50]="Double Action Revolver",
        [0xD5CBE3C6]="Double Barrel Shotgun",
        [0x63701876]="Duke 1922",
        [0x79ED8F18]="Duke 1922 Pistol",
        [0x298D4E30]="Duke 556",
        [0x54BE4720]="Duke 556 Assault Rifle",
        [0x63900E61]="Duke Mustang .357",
        [0x98FD64C0]="Duke Mustang .357 Revolver",
        [0x9A4E3D8B]="FF-50 Sniper",
        [0xE41ED6A6]="FF-SR Sniper",
        [0xF6850EB5]="FRA Assault Rifle",
        [0x29EB8AE0]="Fairview Kalinga .50",
        [0x73C0E6BD]="Fortune & Son Gorse 425",
        [0x13A8DC79]="Fortune & Son Laird 350",
        [0x3AA9EF96]="Girardi",
        [0x2E40179C]="Girardi AZ1200",
        [0xDA8C5BF2]="Girardi AZ1200 Shotgun",
        [0xB46F4EFE]="Girardi ES18",
        [0xBA57F42A]="Girardi ES18 Pistol",
        [0x362C337E]="Girardi ES9",
        [0x7A06F871]="Girardi ES9 Pistol",
        [0xA4C51AAE]="Girardi Super400",
        [0x90617EE6]="Girardi Super400 Shotgun",
        [0x218CBD7D]="Girardi Verro",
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
        [0x1CDD313E]="Hillinger Heathen",
        [0xACBF3E81]="Hillinger M306",
        [0xCF339C0D]="Hillinger M306 TMR",
        [0xD9B59571]="Hunting Sniper Rifle",
        [0xA4C79BDE]="KVGA-12 Shotgun",
        [0xE1697765]="KZ-59 Assault Rifle",
        [0x83E01A9B]="Kalinga .50 Pistol",
        [0x247975D7]="Klose",
        [0x5875B5DC]="Klose K17",
        [0x58A6DAA2]="Klose K17 MCD",
        [0xA3A53E1C]="Klose K17 MCD Pistol",
        [0x857A5CD9]="Klose K17 Pistol",
        [0xC856ABDF]="Kozlov",
        [0x01B42DD9]="Kozlov Hind",
        [0xFE23E55B]="Kozlov Hind Assault Rifle",
        [0x62315124]="Kozlov KVGA-12",
        [0x5DD5E66D]="Kozlov KZ-59",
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
        [0x2E304DF6]="Wortham",
        [0x241C85A2]="Wortham W-10",
        [0x77080F3E]="Wortham W-14",
        [0x5694B416]="Wortham W-22",
        [0x40C2BFB8]="Wortham WCR1",
        [0xE39FFE2C]="Zhang Wu",
        [0x817F229B]="Zhang Wu Type 9",
    }
    -- Virtual storage uses the existing story site transaction. Never remove,
    -- recreate or refill a gun. Packing clears the site and both characters' locks.
    local groups={GROUP_PISTOL="Pistol",GROUP_REVOLVER="Revolver",GROUP_RIFLE="Rifle",
        GROUP_SMG="SMG",GROUP_MG="MG",GROUP_SHOTGUN="Shotgun",GROUP_SNIPER="Sniper",GROUP_REPEATER="Repeater"}
    local function owner(ped)
        if call("PLAYER::PLAYER_PED_ID","->h")~=ped or vise.story.is_mission_active()~=false then return end
        local base=slots[call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",0)]
        if base then return base==0 and "A" or "B" end
    end
    local function tag(who,id) return string.format("|%s%08X",who,id) end
    function M.validRack(v)
        if type(v)~="string" or #v%10~=0 or #v>160 then return false end
        local seen={}
        for i=1,#v,10 do
            local token=v:sub(i,i+9)
            if not token:match("^|[AB][0-9A-F]+$") or token:sub(3)=="00000000" or seen[token] then return false end
            seen[token]=true
        end
        return true
    end
    local function carried(ped,id)
        return call("WEAPON::IS_PED_CARRYING_WEAPON","h,u32->b",ped,id)==true
    end
    local function unarmed(ped)
        local h=call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH","h->u32",ped)
        if type(h)=="number" and h>0 and h<4294967296 then return h end
    end
    local function list(ped,who,rack)
        local entries,seen={},{}
        local function add(id,stored,group)
            if seen[id] then return end
            seen[id]=true
            entries[#entries+1]={id=id,stored=stored,name=labels[id] or string.format("%s %04X",group or "Gun",id%65536)}
        end
        for i=1,#rack,10 do
            if rack:sub(i+1,i+1)==who then add(tonumber(rack:sub(i+2,i+9),16),true) end
        end
        local ok,cat=pcall(function() return vise.weapon.catalog() end)
        local available=ok and cat and cat.available and type(cat.weapons)=="table"
        if available then
            for _,w in ipairs(cat.weapons) do
                local id=w.hash
                if groups[w.group] and type(id)=="number" and id>0 and id<4294967296
                    and id%1==0 and not seen[id] and carried(ped,id) then add(id,false,groups[w.group]) end
            end
        end
        table.sort(entries,function(a,b)
            if a.stored~=b.stored then return a.stored end
            if a.name==b.name then return a.id<b.id end
            return a.name<b.name
        end)
        return entries,available
    end
    function M.weapons(r,a,open,record,commit)
        local who=owner(r.ped)
        if not who or (a.who and (who~=a.who or a.token~=record.token)) then return note("Reopen tent storage") end
        if a.back then return M.storage(r.ped,open,r) end
        local rack=record.rack or ""
        local entries,available=list(r.ped,who,rack)
        if a.id then
            for _,entry in ipairs(entries) do
                if entry.id==a.id and entry.stored==a.stored then
                    local key=tag(who,a.id)
                    local nextRack
                    if a.stored then
                        nextRack=rack:gsub(key,"",1)
                    else
                        if #rack>=160 then return note("Tent weapon storage full") end
                        if not unarmed(r.ped) then return note("Cannot holster weapons right now") end
                        nextRack=rack..key
                    end
                    if not commit(nextRack) then return note("Weapon storage unchanged. Try again") end
                    if a.stored and not carried(r.ped,a.id) then return note("Cleared tent entry. Gun no longer carried") end
                    return note((a.stored and "Retrieved " or "Stowed ")..entry.name)
                end
            end
            return note("Loadout changed. Reopen tent storage")
        end
        local rows,actions={},{}
        local page=a.page or 1
        if (page-1)*8>=#entries then page=1 end
        local function row(label,act)
            rows[#rows+1]=label
            act.weapons=true;act.who=who;act.token=record.token
            actions[#rows]=act
        end
        for i=(page-1)*8+1,math.min(page*8,#entries) do
            local e=entries[i]
            row((e.stored and "Retrieve " or "Stow ")..e.name,{id=e.id,stored=e.stored})
        end
        if #rows==0 then rows[1]={text=available and "No carried guns" or "Weapon catalog unavailable",enabled=false} end
        if #entries>page*8 then row("Next",{page=page+1}) end
        if page>1 then row("Previous",{page=page-1}) end
        row("Back",{back=true})
        open("storage",rows,actions,r)
    end
    local nextMessage,nextHolster=0,0
    function M.guard(ped,now,rack,snapshot)
        local id=call("WEAPON::GET_SELECTED_PED_WEAPON","h->u32",ped)
        if type(id)~="number" or id<=0 or not rack:find(string.format("%08X",id),1,true) then return end
        local who=owner(ped)
        if not who or not rack:find(tag(who,id),1,true) or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false then return end
        local st=snapshot()
        if not st or st.rack~=rack then return end
        local pid=call("PLAYER::GET_PLAYER_INDEX","->i32")
        if type(pid)=="number" and pid>=0 then call("PLAYER::DISABLE_PLAYER_FIRING","i32,b->",pid,true) end
        if now>=nextHolster or nextHolster-now>.30 then
            nextHolster=now+.22
            local empty=unarmed(ped)
            if empty and empty~=id then
                call("WEAPON::SET_CURRENT_PED_WEAPON","h,u32,b,i32,b,b,i32->",ped,empty,true,0,false,false,0)
            end
        end
        if now>=nextMessage or nextMessage-now>4 then
            nextMessage=now+4
            note((labels[id] or "Weapon").." stored at tent")
        end
    end
    return M
end
