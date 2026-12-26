#import "Basic";
M :: #import "Math";
CL :: #import "Clipboard";
#load "console.jai";
#load "region.jai";
#load "value.jai";
#load "native_window.jai";
#load "game_draw.jai";

Game_Info :: struct {
    title: string;
    score: string;
    resource: string;
    power: string;
    rule: string;
    hint: string;
}

GAME_INFOS :: Game_Info.[
    .{"Orbit Salvage", "Salvage", "Hull", "Thrust", "Debris drift", "Collect five cargo pods. Avoid red debris."},
    .{"Alpine Slalom", "Gates cleared", "Stamina", "Edge grip", "Slope speed", "Steer through five blue gates as they reach the skier."},
    .{"Foundry Siege", "Drones stopped", "Foundry integrity", "Shot power", "Enemy speed", "Move between lanes and fire with Space. Stop five drones."},
    .{"Tide Survey", "Beacons recovered", "Oxygen", "Swim speed", "Oxygen drain", "Use Q/E to change depth. Recover five submerged beacons."},
    .{"Canopy Courier", "Parcels delivered", "Battery", "Motor speed", "Loaded speed factor", "Collect the gold parcel and deliver to the cyan pad. Repeat three times."},
    .{"Prism Lab", "Chambers solved", "Moves remaining", "Walk speed", "Input repeat interval", "Push both prisms onto lit sockets. Solve two chambers."},
    .{"Metro Switch", "Trains routed", "Network trust", "Switch bandwidth", "Train speed", "Use A/D and Space to set the switch. Route each train by color."},
    .{"Glider Ring Run", "Rings cleared", "Wing integrity", "Control speed", "Glide speed", "Fly through five rings. A/D steers; W/S changes altitude."},
    .{"Relay Defense", "Relays powered", "Shield", "Repair strength", "Storm speed", "Hold Space at each relay. Dodge the moving storm crystals."},
    .{"Crater Rally", "Laps completed", "Fuel", "Acceleration", "Rolling drag", "W accelerates, S brakes. A/D steers. Pass four checkpoints in order."},
];
INFO :: GAME_INFOS[GAME_INDEX];
GOALS :: int.[5, 5, 5, 5, 3, 2, 5, 5, 3, 2];
RULES :: float32.[1.5, 5, 4, 1, 0.62, 0.18, 5, 6, 3, 0.8];
SCORE :: 0;
RESOURCE :: 4;
POWER :: 8;
RULE :: 12;
GOAL :: 16;
FLAGS :: 18;
LOSS :: 20;
TIME :: 24;
PILOT :: 32;
LIVE_POINTER :: 64;
LIVE_LINK :: 72;
SETTINGS_POINTER :: 80;
SETTINGS_LINK :: 88;
MARK :: 96;

Vec :: struct { x: float32; y: float32; z: float32; }
Controls :: struct {
    x: float32;
    y: float32;
    depth: float32;
    fire: bool;
    pressed: bool;
}

Game :: struct {
    pos: Vec;
    goal_pos: Vec;
    hazards: [5] Vec;
    crates: [2] Vec;
    sockets: [2] Vec;
    phase: float32;
    progress: float32;
    cooldown: float32;
    heading: float32;
    velocity: float32;
    seconds: float64;
    pilot: [16] u8;
    pilot_length: int;
    resource: float32;
    points: int;
    goal: int;
    wave: int;
    route: int;
    carrying: bool;
    indirect_score: bool;
    show_beacon: bool;
    result: enum { RUNNING; WON; LOST; }
}

