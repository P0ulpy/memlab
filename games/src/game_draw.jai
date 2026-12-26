Surface :: struct {
    dc: Wn.HDC;
    rc: Wn.HGLRC;
    font: u32;
    width: s32;
    height: s32;
}

Color :: struct { r: float32; g: float32; b: float32; }
Palette :: struct { sky: Color; floor: Color; trim: Color; prop: Color; }

PALETTES :: Palette.[
    .{.{0.025,0.04,0.12}, .{0.12,0.16,0.27}, .{0.30,0.53,0.85}, .{0.40,0.36,0.65}},
    .{.{0.42,0.62,0.78}, .{0.72,0.84,0.92}, .{0.5,0.65,0.82}, .{0.10,0.31,0.30}},
    .{.{0.18,0.07,0.09}, .{0.36,0.23,0.22}, .{0.77,0.39,0.18}, .{0.69,0.28,0.15}},
    .{.{0.01,0.18,0.25}, .{0.09,0.33,0.40}, .{0.11,0.58,0.66}, .{0.20,0.48,0.42}},
    .{.{0.1,0.21,0.20}, .{0.22,0.42,0.33}, .{0.56,0.67,0.36}, .{0.19,0.58,0.33}},
    .{.{0.10,0.06,0.16}, .{0.28,0.21,0.39}, .{0.55,0.39,0.69}, .{0.49,0.29,0.60}},
    .{.{0.07,0.13,0.18}, .{0.20,0.26,0.33}, .{0.49,0.62,0.71}, .{0.35,0.43,0.54}},
    .{.{0.25,0.49,0.69}, .{0.29,0.50,0.60}, .{0.51,0.72,0.82}, .{0.68,0.80,0.85}},
    .{.{0.16,0.06,0.21}, .{0.29,0.20,0.38}, .{0.51,0.29,0.70}, .{0.49,0.28,0.60}},
    .{.{0.27,0.12,0.12}, .{0.48,0.29,0.24}, .{0.75,0.47,0.30}, .{0.53,0.32,0.25}},
];
PALETTE :: PALETTES[GAME_INDEX];
CYAN :: Color.{0.20,0.90,0.95};
GOLDEN :: Color.{1,0.78,0.27};
RED :: Color.{1,0.28,0.33};
GREEN :: Color.{0.37,0.87,0.55};

open_surface :: (window: Wn.HWND) -> Surface, bool {
    surface: Surface;
    surface.dc = Wn.GetDC(window);
    if surface.dc == null return surface, false;
    pfd: Wn.PIXELFORMATDESCRIPTOR;
    pfd.nSize = size_of(Wn.PIXELFORMATDESCRIPTOR);
    pfd.nVersion = 1;
    pfd.dwFlags = Wn.PFD_DRAW_TO_WINDOW | Wn.PFD_SUPPORT_OPENGL | Wn.PFD_DOUBLEBUFFER;
    pfd.iPixelType = Wn.PFD_TYPE_RGBA;
    pfd.cColorBits = 24;
    pfd.cDepthBits = 24;
    format := Wn.ChoosePixelFormat(surface.dc, *pfd);
    if format == 0 || Wn.SetPixelFormat(surface.dc, format, *pfd) == 0 return surface, false;
    surface.rc = Wn.wglCreateContext(surface.dc);
    if surface.rc == null return surface, false;
    if Wn.wglMakeCurrent(surface.dc, surface.rc) == 0 {
        Wn.wglDeleteContext(surface.rc);
        return surface, false;
    }
    surface.font = glGenLists(128);
    if surface.font != 0 && Wn.wglUseFontBitmapsW(surface.dc, 32, 96, surface.font+32) == 0 {
        glDeleteLists(surface.font, 128);
        surface.font = 0;
    }
    return surface, true;
}

close_surface :: (surface: Surface) {
    if surface.font != 0 glDeleteLists(surface.font, 128);
    Wn.wglMakeCurrent(null, null);
    Wn.wglDeleteContext(surface.rc);
}

