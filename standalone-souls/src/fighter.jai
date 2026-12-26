Fighter_Pose :: struct {
    knee:float32; lift:float32; roll:float32; lean:float32; twist:float32;
    sword:float32; sword_yaw:float32; shield:float32; death:float32;
}
smooth_pose :: (a:float32,b:float32,t:float32)->float32 { p:=bound(t,0,1); return a+(b-a)*p*p*(3-2*p); }
player_pose :: (w:*World)->Fighter_Pose {
    pose:=Fighter_Pose.{sword=10,shield=ifx w.guarding then 80.0 else 0.0};
    if w.walking { pose.lift=M.abs(M.sin(w.gait))*0.035; pose.lean=ifx w.sprinting then 14.0 else 4.0; }
    if attack_action(w.action) {
        hit:=ifx w.action==.HEAVY then 0.40 else 0.14;
        if w.action_time<hit-0.09 pose.sword=smooth_pose(-15,-125,w.action_time/max(0.01,hit-0.09));
        else if w.action_time<hit+0.06 pose.sword=smooth_pose(-125,115,(w.action_time-hit+0.09)/0.15);
        else pose.sword=smooth_pose(115,10,(w.action_time-hit-0.06)/max(0.01,w.action_duration-hit-0.06));
        side:=ifx w.combo==2 then -1.0 else 1.0;
        pose.twist=side*pose.sword*0.28;
        pose.sword_yaw=ifx w.action==.HEAVY || w.combo==3 then 0.0 else side*55;
        pose.lean=ifx w.action_time<hit then -8.0 else 16.0;
        pose.shield=35;
    } else if w.action==.ROLL {
        p:=bound(w.action_time/max(0.01,w.action_duration),0,1);
        pose.roll=p*360; pose.knee=85*M.sin(p*M.TAU/2);
        pose.lift=0.15+0.3*M.sin(p*M.TAU/2); pose.sword= -35; pose.shield=65;
    } else if w.action==.HEAL {
        pose.shield= -120*M.sin(w.action_time/w.action_duration*M.TAU/2);
        pose.sword=15; pose.lean= -8; pose.twist= -12;
    } else if w.action==.STAGGER || w.action==.GUARD_BREAK {
        p:=w.action_time/max(0.01,w.action_duration);
        pose.lean= -35*(1-p); pose.shield= -40; pose.sword=55*(1-p);
    }
    if w.death_time>0 { pose.death=bound(w.death_time/1.1,0,1); pose.lift= -0.5*pose.death; pose.shield= -30; }
    return pose;
}
enemy_pose :: (actor:*Actor)->Fighter_Pose {
    pose:Fighter_Pose;
    if actor.state==.WINDUP {
        total:=ifx actor.boss && actor.hp<90 then 0.7 else ifx actor.boss then 0.9 else 0.65;
        pose.sword=smooth_pose(-15,-145,1-actor.timer/total); pose.lean= -10;
    } else if actor.state==.ATTACK {
        pose.sword=smooth_pose(-145,125,1-actor.timer/0.2); pose.lean=18;
    } else if actor.state==.RECOVER { pose.sword=100*bound(actor.timer/0.9,0,1); pose.lean=8; }
    if actor.hit>0 pose.lean= -20*actor.hit/0.2;
    if actor.state==.DEAD { pose.death=bound(actor.death_age/0.6,0,1); pose.lift= -0.5*pose.death; }
    return pose;
}
figure :: (p:Vec,scale:float32,heading:float32,walk:float32,color:Color,boss:bool,pose:Fighter_Pose) {
    glPushMatrix(); glTranslatef(p.x,0,p.z); glRotatef(heading,0,1,0); glScalef(scale,scale,scale);
    ground_ring(.{0,0.02,0},0.31,0.18,.{0.08,0.11,0.12});
    glTranslatef(0,0.85+pose.lift,0); glRotatef(pose.roll,1,0,0); glRotatef(-90*pose.death,0,0,1); glTranslatef(0,-0.85,0);
    for side:int.[-1,1] {
        glPushMatrix(); glTranslatef(cast(float32)side*0.18,0.82,0);
        glRotatef(cast(float32)side*walk-pose.knee*0.5,1,0,0);
        box(.{0,-0.18,0},.{0.13,0.21,0.14},STONE);
        glTranslatef(0,-0.38,0); glRotatef(pose.knee+max(0.0,cast(float32)(-side)*walk)*0.7,1,0,0);
        box(.{0,-0.17,0},.{0.11,0.19,0.12},STONE);
        box(.{0,-0.37,0.08},.{0.15,0.07,0.23},.{0.12,0.16,0.18});
        glPopMatrix();
    }
    glTranslatef(0,0.82,0); glRotatef(pose.lean,1,0,0); glRotatef(pose.twist,0,1,0); glTranslatef(0,-0.82,0);
    box(.{0,1.05,0},.{0.34,0.30,0.22},color);
    box(.{0,0.79,0},.{0.37,0.06,0.25},STONE);
    box(.{0,1.05,-0.25},.{0.29,0.39,0.055},ifx boss then EMBER else Color.{0.13,0.29,0.32});
    gem(.{0,1.69,0},0.28,STONE,45);
    box(.{0,1.68,0.25},.{0.17,0.035,0.025},ifx boss then EMBER else ICE);
    if boss for side:int.[-1,1] {
        glPushMatrix(); glTranslatef(cast(float32)side*0.23,1.88,0); glRotatef(cast(float32)side*30,0,0,1);
        box(.{0,0.16,0},.{0.055,0.23,0.055},EMBER); glPopMatrix();
    }
    glPushMatrix(); glTranslatef(0.45,1.29,0); glRotatef(pose.sword_yaw,0,1,0); glRotatef(pose.sword,1,0,0);
    box(.{0,-0.15,0},.{0.12,0.19,0.12},color);
    glTranslatef(0,-0.32,0); glRotatef(-20,1,0,0);
    box(.{0,-0.1,0},.{0.10,0.14,0.10},color);
    box(.{0,-0.2,0.22},.{0.22,0.035,0.04},STONE);
    box(.{0,0.35,0.22},.{0.055,0.57,0.04},ifx boss then EMBER else ICE);
    glPopMatrix();
    glPushMatrix(); glTranslatef(-0.45,1.2,0); glRotatef(-pose.shield+walk*0.3,1,0,0);
    box(.{0,-0.14,0},.{0.12,0.18,0.12},color);
    glTranslatef(0,-0.28,0); glRotatef(-25,1,0,0);
    box(.{0,-0.1,0},.{0.10,0.13,0.10},color);
    box(.{-0.05,-0.13,0.20},.{0.23,0.30,0.065},STONE);
    glPopMatrix(); glPopMatrix();
}
