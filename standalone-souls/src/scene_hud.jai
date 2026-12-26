HUD_INK :: Color.{0.91,0.93,0.88};
HUD_DIM :: Color.{0.56,0.65,0.68};
HUD_PANEL :: Color.{0.035,0.055,0.075};

scene_meter :: (font:u32,x:float32,y:float32,width:float32,label:string,current:float32,maximum:float32,color:Color) {
    text(font,x,y,label,color);
    text(font,x,y-18,tprint("% / %",cast(int)M.ceil(current),cast(int)maximum),HUD_INK);
    bar(x,y-31,width,5,.{0.16,0.22,0.24});
    if maximum>0 bar(x,y-31,width*bound(current/maximum,0,1),5,color);
}

scene_wrapped :: (font:u32,x:float32,y:float32,width:float32,source:string,color:Color) {
    // Native bitmap glyphs retain their size while the world projection resizes.
    // Keep wrapping conservative for the system fixed-pitch font.
    columns:=max(8,cast(int)(width/9));
    from:=0;
    for 0..1 {
        if from>=source.count break;
        end:=min(source.count,from+columns);
        if end<source.count {
            split:=end;
            while split>from && source[split]!=32 split-=1;
            if split>from end=split;
        }
        text(font,x,y-cast(float32)it*18,slice(source,from,end-from),color);
        from=end;
        while from<source.count && source[from]==32 from+=1;
    }
}

scene_hud :: (surface:*Surface,w:*World,token:string) {
    width:=cast(float32)surface.width; height:=cast(float32)surface.height;
    bar(0,height-116,width,116,HUD_PANEL);
    bar(0,height-117,width,1,.{0.17,0.32,0.34});
    text(surface.font,20,height-23,"CINDER HOLLOW",ICE);
    name:=string.{count=w.name_count,data=w.name.data};
    text(surface.font,max(195.0,width-240),height-23,tprint("%  |  Lv %",name,w.level),HUD_INK);
    meter_width:=max(30.0,(width-80)/3);
    scene_meter(surface.font,20,height-47,meter_width,"VITALITY",w.hp,w.max_hp,EMBER);
    scene_meter(surface.font,40+meter_width,height-47,meter_width,"STAMINA",w.stamina,w.max_stamina,ICE);
    scene_meter(surface.font,60+2*meter_width,height-47,meter_width,"FOCUS",cast(float32)w.fp,cast(float32)w.max_fp,.{0.55,0.65,0.95});
    text(surface.font,20,height-101,tprint("Ember %    Flasks %    Deaths %",w.runes,w.flasks,w.deaths),HUD_DIM);
    defeated:=0;
    for 0..2 if w.actors[it].state==.DEAD defeated+=1;
    objective:=ifx w.victorious then "COURTYARD LIBERATED" else ifx defeated<3 then tprint("SENTINELS  % / 3",defeated) else "THE WARDEN AWAKENS";
    text(surface.font,20,height-142,objective,EMBER);
    if defeated==3 && !w.victorious {
        boss_width:=min(460.0,width-40);
        bx:=(width-boss_width)/2;
        text(surface.font,bx,height-168,"THE HOLLOW WARDEN",HUD_INK);
        bar(bx,height-180,boss_width,6,STONE);
        bar(bx,height-180,boss_width*bound(w.actors[3].hp/180,0,1),6,EMBER);
    }
    bar(0,0,width,134,HUD_PANEL);
    bar(0,134,width,1,.{0.17,0.32,0.34});
    scene_wrapped(surface.font,20,113,width-40,w.notice,EMBER);
    text(surface.font,20,66,"WASD move  LMB/J light  SHIFT+LMB/K heavy",HUD_INK);
    text(surface.font,20,48,"SPACE roll  SHIFT sprint  RMB/F guard  R flask",HUD_DIM);
    if near(w.p,.{0,0.8,6},1.7) text(surface.font,20,28,tprint("SHRINE  |  Next level: % ember",w.level*100),ICE);
    else text(surface.font,20,28,ifx w.lost_runes>0 then tprint("Recover % ember from your fallen echo.",w.lost_runes) else "Watch the amber circles. Dodge before they fill.",ICE);
    text(surface.font,20,10,tprint("Smithing Stone [3]: %   U: reinforce (cost 2)",inventory_count(w.inventory,STONE_THREE)),HUD_DIM);
    if width>900 {
        mx:=width-130; my:=height-300;
        bar(mx-10,my-10,120,110,HUD_PANEL);
        text(surface.font,mx,my+82,"COURTYARD",HUD_DIM);
        for *actor:w.actors if actor.state!=.DEAD bar(mx+50+actor.p.x*4,my+8+(7-actor.p.z)*2.8,5,5,EMBER);
        bar(mx+50+w.p.x*4,my+8+(7-w.p.z)*2.8,5,5,ICE);
    }
    if w.lock_target>=0 text(surface.font,20,height-163,"LOCKED  |  TAB cycles targets",ICE);
    if w.actors[3].hp<90 && defeated==3 && !w.victorious text(surface.font,20,height-198,"PHASE II",EMBER);
    if w.death_time>0 {
        bar(width/2-160,height/2-35,320,85,HUD_PANEL);
        text(surface.font,width/2-130,height/2+15,"YOU FELL",EMBER);
        text(surface.font,width/2-130,height/2-12,"Returning to the shrine...",HUD_DIM);
    }
    if w.paused {
        bar(width/2-210,height/2-75,420,150,HUD_PANEL);
        text(surface.font,width/2-180,height/2+40,"PAUSED",ICE);
        text(surface.font,width/2-180,height/2+10,"ESC / ENTER / START  Resume",HUD_INK);
        text(surface.font,width/2-180,height/2-20,"Q/MMB/R-stick lock | TAB target",HUD_DIM);
        text(surface.font,width/2-180,height/2-48,"E/A shrine | R/X flask | F10 quit",HUD_DIM);
    }
    if w.victorious {
        panel_width:=min(520.0,width-40);
        x:=(width-panel_width)/2; y:=height/2-60;
        bar(x,y,panel_width,120,HUD_PANEL);
        bar(x,y+118,panel_width,2,ICE);
        text(surface.font,x+24,y+85,"THE HOLLOW IS QUIET",ICE);
        text(surface.font,x+24,y+55,"The warden has fallen. Your ember endures.",HUD_INK);
        text(surface.font,x+24,y+25,"ENTER / A  Begin another journey",EMBER);
    }
}