draw_game :: (surface: *Surface, window: Wn.HWND, game: *Game, session: string, offscreen: bool) {
    rect: Wn.RECT;
    Wn.GetClientRect(window, *rect);
    surface.width = rect.right;
    surface.height = rect.bottom;
    if rect.right <= 0 || rect.bottom <= 0 return;
    glViewport(0, 0, rect.right, rect.bottom);
    glClearColor(PALETTE.sky.r, PALETTE.sky.g, PALETTE.sky.b, 1);
    glClear(0x4100);
    glEnable(0x0B71);
    glMatrixMode(0x1701);
    glLoadIdentity();
    ratio := cast(float64) rect.right / cast(float64) rect.bottom;
    glFrustum(-ratio * 0.53, ratio * 0.53, -0.53, 0.53, 1, 120);
    glMatrixMode(0x1700);
    glLoadIdentity();
    glTranslatef(0, -4.1, -24);
    glRotatef(28, 1, 0, 0);
    draw_world(game);
    if surface.font != 0 draw_hud(surface.*, game, session);
    else Wn.SetWindowTextW(window, native_wide(tprint("% | % | % %/% | C copies token",
                                     INFO.title, session, INFO.score, game.points, game.goal)));
    if !offscreen Wn.SwapBuffers(surface.dc);
}

draw_world :: (g: *Game) {
    box(.{0,-0.36,-2.5}, .{10,0.3,12.5}, PALETTE.floor);
    for -9..9 box(.{cast(float32) it,-0.042,-2.5}, .{0.014,0.012,12.4}, PALETTE.trim);
    for -14..9 box(.{0,-0.041,cast(float32) it}, .{9.9,0.012,0.013}, PALETTE.trim);

    for 0..10 {
        z := -14.0 + cast(float32) it * 2.2;
        height := 1.0 + cast(float32) (it * 7 % 6) * 0.42;
        if GAME_INDEX == 1 || GAME_INDEX == 4 || GAME_INDEX == 9 {
            gem(.{-10.5,height*0.5,z}, height, PALETTE.prop, 0);
            gem(.{10.5,height*0.5,z+0.9}, height, PALETTE.prop, 0);
        } else {
            box(.{-10.7,height*0.5,z}, .{0.75,height*0.5,0.7}, PALETTE.prop);
            box(.{10.7,height*0.5,z+0.7}, .{0.75,height*0.5,0.7}, PALETTE.prop);
        }
    }
    if GAME_INDEX == 0 || GAME_INDEX == 8 {
        count := ifx GAME_INDEX == 0 then 5 else 1;
        for 0..count-1 {
            gem(g.hazards[it], 0.8, RED, cast(float32) g.phase * 87);
        }
    }
    if GAME_INDEX == {
    case 1;
        p := g.goal_pos;
        box(.{p.x-1.5,1.08,p.z}, .{0.14,1.1,0.2}, CYAN);
        box(.{p.x+1.5,1.08,p.z}, .{0.14,1.1,0.2}, CYAN);
        box(.{p.x,2.1,p.z}, .{1.5,0.12,0.2}, CYAN);
    case 2;
        box(g.goal_pos, .{0.73,0.55,0.7}, RED);
        if g.cooldown > 0.23 {
            box(.{g.pos.x,0.77,g.pos.z-4}, .{0.05,0.05,4}, GOLDEN);
        }
    case 5;
        for 0..1 {
            s := g.sockets[it];
            box(.{s.x,0.03,s.z}, .{0.6,0.05,0.6}, GREEN);
            box(g.crates[it], .{0.44,0.6,0.44}, ifx within(g.crates[it], s, 0.1) then GREEN else GOLDEN);
        }
    case 6;
        colors := Color.[RED, GOLDEN, GREEN];
        for 0..2 {
            x := cast(float32) (it-1) * 4;
            box(.{x-0.65,0.06,-3}, .{0.045,0.11,11}, colors[it]);
            box(.{x+0.65,0.06,-3}, .{0.045,0.11,11}, colors[it]);
            box(.{x,1.4,6.8}, .{1.1,1.4,0.3}, colors[it]);
        }
        lane := cast(int) (g.goal_pos.x / 4) + 1;
        box(.{0,0.64,g.goal_pos.z}, .{0.68,0.62,1.15}, colors[lane]);
    case 7;
        ring(g.goal_pos, 1.68, CYAN);
    case 9;
        for 0..3 {
            p := Vec.{ifx it % 2 == 0 then -6.0 else 6.0, 0.06, ifx it < 2 then -7.0 else 5.0};
            box(p, .{1.65,0.15,1.3}, PALETTE.prop);
        }
        box(g.goal_pos, .{1.15,0.48,0.2}, GOLDEN);
    case;
        c := ifx g.carrying then CYAN else GOLDEN;
        gem(g.goal_pos, 0.65, c, g.phase*94);
    }
    if g.show_beacon && GAME_INDEX != 5 {
        t := g.goal_pos;
        box(.{t.x,0.06,t.z}, .{1.15,0.055,1.15}, CYAN);
    }
    if GAME_INDEX == 0 || GAME_INDEX == 7 || GAME_INDEX == 9 {
        glPushMatrix();
        glTranslatef(g.pos.x,g.pos.y,g.pos.z);
        glRotatef(-g.heading*57.29578,0,1,0);
        box(.{0,0,0}, .{0.48,0.25,0.84}, CYAN);
        box(.{0,0,0.15}, .{1.04,0.09,0.27}, CYAN);
        box(.{0,0.29,0.06}, .{0.32,0.18,0.35}, .{0.83,0.92,1});
        glPopMatrix();
    } else {
        box(g.pos, .{0.47,0.53,0.48}, CYAN);
        box(.{g.pos.x,g.pos.y+0.55,g.pos.z}, .{0.25,0.14,0.25}, .{0.83,0.94,1});
    }
}

