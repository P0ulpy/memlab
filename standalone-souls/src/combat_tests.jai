combat_test_tick :: (w:*World,region:*Region,c:Input=.{},frames:int=1) {
    for 0..frames-1 {
        assert(region_begin(region)); publish_state(w,region.view.bytes.data); region_end(region);
        step(w,region,c,1.0/60.0);
    }
}
validate_combat :: (w:*World,region:*Region)->bool {
    setup(w,region);
    assert(region_begin(region)); region.view.bytes[FLAGS]=0; region_end(region);
    w.p=.{0,0.8,0}; w.camera_target=w.p; w.facing=180;
    w.actors[0].p=.{0,0.8,-1.8}; w.actors[1].p=.{0,0.8,1.8};
    front:=w.actors[0].hp; back:=w.actors[1].hp;
    combat_test_tick(w,region,.{attack=true});
    if w.actors[0].hp!=front || w.action!=.LIGHT || w.stamina!=82 return false;
    combat_test_tick(w,region,frames=10);
    if w.actors[0].hp>=front || w.actors[1].hp!=back return false;
    hit_hp:=w.actors[0].hp; combat_test_tick(w,region,frames=5);
    if w.actors[0].hp!=hit_hp return false;
    combat_test_tick(w,region,frames=20);
    w.hp=40; w.fp=30; w.flasks=3;
    combat_test_tick(w,region,.{heal=true});
    if w.hp!=40 || w.flasks!=2 || w.fp!=20 return false;
    combat_test_tick(w,region,frames=32);
    if w.hp!=78 return false;
    combat_test_tick(w,region,frames=30);
    w.stamina=100; start:=w.p;
    combat_test_tick(w,region,.{dodge=true,x=1});
    if w.action!=.ROLL || w.invulnerable!=0 return false;
    combat_test_tick(w,region,frames=8);
    if w.invulnerable<=0 || w.p.x<=start.x return false;
    combat_test_tick(w,region,frames=18);
    if w.invulnerable!=0 || w.action!=.ROLL return false;
    combat_test_tick(w,region,frames=15);
    w.p=.{0,0.8,0}; w.facing=180; w.stamina=5; w.guarding=true;
    enemy:=Actor.{p=.{0,0.8,-1},heading=0};
    enemy_impact(w,*enemy);
    if w.action!=.GUARD_BREAK || w.stamina!=0 return false;
    w.action=.IDLE; w.stamina=100; w.lock_target= -1;
    combat_test_tick(w,region,.{lock=true}); if w.lock_target<0 return false;
    w.camera_yaw=M.TAU/4; w.lock_target= -1; before:=w.p;
    combat_test_tick(w,region,.{z= -1}); if w.p.x>=before.x return false;
    w.hp=0; w.no_death=false;
    combat_test_tick(w,region); if w.death_time<=0 || w.hp!=0 return false;
    combat_test_tick(w,region,frames=140); if w.hp<=0 || w.death_time!=0 return false;
    setup(w,region);
    assert(region_begin(region)); region.view.bytes[FLAGS]=0; region_end(region);
    w.p=.{0,0.8,0}; w.facing=180; w.actors[0].p=.{0,0.8,-1.7};
    combat_test_tick(w,region,.{attack=true});
    combat_test_tick(w,region,frames=18); combat_test_tick(w,region,.{attack=true}); combat_test_tick(w,region,frames=8);
    if w.combo!=2 || w.action!=.LIGHT { print("FAIL combo2: combo=% action=%\n",w.combo,w.action); return false; }
    combat_test_tick(w,region,frames=14); combat_test_tick(w,region,.{attack=true}); combat_test_tick(w,region,frames=10);
    if w.combo!=3 || w.stamina!=46 { print("FAIL combo3: combo=% stamina=% action=%\n",w.combo,w.stamina,w.action); return false; }
    combat_test_tick(w,region,frames=30);
    if M.abs(w.actors[0].hp-5.15)>0.02 { print("FAIL combo damage: hp=%\n",w.actors[0].hp); return false; }
    w.action=.IDLE; w.stamina=100; w.p=.{0,0.8,0}; w.actors[0]=.{p=.{0,0.8,-1.7},hp=42};
    combat_test_tick(w,region,.{heavy=true}); combat_test_tick(w,region,frames=10);
    if w.actors[0].hp!=42 || w.stamina!=68 { print("FAIL heavy windup hp=% stamina=%\n",w.actors[0].hp,w.stamina); return false; }
    combat_test_tick(w,region,.{dodge=true}); combat_test_tick(w,region,frames=16);
    if w.action!=.HEAVY || w.actors[0].hp>=42 || w.actors[0].hp<=0 { print("FAIL heavy commitment action=% hp=%\n",w.action,w.actors[0].hp); return false; }
    combat_test_tick(w,region,frames=40);
    w.p=.{0,0.8,0}; w.facing=180; w.stamina=100; w.guarding=true;
    guarded_hp:=w.hp; enemy.p=.{0,0.8,-1}; enemy.heading=0;
    enemy_impact(w,*enemy);
    if w.hp!=guarded_hp || w.stamina!=80 { print("FAIL frontal guard hp=% stamina=%\n",w.hp,w.stamina); return false; }
    enemy.p=.{0,0.8,1}; enemy.heading=180;
    enemy_impact(w,*enemy);
    if w.hp>=guarded_hp || w.action!=.STAGGER return false;
    w.action=.ROLL; w.action_duration=0.55; w.action_time=0.275;
    pose:=player_pose(w); if pose.roll<170 || pose.roll>190 || pose.knee<80 { print("FAIL roll pose\n"); return false; }
    if stick(1000)!=0 || stick(-32768)!= -1 || stick(32767)!=1 { print("FAIL analog deadzone % % %\n",stick(1000),stick(-32768),stick(32767)); return false; }
    setup(w,region);
    assert(region_begin(region)); region.view.bytes[FLAGS]=0; region_end(region);
    w.p=.{0,0.8,-14.7}; w.facing=0;
    combat_test_tick(w,region,.{attack=true}); combat_test_tick(w,region,frames=12);
    if w.actors[3].hp!=180 return false;
    combat_test_tick(w,region,frames=20);
    for 0..2 w.actors[it].state=.DEAD;
    combat_test_tick(w,region,.{heavy=true}); combat_test_tick(w,region,frames=26);
    if w.actors[3].hp>=180 return false;
    assert(region_begin(region)); region.view.bytes[FLAGS]=32; region_end(region);
    w.actors[3].hp=89; w.actors[3].state=.ATTACK; w.actors[3].timer=0.01; w.actors[3].attack_hit=true;
    combat_test_tick(w,region);
    if w.actors[3].state!=.RECOVER || w.actors[3].timer!=0.6 return false;
    print("PASS Cinder Hollow combat: directional hit windows, buffered combos, committed heavy/heal, roll iframes/pose, frontal guard/break, analog movement, lock-on, respawn and boss phases.\n");
    return true;
}
