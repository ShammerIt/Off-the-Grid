-- Crazy Al's RV's | 1995 Trotter | game dollars, local map coordinates
-- Landmarks adapted from GTA VI Landmarks Data by gtadb.org and contributors
-- https://map.gtadb.org (CC BY 4.0 https://creativecommons.org/licenses/by/4.0/)
-- via the installed Kerosene locations catalog. Shortened labels, area centers
-- and search radii for the dealer. The vehicle gets a clear spot at runtime.
local c={
    model="trotter", year="1995",price=12500,
    account=0x545AA73A, accountName="bank",
    -- Approximate search centres, not spawn positions. Local Key Lento
    -- anchor and https://gta6.dexo.gg/properties/safehouse (chapters 2-5).
    -- Chapter order: https://wantedleveldb.com/en/gta6/guides/story-homes-by-chapter/
    homes={
        {name="Jason's house",area="Key Lento",x=-2351.5,y=-5530.0},
        {name="Starlet Motel",area="Port Gellhorn",x=-5355,y=3462},
        {name="Bayside Apartments",area="Vice City",x=-473,y=1219},
        {name="Y Hotel",area="Vice Beach",x=2001,y=1582},
        {name="Pegassi Residences",area="Vice City",x=-19,y=-932}
    },
    lots={
        {id="keys",name="Key Lento",hint="Arrow Gas Station",x=-2151.5,y=-5219.0,z=0},
        {id="vice",name="Vice City",hint="Bus parking lot",x=-1575.5,y=-653,z=0},
        {id="port",name="Port Gellhorn",hint="Trailer park",x=-6799.5,y=3947.2,z=0},
        {id="north",name="Ambrosia",hint="Xero Gas Station",x=-2698.4,y=4179.4,z=0},
    },
    -- Fixed order for the v1 pantry save.
    stock={"Sandwich","Apple","Empanada","Granola Bar","Phat Chips","Bottled Water",
        "eCola","Sprunk","Blitz Berry Smoothie","Logger Beer"},
    byId={}
}
for _,lot in ipairs(c.lots) do c.byId[lot.id]=lot end
for chapter,h in ipairs(c.homes) do h.chapter=chapter;h.radius=76;h.z=0 end

-- Cache only static mission metadata. Read the current snapshot on every
-- visit to Delivery. Optional activities from older chapters may stay open.
local catalog
local function infer()
    local story=vise.story
    if not catalog then
        local list=story.list_missions()
        if type(list)~="table" or #list==0 then return end
        local index={}
        for _,entry in ipairs(list) do
            if entry.node and c.homes[entry.chapter] then index[entry.node]=entry end
        end
        catalog=index
    end
    local n=story.flow_active_count()
    if type(n)~="number" or n<1 or n>266 or n%1~=0 then return end
    local main,latest
    for i=0,n-1 do
        local node=story.flow_active_node(i)
        if type(node)~="number" or node==0 then return end
        local e=catalog[node]
        if e then
            latest=math.max(latest or 0,e.chapter)
            if e.category=="Story" then
                if main and main~=e.chapter then return end
                main=e.chapter
            end
        end
    end
    if main and main==latest and n==story.flow_active_count() then return c.homes[main] end
end
function c.storyHome()
    local ok,h=pcall(infer)
    if ok then return h end
end
return c