box :: (p: Vec, half: Vec, color: Color) {
    x := p.x; y := p.y; z := p.z;
    a := half.x; b := half.y; c := half.z;
    v := Vec.[.{x-a,y-b,z-c}, .{x+a,y-b,z-c}, .{x+a,y+b,z-c}, .{x-a,y+b,z-c},
              .{x-a,y-b,z+c}, .{x+a,y-b,z+c}, .{x+a,y+b,z+c}, .{x-a,y+b,z+c}];
    faces :: int.[0,1,2,3, 5,4,7,6, 4,0,3,7, 1,5,6,2, 3,2,6,7, 4,5,1,0];
    factors :: float32.[0.62,0.76,0.58,0.86,1,0.45];
    glBegin(7);
    for 0..5 {
        i := it;
        shade(color, factors[i]);
        for 0..3 vertex(v[faces[i*4+it]]);
    }
    glEnd();
}

gem :: (p: Vec, radius: float32, color: Color, spin: float32) {
    glPushMatrix();
    glTranslatef(p.x,p.y,p.z);
    glRotatef(spin,0,1,0);
    base := Vec.[.{radius,0,0}, .{0,0,radius}, .{-radius,0,0}, .{0,0,-radius}];
    glBegin(4);
    for 0..3 {
        shade(color, 1.0 - cast(float32) it * 0.12);
        vertex(.{0,radius,0}); vertex(base[it]); vertex(base[(it+1)%4]);
        shade(color, 0.65 - cast(float32) it * 0.07);
        vertex(.{0,-radius,0}); vertex(base[(it+1)%4]); vertex(base[it]);
    }
    glEnd();
    glPopMatrix();
}

ring :: (p: Vec, r: float32, color: Color) {
    angle :: M.TAU / 32.0;
    glBegin(7);
    for 0..31 {
        a := cast(float32) it * angle;
        b := a + angle;
        shade(color, 0.75 + 0.25*M.sin(a));
        vertex(.{p.x+M.cos(a)*r,p.y+M.sin(a)*r,p.z});
        vertex(.{p.x+M.cos(b)*r,p.y+M.sin(b)*r,p.z});
        vertex(.{p.x+M.cos(b)*(r+0.23),p.y+M.sin(b)*(r+0.23),p.z-0.13});
        vertex(.{p.x+M.cos(a)*(r+0.23),p.y+M.sin(a)*(r+0.23),p.z-0.13});
    }
    glEnd();
}

