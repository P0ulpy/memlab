#load "fighter.jai";
// Original procedural geometry; no game assets or inspector dependencies.
ground_ring :: (p:Vec,r:float32,width:float32,color:Color,progress:float32=1) {
    glBegin(7);
    for 0..47 {
        a:=cast(float32)it*M.TAU/48;
        b:=cast(float32)(it+1)*M.TAU/48;
        if cast(float32)it/48>=progress break;
        shade(color,0.8+0.2*M.sin(a));
        vertex(.{p.x+M.cos(a)*r,p.y,p.z+M.sin(a)*r});
        vertex(.{p.x+M.cos(b)*r,p.y,p.z+M.sin(b)*r});
        vertex(.{p.x+M.cos(b)*(r+width),p.y,p.z+M.sin(b)*(r+width)});
        vertex(.{p.x+M.cos(a)*(r+width),p.y,p.z+M.sin(a)*(r+width)});
    }
    glEnd();
}

scene_world :: (w:*World) {
    box(.{0,-0.5,-4},.{9.4,0.45,13.4},.{0.12,0.17,0.19});
    for row:-12..5 for column:-6..6 {
        tone:=0.75+0.035*cast(float32)((column*column+row*row)%6);
        box(.{cast(float32)column*1.38,-0.09,cast(float32)row*1.38},.{0.675,0.085,0.675},
            .{0.25*tone,0.30*tone,0.32*tone});
    }
    ground_ring(.{0,0.025,-4},5.7,0.07,.{0.43,0.38,0.26});
    ground_ring(.{0,0.03,-4},5.5,0.025,ICE);
    for side:int.[-1,1] {
        x:=cast(float32)side*9.5;
        box(.{x,0.35,-4},.{0.38,0.4,13.5},STONE);
        for 0..6 {
            z:=-16.0+cast(float32)it*3.8;
            box(.{x,0.25,z},.{0.9,0.25,0.9},STONE);
            box(.{x,2.1,z},.{0.45,1.65,0.45},STONE);
            box(.{x,3.8,z},.{0.7,0.15,0.7},STONE);
            // Staggered broken arches above the playable courtyard.
            if it%3!=1 {
                glPushMatrix(); glTranslatef(x,4.0,z);
                glRotatef(cast(float32)(-side)*25,0,0,1);
                box(.{cast(float32)(-side)*0.9,0,0},.{1.3,0.18,0.45},STONE);
                glPopMatrix();
            }
            box(.{x*0.91,1.1,z},.{0.3,0.1,0.3},.{0.13,0.16,0.18});
            gem(.{x*0.91,1.4+M.sin(w.clock*3+z)*0.06,z},0.18,EMBER,w.clock*35);
        }
    }
    // Distant, faceted silhouettes and a sealed sun gate.
    for -4..4 {
        x:=cast(float32)it*6.0;
        gem(.{x,-1,-31-cast(float32)(it*it)},5+cast(float32)((it*it)%3),.{0.09,0.14,0.18},0);
    }
    box(.{0,1.9,-17},.{9.5,2,0.4},STONE);
    box(.{0,2.2,-16.5},.{2.3,2.2,0.18},.{0.07,0.11,0.14});
    ring(.{0,2.4,-16.2},1.6,ifx w.victorious then ICE else EMBER);
    for -2..2 box(.{0,cast(float32)(it+2)*0.14,-16.0-cast(float32)it*0.3},.{2.7,0.08,0.23},STONE);
    // Shrine and recoverable ember are visually distinct from enemies.
    box(.{0,0.12,6},.{1.3,0.15,1},.{0.24,0.45,0.51});
    ground_ring(.{0,0.035,6},1.65,0.06,ICE);
    gem(.{0,0.95+M.sin(w.clock*2)*0.12,6},0.5,ICE,w.clock*24);
    if w.lost_runes>0 {
        gem(.{w.blood.x,0.8,w.blood.z},0.4,EMBER,w.clock*80);
        ground_ring(.{w.blood.x,0.04,w.blood.z},0.7,0.09,EMBER);
    }
    for *actor:w.actors {
        if actor.state==.DEAD {
            if actor.death_age>0 && actor.death_age<3 figure(actor.p,ifx actor.boss then 1.65 else 1.0,actor.heading,0,.{0.17,0.19,0.20},actor.boss,enemy_pose(actor));
            continue;
        }
        if actor.state==.WINDUP {
            progress:=bound(1-actor.timer/(ifx actor.boss then 0.9 else 0.65),0,1);
            ground_ring(.{actor.p.x,0.04,actor.p.z},2.25,0.07,EMBER);
            ground_ring(.{actor.p.x,0.045,actor.p.z},2.25*progress,0.12,EMBER);
        }
        color:=ifx actor.hit>0 then ICE else ifx actor.boss then Color.{0.48,0.23,0.17} else Color.{0.36,0.29,0.28};
        heading:=ifx actor.state==.WINDUP || actor.state==.ATTACK then actor.heading else M.atan2(w.p.x-actor.p.x,w.p.z-actor.p.z)*360/M.TAU;
        walk:=ifx w.ai && actor.state==.CHASE && !near(w.p,actor.p,1.7) then M.sin(w.clock*7)*22 else 0.0;
        figure(actor.p,ifx actor.boss then 1.65 else 1.0,heading,walk,color,actor.boss,enemy_pose(actor));
        if !actor.boss {
            ratio:=bound(actor.hp/42,0,1);
            box(.{actor.p.x,2.65,actor.p.z},.{0.65,0.045,0.045},.{0.08,0.10,0.12});
            box(.{actor.p.x-0.65+0.65*ratio,2.65,actor.p.z+0.01},.{0.65*ratio,0.03,0.045},EMBER);
        }
    }
    body:=ifx w.invulnerable>0 then ICE else Color.{0.63,0.67,0.57};
    walk:=ifx w.walking then M.sin(w.gait)*28 else 0.0;
    facing:=ifx w.action==.ROLL then heading_of(w.roll_direction) else w.facing;
    figure(w.p,1,facing,walk,body,false,player_pose(w));
    if w.action==.HEAL gem(.{w.p.x-0.4,1.5,w.p.z+0.2},0.13,EMBER,0);
    if w.lock_target>=0 {
        target:=w.actors[w.lock_target].p;
        ground_ring(.{target.x,0.05,target.z},0.7,0.06,ICE);
        gem(.{target.x,2.4,target.z},0.08,ICE,w.clock*45);
    }
    if attack_action(w.action) {
        hit:=ifx w.action==.HEAVY then 0.4 else 0.14;
        if w.action_time>hit-0.05 && w.action_time<hit+0.08 {
            glPushMatrix(); glTranslatef(w.p.x,0.9,w.p.z); glRotatef(w.facing,0,1,0);
            for i:0..11 {
                a:= -1.1+cast(float32)i/12*2.2;
                box(.{M.sin(a)*1.8,0.2+M.sin(a)*0.15,M.cos(a)*1.8},.{0.10,0.035,0.10},ICE);
            }
            glPopMatrix();
        }
    }
    if w.no_death || w.god ground_ring(.{w.p.x,0.06,w.p.z},0.62,0.045,ICE);
    for 0..23 {
        phase:=w.clock*0.35+cast(float32)it;
        x:=M.sin(cast(float32)it*13.7)*8;
        z:=-15+cast(float32)(it%8)*3;
        y:=0.4+(M.sin(phase)+1)*1.3;
        gem(.{x,y,z},0.025,ifx it%3==0 then ICE else EMBER,w.clock*10);
    }
}