main :: () {
    args := get_command_line_arguments();
    frame_test := false;
    live_test := false;
    index := 1;
    while index < args.count {
        argument := args[index];
        if argument == "--render-test" frame_test = true;
        else if argument == "--live-test" live_test = true;
        else {
            print("Unknown game option: %\n", argument);
            exit(2);
        }
        index += 1;
    }
    testing := frame_test || live_test;
    region: Region;
    token, published := region_publish(*region);
    if !published { print("Error: publish failed\n"); exit(1); }
    defer free(token);
    defer region_close(*region);
    game: Game;
    if !reset_game(*region, *game) { print("Error: initialization failed\n"); exit(1); }
    window: Native_Window;
    if !native_open(*window, INFO.title, 1000, 720, !testing) { print("Error: window creation failed\n"); exit(1); }
    defer Wn.DestroyWindow(window.handle);
    surface, ready := open_surface(window.handle);
    if !ready { print("Error: OpenGL context creation failed\n"); exit(1); }
    defer close_surface(surface);
    advertise_game(window.handle, token);

    session_line := tprint("Session: %", token);
    print("%\n", session_line);
    if live_test {
        input := open_input();
        while true {
            mark := get_temporary_storage_mark();
            defer set_temporary_storage_mark(mark);
            line, status := read_input_line(*input);
            if status != .LINE || line == "quit" break;
            if line == "relocate" game.indirect_score = !game.indirect_score;
            drive := Controls.{x = 0.5, fire = true, pressed = true};
            advance_game(*region, *game, ifx line == "show" then Controls.{} else drive,
                         ifx line == "show" then 0.0 else 1.0 / 60.0);
            draw_game(*surface, window.handle, *game, session_line, true);
            print("Score=% Resource=% Time=%\n", game.points, game.resource, game.seconds);
        }
        return;
    }

    last_fire, last_copy, last_reset, last_tab := false, false, false, false;
    last_tick := game_ticks();
    frames := 0;
    while !window.closed {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        native_pump();
        if window.closed break;
        tick := game_ticks();
        delta := min(0.05, cast(float32) (tick - last_tick) / 1000.0);
        last_tick = tick;
        controls: Controls;
        active := Wn.GetForegroundWindow() == window.handle;
        if active {
            if game_key(27) break;
            controls.x = key_pair(#char "D", #char "A", 39, 37);
            controls.y = key_pair(#char "W", #char "S", 38, 40);
            controls.depth = key_pair(#char "E", #char "Q", #char "E", #char "Q");
            controls.fire = game_key(32);
            controls.pressed = controls.fire && !last_fire;
            copy := game_key(#char "C");
            if copy && !last_copy CL.os_clipboard_set_text(token);
            last_copy = copy;
            reset := game_key(#char "R");
            if reset && !last_reset reset_game(*region, *game);
            last_reset = reset;
            tab := game_key(9);
            if tab && !last_tab game.indirect_score = !game.indirect_score;
            last_tab = tab;
        }
        last_fire = controls.fire;
        if frame_test controls = .{x = 0.5, y = 0.2, fire = true, pressed = frames == 0};
        advance_game(*region, *game, controls, ifx frame_test then 1.0 / 60.0 else delta);
        draw_game(*surface, window.handle, *game, session_line, frame_test);
        frames += 1;
        if frame_test && frames == 12 {
            if !render_has_depth(surface) { print("Error: missing 3D depth or GL error\n"); exit(1); }
            if game.seconds <= 0 { print("Error: simulation did not advance\n"); exit(1); }
            print("PASS %: 12 OpenGL frames, depth verified, simulation advanced\n", INFO.title);
            return;
        }
        Wn.Sleep(12);
    }
}

game_key :: (key: s32) -> bool { return Wn.GetAsyncKeyState(key) < 0; }

key_pair :: (positive: s32, negative: s32, alternative_pos: s32, alternative_neg: s32) -> float32 {
    p: float32 = ifx game_key(positive) || game_key(alternative_pos) then 1 else 0;
    n: float32 = ifx game_key(negative) || game_key(alternative_neg) then 1 else 0;
    return p - n;
}

reset_game :: (region: *Region, game: *Game) -> bool {
    if !region_begin(region) return false;
    defer region_end(region);
    blank: [REGION_SIZE] u8;
    region.view.bytes = blank;
    b := region.view.bytes.data;
    game.* = .{};
    game.pos = .{0, 0.75, 4};
    game.goal = GOALS[GAME_INDEX];
    game.resource = 100;
    game.show_beacon = true;
    if GAME_INDEX == 5 {
        game.resource = 36;
        game.pos = .{0, 0.75, 3};
        arrange_prisms(game);
    }
    if GAME_INDEX == 7 game.pos.y = 3;
    if GAME_INDEX == 9 { game.pos = .{-6, 0.75, 6}; game.heading = 0.7; }
    write_le(b + RESOURCE, 4, cast(u64) game.resource);
    put_float(b + POWER, ifx GAME_INDEX == 2 || GAME_INDEX == 8 then 1.0 else 6.0);
    put_float(b + RULE, RULES[GAME_INDEX]);
    write_le(b + GOAL, 2, cast(u64) game.goal);
    write_le(b + FLAGS, 1, 4);
    write_le(b + LOSS, 4, 8);
    for "Pilot" b[PILOT + it_index] = it;
    read_pilot(game, b);
    write_le(b + LIVE_POINTER, 8, REGION_BASE + LIVE_LINK);
    write_le(b + SETTINGS_POINTER, 8, REGION_BASE + SETTINGS_LINK);
    write_le(b + SETTINGS_LINK, 8, REGION_BASE);
    write_le(b + MARK, 4, 0x4D4C0100 + GAME_INDEX);
    new_target(game);
    sync_link(b, game);
    return true;
}

sync_link :: (bytes: *u8, game: *Game) {
    write_le(bytes + LIVE_LINK, 8, REGION_BASE + (ifx game.indirect_score then cast(u64) SCORE else RESOURCE));
}

advance_game :: (region: *Region, game: *Game, controls: Controls, dt: float32) {
    if !region_begin(region) return;
    defer region_end(region);
    b := region.view.bytes.data;
    sync_link(b, game);
    read_pilot(game, b);
    game.points = cast(int) min(read_le(b + SCORE, 4), 999999);
    raw_resource := cast(float32) min(read_le(b + RESOURCE, 4), 10000);
    if raw_resource != M.ceil(game.resource) game.resource = raw_resource;
    game.goal = cast(int) max(cast(u64) 1, read_le(b + GOAL, 2));
    flags := b[FLAGS];
    game.show_beacon = (flags & 4) != 0;
    power := bounded_float(b + POWER, 0.1, 30, 1);
    rule := bounded_float(b + RULE, 0.04, 25, RULES[GAME_INDEX]);
    loss := cast(float32) (cast,no_check(s32) read_le(b + LOSS, 4));
    loss = limit(loss, -100, 100);
    clock_bits := read_le(b + TIME, 8);
    incoming := (cast(*float64) *clock_bits).*;
    if !M.is_nan_is_inf(incoming) && incoming >= 0 && incoming <= 86400 && incoming != game.seconds game.seconds = incoming;
    game.result = ifx game.points >= game.goal then .WON else ifx game.resource <= 0 then .LOST else .RUNNING;
    if dt == 0 || game.result != .RUNNING || (flags & 2) != 0 return;
    game.seconds += dt;
    game.phase += dt;
    game.cooldown = max(0.0, game.cooldown - dt);
    immune := (flags & 1) != 0;
    if GAME_INDEX == {
    case 0; salvage_step(game, controls, dt, power, rule, loss, immune);
    case 1; gate_step(game, controls, dt, power, rule, loss, immune, false);
    case 2; foundry_step(game, controls, dt, power, rule, loss, immune);
    case 3; tide_step(game, controls, dt, power, rule, loss, immune);
    case 4; courier_step(game, controls, dt, power, rule, loss, immune);
    case 5; prism_step(game, controls, rule * 6.0 / power, loss, immune);
    case 6; metro_step(game, controls, dt, power, rule, loss, immune);
    case 7; gate_step(game, controls, dt, power, rule, loss, immune, true);
    case 8; relay_step(game, controls, dt, power, rule, loss, immune);
    case 9; rally_step(game, controls, dt, power, rule, loss, immune);
    }
    game.resource = limit(game.resource, 0, 10000);
    write_le(b + SCORE, 4, cast(u64) game.points);
    write_le(b + RESOURCE, 4, cast(u64) M.ceil(game.resource));
    seconds := game.seconds;
    write_le(b + TIME, 8, (cast(*u64) *seconds).*);
}

read_pilot :: (game: *Game, bytes: *u8) {
    game.pilot_length = 0;
    for 0..15 {
        c := bytes[PILOT + it];
        if c == 0 break;
        game.pilot[it] = ifx c >= 32 && c < 127 then c else cast(u8) #char "?";
        game.pilot_length += 1;
    }
}

limit :: (n: float32, low: float32, high: float32) -> float32 { return min(high, max(low, n)); }

put_float :: (bytes: *u8, value: float32) {
    number := value;
    write_le(bytes, 4, (cast(*u32) *number).*);
}

bounded_float :: (bytes: *u8, low: float32, high: float32, fallback: float32) -> float32 {
    bits := cast(u32) read_le(bytes, 4);
    number := (cast(*float32) *bits).*;
    if M.is_nan_is_inf(number) return fallback;
    return limit(number, low, high);
}

within :: (a: Vec, b: Vec, radius: float32) -> bool {
    x := a.x - b.x; y := a.y - b.y; z := a.z - b.z;
    return x*x + y*y + z*z <= radius*radius;
}

walk :: (g: *Game, c: Controls, step: float32) {
    g.pos.x = limit(g.pos.x + c.x * step, -8, 8);
    g.pos.z = limit(g.pos.z - c.y * step, -10, 7);
}

new_target :: (g: *Game) {
    i := g.wave % 5;
    x := float32.[-5, 4, 0, 6, -3];
    z := float32.[-5, -2, 2, -7, 5];
    g.goal_pos = .{x[i], 0.75, z[i]};
    if GAME_INDEX == 1 || GAME_INDEX == 2 || GAME_INDEX == 6 || GAME_INDEX == 7 {
        g.goal_pos.z = -13;
    }
    if GAME_INDEX == 2 || GAME_INDEX == 6 {
        g.goal_pos.x = cast(float32) ((g.wave + 2) % 3 - 1) * 4;
    }
    if GAME_INDEX == 3 || GAME_INDEX == 7 {
        g.goal_pos.y = cast(float32) (g.wave % 3 + 1) * 2;
    }
    if GAME_INDEX == 9 {
        track := Vec.[.{-6,0.75,-7}, .{6,0.75,-7}, .{6,0.75,5}, .{-6,0.75,5}];
        g.goal_pos = track[g.wave % track.count];
    }
}

next_target :: (g: *Game) { g.wave += 1; new_target(g); }

penalty :: (g: *Game, amount: float32, immune: bool) {
    if !immune g.resource -= amount;
}

salvage_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    walk(g, c, dt * power * (ifx c.fire then 1.8 else 1.0));
    if c.fire penalty(g, dt * 3, immune);
    for *rock: g.hazards {
        angle := g.phase * rule * 0.4 + cast(float32) it_index * 1.3;
        rock.* = .{M.sin(angle) * 7, 0.75, M.cos(angle) * 6 - 1};
        if g.cooldown == 0 && within(g.pos, rock.*, 1.2) {
            penalty(g, loss, immune);
            g.cooldown = 0.8;
        }
    }
    if within(g.pos, g.goal_pos, 1.3) { g.points += 1; next_target(g); }
}

gate_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool, airborne: bool) {
    g.pos.x = limit(g.pos.x + c.x * dt * power, -8, 8);
    if airborne g.pos.y = limit(g.pos.y + c.y * dt * power, 1, 7);
    g.goal_pos.z += dt * rule;
    if g.goal_pos.z >= g.pos.z {
        g.goal_pos.z = g.pos.z;
        if within(g.pos, g.goal_pos, ifx airborne then 1.65 else 1.4) g.points += 1;
        else penalty(g, loss, immune);
        next_target(g);
    }
}

foundry_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    g.pos.x = limit(g.pos.x + c.x * dt * 8, -7, 7);
    g.goal_pos.z += dt * rule;
    if c.fire && g.cooldown == 0 {
        g.cooldown = 0.32;
        if M.abs(g.pos.x - g.goal_pos.x) < 1.2 {
            g.progress += power;
            if g.progress >= 2 { g.points += 1; g.progress = 0; next_target(g); }
        }
    }
    if g.goal_pos.z >= 3 { penalty(g, loss, immune); g.progress = 0; next_target(g); }
}

tide_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    walk(g, c, dt * power);
    g.pos.y = limit(g.pos.y + c.depth * dt * power, 0.75, 7);
    if g.pos.y >= 6.7 {
        if g.resource < 100 g.resource = min(100.0, g.resource + dt * 9);
    } else penalty(g, dt * rule * loss / 8, immune);
    if within(g.pos, g.goal_pos, 1.35) { g.points += 1; next_target(g); }
}

courier_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    walk(g, c, dt * power * (ifx g.carrying then min(rule, 1.25) else 1.0));
    if c.x != 0 || c.y != 0 penalty(g, dt * (ifx g.carrying then 1.2 else 0.45) * loss / 8, immune);
    if !within(g.pos, g.goal_pos, 1.25) return;
    if g.carrying { g.points += 1; g.carrying = false; next_target(g); }
    else { g.carrying = true; g.goal_pos = .{7, 0.75, 5}; }
}

