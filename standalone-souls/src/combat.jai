Action_Kind :: enum { IDLE; LIGHT; HEAVY; ROLL; HEAL; STAGGER; GUARD_BREAK; }
attack_action :: (action:Action_Kind)->bool { return action==.LIGHT || action==.HEAVY; }
direction :: (heading:float32)->Vec { a:=heading*M.TAU/360; return .{M.sin(a),0,M.cos(a)}; }
heading_of :: (v:Vec)->float32 { return M.atan2(v.x,v.z)*360/M.TAU; }
length_xz :: (v:Vec)->float32 { return M.sqrt(v.x*v.x+v.z*v.z); }
unit_xz :: (v:Vec)->Vec { n:=length_xz(v); if n<0.0001 return .{}; return .{v.x/n,0,v.z/n}; }
turn_toward :: (from:float32,to:float32,amount:float32)->float32 {
    delta:=to-from;
    while delta>180 delta-=360;
    while delta< -180 delta+=360;
    return from+bound(delta,-amount,amount);
}
move_player :: (w:*World,delta:Vec) {
    w.p.x=bound(w.p.x+delta.x,-8,8); w.p.z=bound(w.p.z+delta.z,-15,7);
}
spend_stamina :: (w:*World,cost:float32)->bool {
    if !w.no_stamina_cost && w.stamina<cost return false;
    if !w.no_stamina_cost w.stamina=max(0.0,w.stamina-cost);
    w.stamina_delay=0.6;
    return true;
}
begin_action :: (w:*World,action:Action_Kind,movement:Vec)->bool {
    cost:float32;
    duration:float32;
    if action== {
    case .LIGHT; cost=18; duration=0.4;
    case .HEAVY; cost=32; duration=0.9;
    case .ROLL; cost=24; duration=0.55;
    case .HEAL;
        if w.flasks==0 || (!w.no_fp_cost && w.fp<10) || w.hp>=w.max_hp return false;
        duration=0.9;
    case; return false;
    }
    if cost>0 && !spend_stamina(w,cost) return false;
    if action==.LIGHT { w.combo=ifx w.combo_window>0 then w.combo%3+1 else 1; w.combo_window=0.75; }
    else if action==.HEAVY w.combo=0;
    if action==.ROLL {
        w.roll_direction=ifx length_xz(movement)>0.01 then unit_xz(movement) else direction(w.facing+180);
    }
    if action==.HEAL {
        w.flasks-=1;
        if !w.no_fp_cost w.fp-=10;
    }
    w.action=action; w.action_duration=duration; w.action_time=0;
    w.cooldown=duration; w.action_hit=false; w.buffered=.IDLE; w.buffer_time=0;
    return true;
}
in_front :: (position:Vec,facing:float32,target:Vec,threshold:float32)->bool {
    delta:=unit_xz(.{target.x-position.x,0,target.z-position.z});
    forward:=direction(facing);
    return delta.x*forward.x+delta.z*forward.z>=threshold;
}
lock_valid :: (w:*World,index:int)->bool {
    if index<0 || index>=w.actors.count return false;
    if w.actors[index].state==.DEAD || !near(w.p,w.actors[index].p,14) return false;
    if w.actors[index].boss for 0..2 if w.actors[it].state!=.DEAD return false;
    return true;
}
choose_target :: (w:*World,cycle:bool) {
    if cycle && w.lock_target>=0 {
        for offset:1..w.actors.count {
            index:=(w.lock_target+offset)%w.actors.count;
            if lock_valid(w,index) { w.lock_target=index; return; }
        }
    }
    best:=-1; distance:float32=1.0e9;
    for w.actors if lock_valid(w,it_index) {
        d:=length_xz(.{it.p.x-w.p.x,0,it.p.z-w.p.z});
        if d<distance { best=it_index; distance=d; }
    }
    w.lock_target=best;
}
strike_enemies :: (w:*World) {
    heavy:=w.action==.HEAVY;
    reach:=ifx heavy then 2.9 else 2.4;
    for *actor:w.actors {
        if actor.state==.DEAD || !near(w.p,actor.p,reach) || !in_front(w.p,w.facing,actor.p,ifx heavy then 0.2 else 0.5) continue;
        sealed:=false;
        if actor.boss for 0..2 if w.actors[it].state!=.DEAD sealed=true;
        if sealed continue;
        damage:=w.damage+cast(float32)(w.level*2+(w.affinity&15))+cast(float32)w.strength*0.3;
        damage*=ifx heavy then 1.85 else ifx w.combo==3 then 1.35 else 1.0;
        actor.hp-=damage; actor.hit=0.2; w.shake=0.1;
        if heavy && !actor.boss { actor.state=.RECOVER; actor.timer=0.75; }
        if actor.hp<=0 {
            actor.state=.DEAD; actor.death_age=0.001;
            reward:u64=ifx actor.boss then 500 else 80;
            w.runes=min(cast(u64)0xffffffff,w.runes+reward);
            w.total_runes=min(cast(u64)0xffffffff,w.total_runes+reward);
            w.notice="Ember claimed. Rest at the shrine to strengthen your resolve.";
            if actor.boss { w.victorious=true; w.notice="Warden defeated. Enter begins another journey."; }
        }
    }
}
enemy_impact :: (w:*World,actor:*Actor) {
    if !near(w.p,actor.p,2.25) || !in_front(actor.p,actor.heading,w.p,0.25) || w.invulnerable>0 || w.god return;
    damage:=ifx actor.boss then 28.0 else 13.0;
    if w.guarding && in_front(w.p,w.facing,actor.p,0.25) {
        cost:=ifx actor.boss then 38.0 else 20.0;
        if spend_stamina(w,cost) { w.shake=0.08; return; }
        w.stamina=0; w.action=.GUARD_BREAK; w.action_time=0; w.action_duration=1.1;
        w.hp-=damage*0.5; w.notice="Guard broken. Lower the shield to recover stamina.";
    } else {
        w.hp-=damage; w.action=.STAGGER; w.action_time=0; w.action_duration=0.4;
    }
    w.guarding=false; w.shake=0.16; w.stamina_delay=0.7;
    away:=unit_xz(.{w.p.x-actor.p.x,0,w.p.z-actor.p.z});
    move_player(w,.{away.x*0.3,0,away.z*0.3});
}
update_combat :: (w:*World,c:Input,dt:float32) {
    if w.no_death && w.hp<=0 w.hp=1;
    w.clock+=dt; w.shake=max(0.0,w.shake-dt);
    w.camera_yaw+=c.camera_x; w.camera_pitch=bound(w.camera_pitch+c.camera_y,0.10,0.9);
    w.camera_distance=bound(w.camera_distance+c.zoom,3.8,10);
    if c.lock { if w.lock_target>=0 w.lock_target= -1; else choose_target(w,false); }
    if c.cycle choose_target(w,true);
    if !lock_valid(w,w.lock_target) w.lock_target= -1;
    if w.lock_target>=0 {
        enemy:=w.actors[w.lock_target].p;
        heading:=heading_of(.{w.p.x-enemy.x,0,w.p.z-enemy.z});
        degrees:=turn_toward(w.camera_yaw*360/M.TAU,heading,dt*160);
        w.camera_yaw=degrees*M.TAU/360;
    }
    smoothing:=min(1.0,dt*12);
    w.camera_target.x+=(w.p.x-w.camera_target.x)*smoothing;
    w.camera_target.z+=(w.p.z-w.camera_target.z)*smoothing;
    if w.victorious return;
    if w.hp<=0 {
        if w.death_time==0 {
            w.blood=w.p; w.lost_runes=w.runes; w.runes=0; w.deaths+=1;
            w.action=.IDLE; w.lock_target= -1; w.notice="YOU FELL. Your ember waits where you fell.";
        }
        w.death_time+=dt;
        if w.death_time>=2.2 {
            w.death_time=0; w.p=.{0,0.8,6}; w.camera_target=w.p;
            w.hp=w.max_hp; w.stamina=w.max_stamina; w.fp=w.max_fp; w.flasks=3;
            w.buffered=.IDLE; w.buffer_time=0; w.cooldown=0; reset_enemies(w);
            w.notice="Recover your fallen ember. Rest at the shrine when safe.";
        }
        return;
    }
    w.death_time=0;
    if w.lost_runes>0 && near(w.p,w.blood,1.1) { w.runes=min(cast(u64)0xffffffff,w.runes+w.lost_runes); w.lost_runes=0; w.notice="Fallen ember recovered."; }
    if near(w.p,.{0,0.8,6},1.7) && w.action==.IDLE {
        if c.rest { w.hp=w.max_hp; w.fp=w.max_fp; w.stamina=w.max_stamina; w.flasks=3; reset_enemies(w); w.notice="Restored at the shrine. Sentinels return."; }
        if c.level && w.runes>=100*w.level { w.runes-=100*w.level; w.level+=1; w.notice="Your resolve grows."; }
    }
    adt:=dt*w.anim_speed;
    w.combo_window=max(0.0,w.combo_window-adt);
    w.stamina_delay=max(0.0,w.stamina_delay-dt);
    w.buffer_time=max(0.0,w.buffer_time-dt);
    if w.buffer_time==0 w.buffered=.IDLE;
    raw_movement:=Vec.{c.x*M.cos(w.camera_yaw)+c.z*M.sin(w.camera_yaw),0,-c.x*M.sin(w.camera_yaw)+c.z*M.cos(w.camera_yaw)};
    strength:=bound(length_xz(raw_movement),0,1);
    movement:=unit_xz(raw_movement);
    requested:=ifx c.dodge then Action_Kind.ROLL else ifx c.heal then Action_Kind.HEAL else ifx c.heavy then Action_Kind.HEAVY else ifx c.attack then Action_Kind.LIGHT else Action_Kind.IDLE;
    if requested!=.IDLE { w.buffered=requested; w.buffer_time=0.20; }
    if w.action!=.IDLE {
        w.action_time=min(w.action_duration,w.action_time+adt);
        hit_time:=ifx w.action==.HEAVY then 0.40 else ifx w.action==.HEAL then 0.50 else 0.14;
        if !w.action_hit && w.action_time>=hit_time {
            w.action_hit=true;
            if attack_action(w.action) strike_enemies(w);
            if w.action==.HEAL w.hp=min(w.max_hp,w.hp+38);
        }
        if w.action_time>=w.action_duration { w.action=.IDLE; w.action_time=0; }
    }
    if w.action==.IDLE && w.buffered!=.IDLE begin_action(w,w.buffered,movement);
    w.cooldown=ifx w.action==.IDLE then 0.0 else max(0.0,w.action_duration-w.action_time);
    w.swing=ifx attack_action(w.action) then max(0.0,0.23-w.action_time) else 0.0;
    w.invulnerable=ifx w.action==.ROLL && w.action_time>=0.07 && w.action_time<0.37 then 0.37-w.action_time else 0.0;
    w.guarding=c.guard && w.action==.IDLE; w.walking=false; w.sprinting=false;
    if w.action==.IDLE {
        speed:=ifx w.guarding then 1.8 else 4.2;
        if c.sprint && !w.guarding && strength>0.65 && spend_stamina(w,12*dt) { speed=7; w.sprinting=true; }
        speed*=strength;
        w.walking=strength>0.01;
        move_player(w,.{movement.x*speed*dt,0,movement.z*speed*dt});
        if w.walking && w.lock_target<0 w.facing=turn_toward(w.facing,heading_of(movement),dt*640);
        w.gait+=speed*adt*(ifx w.walking then 1.8 else 0.0);
    } else if w.action==.ROLL {
        velocity:=7.4*(0.6+0.4*M.sin(w.action_time/w.action_duration*M.TAU/2));
        move_player(w,.{w.roll_direction.x*velocity*adt,0,w.roll_direction.z*velocity*adt});
    } else if attack_action(w.action) && w.action_time>0.08 && w.action_time<0.22 {
        forward:=direction(w.facing); move_player(w,.{forward.x*adt*1.6,0,forward.z*adt*1.6});
    }
    if w.lock_target>=0 && (w.action==.IDLE || (attack_action(w.action) && w.action_time<0.08)) {
        enemy:=w.actors[w.lock_target].p;
        w.facing=turn_toward(w.facing,heading_of(.{enemy.x-w.p.x,0,enemy.z-w.p.z}),dt*600);
    }
    guards_dead:=true; for 0..2 if w.actors[it].state!=.DEAD guards_dead=false;
    for *actor:w.actors {
        actor.hit=max(0.0,actor.hit-dt);
        if actor.state==.DEAD { if actor.death_age>0 actor.death_age=min(3.0,actor.death_age+dt); continue; }
        if !w.ai || (actor.boss && !guards_dead) continue;
        actor.timer=max(0.0,actor.timer-dt);
        if actor.state==.WINDUP {
            if actor.timer>0.2 actor.heading=heading_of(.{w.p.x-actor.p.x,0,w.p.z-actor.p.z});
            if actor.timer==0 { actor.state=.ATTACK; actor.timer=0.2; actor.attack_hit=false; }
        } else if actor.state==.ATTACK {
            if !actor.attack_hit && actor.timer<=0.08 { enemy_impact(w,actor); actor.attack_hit=true; }
            if actor.timer==0 { actor.state=.RECOVER; actor.timer=ifx actor.boss && actor.hp<90 then 0.6 else ifx actor.boss then 1.3 else 0.9; }
        } else if actor.state==.RECOVER {
            if actor.timer==0 actor.state=.CHASE;
        } else if near(w.p,actor.p,1.7) {
            actor.state=.WINDUP; actor.timer=ifx actor.boss && actor.hp<90 then 0.7 else ifx actor.boss then 0.9 else 0.65;
            actor.heading=heading_of(.{w.p.x-actor.p.x,0,w.p.z-actor.p.z});
        } else if near(w.p,actor.p,9) {
            toward:=unit_xz(.{w.p.x-actor.p.x,0,w.p.z-actor.p.z});
            speed:=dt*(ifx actor.boss then 1.7 else 2.5);
            actor.p.x+=toward.x*speed; actor.p.z+=toward.z*speed;
        }
    }
    for actor:w.actors {
        if actor.state==.DEAD continue;
        delta:=Vec.{w.p.x-actor.p.x,0,w.p.z-actor.p.z}; distance:=length_xz(delta);
        radius:=ifx actor.boss then 1.05 else 0.72;
        if distance<radius {
            away:=ifx distance>0.001 then unit_xz(delta) else direction(w.facing+180);
            move_player(w,.{away.x*(radius-distance),0,away.z*(radius-distance)});
        }
    }
    if w.action==.IDLE && !w.sprinting && w.stamina_delay==0 w.stamina=min(w.max_stamina,w.stamina+dt*(ifx w.guarding then 10.0 else 28.0));
    if w.no_death && w.hp<=0 w.hp=1;
}
