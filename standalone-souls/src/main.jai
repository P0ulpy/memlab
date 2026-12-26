#import "Basic";
M :: #import "Math";
CL :: #import "Clipboard";
#load "platform.jai";
#load "published.jai";
#load "text.jai";
#load "values.jai";
#load "render.jai";
#load "scene.jai";
#load "scene_validation.jai";
#load "combat.jai";
#load "controls.jai";
#load "combat_tests.jai";
#load "inventory.jai";
#load "native_contract.jai";

// The published ABI is local to this game; none of these are game-code addresses.
HP :: 4;
DAMAGE :: 8;
FLAGS :: 18;
PILOT :: 32;
FP :: 104;
STAMINA :: 108;
FLASKS :: 112;
AFFINITY :: 116;
Vec :: struct { x: float32; y: float32; z: float32; }
Actor :: struct {
    p: Vec;
    hp: float32;
    timer: float32;
    hit: float32;
    state: enum { CHASE; WINDUP; ATTACK; RECOVER; DEAD; };
    boss: bool;
    heading:float32;
    attack_hit:bool;
    death_age:float32;
}
Input :: struct {
    upgrade:bool;
    x: float32;
    z: float32;
    attack: bool;
    dodge: bool;
    heal: bool;
    rest: bool;
    level: bool;
    guard: bool;
    heavy:bool; sprint:bool; lock:bool; cycle:bool; restart:bool;
    camera_x:float32; camera_y:float32; zoom:float32;
}
World :: struct {
    inventory:*Game_Inventory;
    p: Vec = .{0,0.8,6};
    hp: float32 = 100;
    stamina: float32 = 100;
    damage: float32 = 6;
    cooldown: float32;
    invulnerable: float32;
    swing: float32;
    clock: float32;
    fp: u64 = 30;
    flasks: u64 = 3;
    runes: u64;
    total_runes: u64;
    affinity: u64;
    level: u64 = 1;
    vigor: u64 = 10;
    mind: u64 = 10;
    endurance: u64 = 10;
    strength: u64 = 10;
    actors: [4] Actor;
    blood: Vec;
    lost_runes: u64;
    deaths: u64;
    notice: string = "Rest at the blue shrine. Defeat the three sentinels, then the warden.";
    name: [16] u8;
    name_count: int;
    ai := true;
    god: bool;
    no_death: bool;
    no_fp_cost: bool;
    no_stamina_cost: bool;
    max_hp: float32 = 100;
    max_stamina: float32 = 100;
    max_fp: u64 = 30;
    anim_speed: float32 = 1;
    victorious: bool;
    walking: bool;
    guarding: bool;
    facing: float32 = 180;
    action:Action_Kind;
    action_time:float32;
    action_duration:float32;
    action_hit:bool;
    combo:int;
    combo_window:float32;
    buffered:Action_Kind;
    buffer_time:float32;
    stamina_delay:float32;
    roll_direction:Vec;
    gait:float32;
    sprinting:bool;
    lock_target:int = -1;
    camera_yaw:float32;
    camera_pitch:float32 = 0.30;
    camera_distance:float32 = 6.7;
    camera_target:Vec = .{0,0.8,6};
    shake:float32;
    death_time:float32;
    paused:bool;
}