arrange_prisms :: (g: *Game) {
    g.crates[0] = .{-2, 0.75, 1};
    g.crates[1] = .{2, 0.75, 1};
    g.sockets[0] = .{-2, 0.75, ifx g.wave % 2 == 0 then -2.0 else -4.0};
    g.sockets[1] = .{2, 0.75, ifx g.wave % 2 == 0 then -3.0 else -5.0};
}

prism_step :: (g: *Game, c: Controls, rule: float32, loss: float32, immune: bool) {
    if g.cooldown > 0 || (c.x == 0 && c.y == 0) return;
    g.cooldown = rule;
    dx := c.x;
    dz := ifx dx == 0 then -c.y else 0;
    next := Vec.{g.pos.x + dx, 0.75, g.pos.z + dz};
    if M.abs(next.x) > 5 || M.abs(next.z) > 5 return;
    for *crate: g.crates {
        if !within(next, crate.*, 0.1) continue;
        pushed := Vec.{next.x + dx, 0.75, next.z + dz};
        if M.abs(pushed.x) > 5 || M.abs(pushed.z) > 5 || within(pushed, g.crates[1-it_index], 0.1) return;
        crate.* = pushed;
        break;
    }
    g.pos = next;
    penalty(g, loss / 8, immune);
    if within(g.crates[0], g.sockets[0], 0.1) && within(g.crates[1], g.sockets[1], 0.1) {
        g.points += 1;
        g.wave += 1;
        g.pos = .{0, 0.75, 3};
        g.resource += 14;
        arrange_prisms(g);
    }
}

