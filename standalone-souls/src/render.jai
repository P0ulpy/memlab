Surface :: struct {
    window: Wn.HWND;
    dc: Wn.HDC;
    rc: Wn.HGLRC;
    font: u32;
    width: s32;
    height: s32;
}

Color :: struct { r: float32; g: float32; b: float32; }

open_surface :: (window: Wn.HWND) -> Surface, bool {
    surface: Surface;
    surface.window=window;
    ready:=false;
    defer if !ready {
        if surface.rc!=null {
            Wn.wglMakeCurrent(null,null);
            Wn.wglDeleteContext(surface.rc);
        }
        if surface.dc!=null Wn.ReleaseDC(window,surface.dc);
    }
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
        return surface, false;
    }
    surface.font = glGenLists(128);
    if surface.font != 0 && Wn.wglUseFontBitmapsW(surface.dc, 32, 96, surface.font+32) == 0 {
        glDeleteLists(surface.font, 128);
        surface.font = 0;
    }
    ready=true;
    return surface, true;
}

close_surface :: (surface: Surface) {
    if surface.font != 0 glDeleteLists(surface.font, 128);
    Wn.wglMakeCurrent(null, null);
    Wn.wglDeleteContext(surface.rc);
    Wn.ReleaseDC(surface.window,surface.dc);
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

shade :: (c: Color, f: float32) { glColor3f(c.r*f,c.g*f,c.b*f); }
vertex :: (v: Vec) { glVertex3f(v.x,v.y,v.z); }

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
glLoadMatrixf :: (matrix:*float32) #foreign gl_legacy;
glFrustum :: (l: float64, r: float64, b: float64, t: float64, n: float64, f: float64) #foreign gl_legacy;
glOrtho :: (l: float64, r: float64, b: float64, t: float64, n: float64, f: float64) #foreign gl_legacy;
glTranslatef :: (x: float32, y: float32, z: float32) #foreign gl_legacy;
glRotatef :: (angle: float32, x: float32, y: float32, z: float32) #foreign gl_legacy;
glScalef :: (x:float32,y:float32,z:float32) #foreign gl_legacy;
glPushMatrix :: () #foreign gl_legacy;
glPopMatrix :: () #foreign gl_legacy;
glGetError :: () -> u32 #foreign gl_legacy;
glReadPixels :: (x: s32, y: s32, w: s32, h: s32, format: u32, kind: u32, target: *void) #foreign gl_legacy;
glGenLists :: (count: s32) -> u32 #foreign gl_legacy;
glDeleteLists :: (base: u32, count: s32) #foreign gl_legacy;
glListBase :: (value: u32) #foreign gl_legacy;
glRasterPos2f :: (x: float32, y: float32) #foreign gl_legacy;
glCallLists :: (count: s32, kind: u32, data: *void) #foreign gl_legacy;