setup :: (w: *World, region: *Region) {
    inventory:=w.inventory;
    w.* = .{};
    w.inventory=inventory;
    reset_enemies(w);
    assert(region_begin(region));
    defer region_end(region);
    b := region.view.bytes.data;
    blank: [REGION_SIZE] u8;
    region.view.bytes = blank;
    for "Wanderer" b[PILOT+it_index] = it;
    write_le(b+80,8,REGION_BASE+88);
    write_le(b+88,8,REGION_BASE);
    write_le(b+96,4,0x4D4C010B);
    // Match the supplied data record's actual GameDataMan -> +8 -> +9C
    // pointer traversal and UTF-16 field, without a record-ID translation.
    write_le(b+0x100,8,REGION_BASE+0x200);
    write_le(b+0x208,8,REGION_BASE+0x300);
    for "Wanderer" write_le(b+0x39C+it_index*2,2,it);
    write_le(b+0xC00,8,0x31534C4F424D5953);
    write_le(b+0xC08,8,3);
    for "GameDataMan" b[0xC10+it_index]=it;
    write_le(b+0xC30,8,REGION_BASE+0x100);
    for "WorldChrMan" b[0xC38+it_index]=it;
    write_le(b+0xC58,8,REGION_BASE+0x500);
    for "LocalPlayerOffset" b[0xC60+it_index]=it;
    write_le(b+0xC80,8,0x10EF8);
    write_le(b+0x500,8,REGION_BASE+0x1000);
    write_le(b+0x11EF8,8,REGION_BASE+0x14000);
    write_le(b+0x14000,8,REGION_BASE+0x15000);
    write_le(b+0x15190,8,REGION_BASE+0x16000);
    write_le(b+0x16000,8,REGION_BASE+0x17000);
    write_le(b+0x16028,8,REGION_BASE+0x19000);
    put_f32(b+0x1A7C8,1); // WorldChrMan -> ... -> +28 -> +17C8
    write_le(b+0x1713C,4,100);
    write_le(b+0x1714C,4,30);
    write_le(b+0x17158,4,100);
    write_le(b+0x33C,4,10); // GameDataMan -> +08 -> +3C, vigor
    write_le(b+0x340,4,10); // mind
    write_le(b+0x344,4,10); // endurance
    write_le(b+0x348,4,10); // strength
    b[FLAGS] = 32;
    put_f32(b+DAMAGE,w.damage);
    publish_state(w,b);
}

reset_enemies :: (w: *World) {
    positions := Vec.[.{-5,0.8,0},.{5,0.8,-1},.{0,0.8,-6},.{0,1.3,-13}];
    for *actor: w.actors actor.* = .{p=positions[it_index],hp=ifx it_index==3 then 180.0 else 42.0,boss=it_index==3};
}