metro_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    if g.cooldown == 0 && (c.x != 0 || c.pressed) {
        if c.pressed g.route = 0;
        else if c.x > 0 g.route = min(1, g.route + 1);
        else g.route = max(-1, g.route - 1);
        g.cooldown = 1.0 / power;
    }
    g.pos.x = cast(float32) g.route * 4;
    g.goal_pos.z += dt * rule;
    if g.goal_pos.z < 4 return;
    if g.pos.x == g.goal_pos.x g.points += 1;
    else penalty(g, loss, immune);
    next_target(g);
}

relay_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    walk(g, c, dt * 6.5);
    g.hazards[0] = .{M.sin(g.phase * rule * 0.4) * 7, 0.75, M.cos(g.phase * rule * 0.3) * 6};
    if g.cooldown == 0 && within(g.pos, g.hazards[0], 1.2) {
        penalty(g, loss, immune);
        g.cooldown = 0.7;
    }
    if !c.fire || !within(g.pos, g.goal_pos, 1.8) return;
    g.progress += dt * power;
    if g.progress >= 2 { g.progress = 0; g.points += 1; next_target(g); }
}

rally_step :: (g: *Game, c: Controls, dt: float32, power: float32, rule: float32, loss: float32, immune: bool) {
    g.heading += c.x * dt * (1.25 + g.velocity * 0.1);
    g.velocity = limit(g.velocity + (c.y * power - rule) * dt, 0, 7);
    g.pos.x = limit(g.pos.x + M.sin(g.heading) * g.velocity * dt, -8.5, 8.5);
    g.pos.z = limit(g.pos.z - M.cos(g.heading) * g.velocity * dt, -10, 7);
    penalty(g, g.velocity * dt * 0.28 * loss / 8, immune);
    if within(g.pos, g.goal_pos, 1.6) {
        next_target(g);
        if g.wave % 4 == 0 g.points += 1;
    }
}

#scope_file
kernel_ticks :: #system_library "kernel32";
game_ticks :: () -> u64 #foreign kernel_ticks "GetTickCount64";