draw_hud :: (surface: Surface, g: *Game, session: string) {
    glDisable(0x0B71);
    glMatrixMode(0x1701);
    glLoadIdentity();
    glOrtho(0,cast(float64) surface.width,0,cast(float64) surface.height,-1,1);
    glMatrixMode(0x1700);
    glLoadIdentity();
    height := cast(float32) surface.height;
    width := cast(float32) surface.width;
    glBegin(7);
    shade(.{0.055,0.075,0.12}, 1);
    vertex(.{0,height,0}); vertex(.{width,height,0}); vertex(.{width,height-76,0}); vertex(.{0,height-76,0});
    vertex(.{0,36,0}); vertex(.{width,36,0}); vertex(.{width,0,0}); vertex(.{0,0,0});
    glEnd();
    pilot := string.{count = g.pilot_length, data = g.pilot.data};
    hud_line(surface.font, 14, height-21, tprint("%   |   %   |   % %/%   |   % %   |   % s",
             INFO.title, pilot, INFO.score, g.points, g.goal, INFO.resource, cast(int) g.resource, cast(int) g.seconds), CYAN);
    hud_line(surface.font, 14, height-43, INFO.hint, .{0.90,0.93,0.97});
    if g.result != .RUNNING {
        hud_line(surface.font, 16, height-65, ifx g.result == .WON then "Objective complete. R restarts." else "Run over. R restarts.", GOLDEN);
    }
    hud_line(surface.font, 14, 14, session, CYAN);
    hud_line(surface.font, max(340.0, width-360), 14, "C copy token  |  Tab redirect watch  |  R reset", .{0.9,0.93,0.97});
}

hud_line :: (font: u32, x: float32, y: float32, label: string, color: Color) {
    shade(color, 1);
    glRasterPos2f(x,y);
    glListBase(font);
    glCallLists(cast(s32) label.count, 0x1401, label.data);
}

render_has_depth :: (surface: Surface) -> bool {
    if surface.width == 0 || surface.height == 0 return false;
    sample: float32;
    glReadPixels(surface.width/2, surface.height/3, 1, 1, 0x1902, 0x1406, *sample);
    return glGetError() == 0 && sample > 0 && sample < 1;
}

shade :: (c: Color, f: float32) { glColor3f(c.r*f,c.g*f,c.b*f); }
vertex :: (v: Vec) { glVertex3f(v.x,v.y,v.z); }

#scope_file
gl_legacy :: #system_library "opengl32";
glBegin :: (mode: u32) #foreign gl_legacy;
glEnd :: () #foreign gl_legacy;
glVertex3f :: (x: float32, y: float32, z: float32) #foreign gl_legacy;
glColor3f :: (r: float32, g: float32, b: float32) #foreign gl_legacy;
glViewport :: (x: s32, y: s32, width: s32, height: s32) #foreign gl_legacy;
glClearColor :: (r: float32, g: float32, b: float32, a: float32) #foreign gl_legacy;
glClear :: (mask: u32) #foreign gl_legacy;
glEnable :: (value: u32) #foreign gl_legacy;
glDisable :: (value: u32) #foreign gl_legacy;
glMatrixMode :: (value: u32) #foreign gl_legacy;
glLoadIdentity :: () #foreign gl_legacy;
glFrustum :: (l: float64, r: float64, b: float64, t: float64, n: float64, f: float64) #foreign gl_legacy;
glOrtho :: (l: float64, r: float64, b: float64, t: float64, n: float64, f: float64) #foreign gl_legacy;
glTranslatef :: (x: float32, y: float32, z: float32) #foreign gl_legacy;
glRotatef :: (angle: float32, x: float32, y: float32, z: float32) #foreign gl_legacy;
glPushMatrix :: () #foreign gl_legacy;
glPopMatrix :: () #foreign gl_legacy;
glGetError :: () -> u32 #foreign gl_legacy;
glReadPixels :: (x: s32, y: s32, w: s32, h: s32, format: u32, kind: u32, target: *void) #foreign gl_legacy;
glGenLists :: (count: s32) -> u32 #foreign gl_legacy;
glDeleteLists :: (base: u32, count: s32) #foreign gl_legacy;
glListBase :: (value: u32) #foreign gl_legacy;
glRasterPos2f :: (x: float32, y: float32) #foreign gl_legacy;
glCallLists :: (count: s32, kind: u32, data: *void) #foreign gl_legacy;