main :: () {
    args := get_command_line_arguments();
    if args.count==2 && args[1]=="--inventory-test" { if !inventory_test() exit(1); return; }
    headless := args.count==2 && args[1]=="--live-test";
    frame_test := args.count==2 && args[1]=="--render-test";
    combat_test := args.count==2 && args[1]=="--combat-test";
    scene_test := (args.count==2 || args.count==3) && args[1]=="--scene-test";
    region: Region;
    token,ok := region_publish(*region);
    if !ok { print("Error: could not publish optional diagnostics\n"); exit(1); }
    defer free(token);
    defer region_close(*region);
    w: World;
    inventory:Game_Inventory; w.inventory=*inventory;
    setup(*w,*region);
    if args.count==1 && !inventory_contract_open(w.inventory) {
        print("Error: the game-owned native ABI module eldenring.exe could not initialize. Rebuild Cinder Hollow.\n"); exit(1);
    }
    if combat_test { if !validate_combat(*w,*region) exit(1); return; }
    window: Native_Window;
    if !native_open(*window,"Cinder Hollow",1120,800,!headless && !frame_test && !scene_test) exit(1);
    defer Wn.DestroyWindow(window.handle);
    advertise_game(window.handle,token);
    surface,ready := open_surface(window.handle);
    if !ready exit(1);
    defer close_surface(surface);
    print("Session: %\n",token);
    if scene_test {
        if !validate_scenes(*surface,window.handle,*w,token,ifx args.count==3 then args[2] else "") exit(1);
        return;
    }
    if headless {
        input := open_input();
        while true {
            mark := get_temporary_storage_mark();
            defer set_temporary_storage_mark(mark);
            line,status := read_input_line(*input);
            if status!=.LINE || line=="quit" break;
            c:=Input.{attack=line=="attack",dodge=line=="dodge",heal=line=="heal",rest=line=="rest",level=line=="level",heavy=line=="heavy",guard=line=="guard",lock=line=="lock",cycle=line=="cycle",sprint=line=="sprint",x=ifx line=="left" then -1.0 else ifx line=="right" then 1.0 else 0.0,z=ifx line=="forward" || line=="sprint" then -1.0 else ifx line=="back" then 1.0 else 0.0};
            step(*w,*region,c,ifx line=="show" then 0.0 else 1.0/60.0);
            render(*surface,window.handle,*w,token,false);
            name:=string.{count=w.name_count,data=w.name.data};
            print("HP=% FP=% Stamina=% Flasks=% Damage=% AI=% Affinity=% Name=% Level=% Vigor=% Mind=% Endurance=% Strength=% Deaths=% Ember=% TotalEmber=% AnimSpeed=% Cooldown=%\n",
                w.hp,w.fp,w.stamina,w.flasks,w.damage,w.ai,w.affinity,name,w.level,w.vigor,w.mind,w.endurance,w.strength,w.deaths,w.runes,w.total_runes,w.anim_speed,w.cooldown);
        }
        return;
    }
    controls:Game_Controls;
    defer controls_deinit(*controls);
    native_paint_hook=controls_message;
    previous := ticks();
    frames := 0;
    while !window.closed {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        native_pump();
        if window.closed break;
        now := ticks();
        dt := min(0.05,cast(float32)(now-previous)/1000.0);
        previous = now;
        c:=Input.{};
        if !frame_test c=controls_read(*controls,window.handle,*w,dt,token);
        if frame_test dt=1.0/60.0;
        if c.restart setup(*w,*region);
        step(*w,*region,c,ifx w.paused then 0.0 else dt);
        render(*surface,window.handle,*w,token,!frame_test);
        frames+=1;
        if frame_test && frames==12 {
            depth: float32;
            glReadPixels(surface.width/2,surface.height/3,1,1,0x1902,0x1406,*depth);
            if glGetError()!=0 || depth<=0 || depth>=1 || w.clock<=0 exit(1);
            print("PASS Cinder Hollow: depth-tested 3D rendering and simulation\n");
            return;
        }
        Wn.Sleep(12);
    }
}

