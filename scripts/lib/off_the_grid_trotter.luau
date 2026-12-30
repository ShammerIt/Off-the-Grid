-- 1995 Trotter, vehicle-local metres. +X right, +Y forward, +Z up.
-- Regions use {minX,maxX,minY,maxY[,minZ,maxZ]}. Camp headings are radians.
-- Use a separate table and distinct permanent id for every new model.
return {
    id="trotter", name="Trotter", enabled=true,
    model="0x2559BA9E0E35B891", -- vise-validate: model-hash
    search=9.0, cabinRadius=8,
    hull={halfWidth=1.74,halfLength=7.25,resetLow=-1.1,resetHigh=.40,
        boardingRange=10,exitRange=9,forgetRange=12},
    doors={side=2,rear=5,panels={2,5},count=2},
    features={side=true,seatTransfer=true,rear=true,camp=true,hitch=true,
        bed=true,dinette=true,sink=true,fridge=true,cabinet=true},
    entry={
        anchor={x=2.03,y=-.34,z=-.27}, inside={x=0,y=1.19,z=.88}, landing={x=0,y=1.20,z=.58},
        side={1.80,3.15,-5.9,5.9}, heightTolerance=.35, radius=1.05,
        prompt={2.30,3.05,-.95,.65}, clearance=2.25, maxClear=4.25, closeSpan=1.25,
        watchMin=1.93, nearby={-1.1,1.6,-4.6,2.3,-.40,1.35},
        settled={-.49,.38,-.25,1.79,.55,1.10}, openX=1.65, openZ=0,
        step={1,1.60,0,.45}, rise={.05,.82,.50,.79}, -- X and Z bounds
        capture={-.15,.12,.70,1.30,.76,.99}, forwardY=.90,
    },
    exit={
        manual={-1.1,1.8,-4.7,3.55,-.55,1.4},
        landing={1.35,2.25,-1.05,.66,-.52,.70},
        aisle={-.50,.45,-.60,1.80,.45,1.15}, stairs={0,3.15,-1.05,.66,-.52,1.10},
        turnX=.45,turnY=0,turnSpan=.55,turnZ=.55,
        step={.52,1.35,.14,.90}, lowerX=1.90, lowerZ=.35, walkMin=.4, walkMax=1.95,
        doorway={-.40,.30,-.55,.65,.65,1.08}, front={-.40,.30,-.10,1.65,.65,1.08},
    },
    driver={
        seated={-.90,-.60,2.1,2.5,.25,.61}, outside={1.48,2.15,-.45,.25,-.52,.10},
        start={-.60,-.30,2.10,2.55,.62,1.02}, rise={-.55,-.18,1.65,2.55,.77,1.02},
        passX=.45,passY=.65,capture={-.25,.05,.85,1.30,.76,.99},
    },
    cabin={
        floor={-1.10,1.10,-4.7,3.55,.38,1.30}, aisle={-.60,.80,-4.24,1.79,.60,1.10},
        survey={-.495,.885,-4.245,1.795}, doorSafe={-.50,.38,-4.25,1.80,.50,1.12},
        facilities={-.50,.80,-4.24,-.65,.60,1.04}, wardrobe={-.50,.80,-4.24,-2.30,.60,1.04},
        sink={-.90,.90,-2.05,-.50,.45,1.20}, sinkRadius=.42, useRadius=.55,
        recovery={-.45,.45,-3.45,1.50,.60,1.10},
    },
    bed={
        initial={x=0,y=-5.05,z=1.14,rot=0,offset=-.65},
        limits={-.70,.70,-5.75,-4.35,.90,1.65}, low=-1.10,high=.15,minRoot=.15,
        approach={-.50,.50,-4.24,-3.45}, pose={-1.05,1.05,-6,-3.30,.10,2.40},
        release={-1.05,1.05,-6,-2.50,.10,2.40}, wake={x=0,y=-2.95,z=.66},
        wakeRadius=.28,wakeSpan=.35,wakeLow=.60,wakeHigh=1.04,
    },
    dinette={
        -- Cushion marker and animation origin use different heights.
        initial={x=-.79,y=-1.86,z=1.24,offset=-1.12,rot=0},seatRoot=.12,
        limits={-1.28,-.45,-2.50,-.20,1.03,1.40},low=-1.65,high=-.15,minRoot=-.24,maxRoot=1.10,
        approach={-.50,.50,-2.50,-.65}, pose={-1.46,.45,-2.85,.18,-.36,1.85},
        faceX=-1,faceY=0,faceMin=.74, seatA=-1.86,seatB=-.64,mid=-1.25,
    },
    rear={radius=9.3, width=1.46,minY=-9,maxY=-5.95,z=-.27,heightTolerance=.54},
    camp={
        -- semantic names keep the cooler and fire interactions independent of list order
        -- Folded chair model faces opposite its forward vector.
        {kind="chair",model="prop_am_chair_fold_01a",x=3.75,y=-1.65,heading=0.881592654},
        {kind="chair",model="prop_am_chair_fold_01a",x=3.75,y=-4.45,heading=2.261592654},
        {kind="cooler",model="prop_am_coolbox_03a",x=3.45,y=-3.05,heading=0},
        {kind="grill",model="prop_am_beach_bbq_02a",x=5.75,y=.05,heading=0},
        {kind="fire",model="prop_am_orn_stones_01b",x=5.45,y=-3.05,heading=0},
    },
}