step :: (w: *World, region: *Region, c: Input, dt: float32) {
    if !region_begin(region) return;
    defer region_end(region);
    b := region.view.bytes.data;
    hp := cast(float32) min(read_le(b+0x17138,4),10000);
    stamina := cast(float32) min(read_le(b+0x17154,4),10000);
    if hp!=M.ceil(w.hp) w.hp=hp;
    if stamina!=M.ceil(w.stamina) w.stamina=stamina;
    w.fp=read_le(b+0x17148,4); w.flasks=read_le(b+FLASKS,4);
    old_vigor:=w.vigor; old_mind:=w.mind; old_endurance:=w.endurance;
    w.level=min(cast(u64)9999,max(cast(u64)1,read_le(b+0x368,4)));
    w.vigor=min(cast(u64)999,read_le(b+0x33C,4));
    w.mind=min(cast(u64)999,read_le(b+0x340,4));
    w.endurance=min(cast(u64)999,read_le(b+0x344,4));
    w.strength=min(cast(u64)999,read_le(b+0x348,4));
    w.runes=read_le(b+0x36C,4);
    w.total_runes=read_le(b+0x370,4);
    maximum_hp:=cast(float32)max(cast(u64)1,min(cast(u64)10000,read_le(b+0x1713C,4)));
    maximum_stamina:=cast(float32)max(cast(u64)1,min(cast(u64)10000,read_le(b+0x17158,4)));
    maximum_fp:=max(cast(u64)1,min(cast(u64)10000,read_le(b+0x1714C,4)));
    if w.vigor!=old_vigor && maximum_hp==w.max_hp maximum_hp=60+cast(float32)w.vigor*4;
    if w.endurance!=old_endurance && maximum_stamina==w.max_stamina maximum_stamina=60+cast(float32)w.endurance*4;
    if w.mind!=old_mind && maximum_fp==w.max_fp maximum_fp=w.mind*3;
    w.max_hp=maximum_hp; w.max_stamina=maximum_stamina; w.max_fp=maximum_fp;
    w.deaths=read_le(b+0x294,4);
    w.clock=cast(float32)read_le(b+0x2A0,4)/1000.0;
    bits:=cast(u32) read_le(b+DAMAGE,4);
    value:=(cast(*float32)*bits).*;
    if !M.is_nan_is_inf(value) w.damage=bound(value,0.1,1000);
    if c.upgrade {
        if inventory_take(w.inventory,STONE_THREE,2) {
            w.damage+=2; put_f32(b+DAMAGE,w.damage);
            w.notice="Weapon reinforced: consumed two Smithing Stone [3].";
        } else w.notice="Reinforcement requires two Smithing Stone [3].";
    }
    speed_bits:=cast(u32)read_le(b+0x1A7C8,4);
    speed:=(cast(*float32)*speed_bits).*;
    if !M.is_nan_is_inf(speed) w.anim_speed=bound(speed,0,5);
    w.affinity=read_le(b+AFFINITY,4) & 0xFFFFF;
    w.god=(b[FLAGS]&1)!=0 || (b[0x1719B]&2)!=0;
    w.no_death=(b[0x1719B]&1)!=0;
    w.no_fp_cost=(b[0x1719B]&4)!=0;
    w.no_stamina_cost=(b[0x1719B]&8)!=0;
    w.ai=(b[FLAGS]&32)!=0;
    w.name_count=0;
    for 0..15 {
        byte:=b[0x39C+it*2]; if byte==0 break;
        w.name[it]=ifx byte>=32 && byte<127 then byte else cast(u8) #char "?";
        w.name_count+=1;
    }
    if dt==0 return;
    update_combat(w,c,dt);
    publish_state(w,b);
}

publish_state :: (w: *World, b: *u8) {
    write_le(b+HP,4,cast(u64) M.ceil(max(0.0,w.hp)));
    write_le(b+STAMINA,2,cast(u64) M.ceil(max(0.0,w.stamina)));
    write_le(b+FP,4,w.fp); write_le(b+FLASKS,4,w.flasks);
    write_le(b+0x17138,4,cast(u64)M.ceil(max(0.0,w.hp)));
    write_le(b+0x17148,4,w.fp);
    write_le(b+0x17154,4,cast(u64)M.ceil(max(0.0,w.stamina)));
    write_le(b+0x1713C,4,cast(u64)w.max_hp);
    write_le(b+0x1714C,4,w.max_fp);
    write_le(b+0x17158,4,cast(u64)w.max_stamina);
    write_le(b+0x368,4,w.level);
    write_le(b+0x36C,4,w.runes);
    write_le(b+0x370,4,w.total_runes);
    write_le(b+0x294,4,w.deaths);
    write_le(b+0x2A0,4,(cast(u64)(w.clock*1000.0))&0xFFFFFFFF);
}
bound :: (n:float32,a:float32,b:float32)->float32 { return min(b,max(a,n)); }
near :: (a:Vec,b:Vec,r:float32)->bool { x:=a.x-b.x; z:=a.z-b.z; return x*x+z*z<=r*r; }
put_f32 :: (b:*u8, value:float32) { v:=value; write_le(b,4,(cast(*u32)*v).*); }
down :: (key:s32)->bool { return Wn.GetAsyncKeyState(key)<0; }
axis :: (p:s32,n:s32)->float32 { a:float32=ifx down(p) then 1 else 0; b:float32=ifx down(n) then 1 else 0; return a-b; }
#scope_file
clock_kernel :: #system_library "kernel32";
ticks :: () -> u64 #foreign clock_kernel "GetTickCount64";
