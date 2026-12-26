STONE :: Color.{0.30,0.34,0.37};
EMBER :: Color.{0.97,0.54,0.22};
ICE :: Color.{0.32,0.86,0.87};
#load "scene_world.jai";
#load "scene_hud.jai";
#load "camera.jai";
render :: (surface: *Surface, window: Wn.HWND, w: *World, token: string, swap: bool) {
    rect: Wn.RECT;
    Wn.GetClientRect(window,*rect);
    if rect.right<1 || rect.bottom<1 return;
    surface.width=rect.right; surface.height=rect.bottom;
    glViewport(0,0,rect.right,rect.bottom);
    glClearColor(0.035,0.055,0.075,1);
    glClear(0x4100);
    // Reserve real viewport space for the HUD instead of drawing over the
    // shrine/player at the near end of the courtyard.
    world_height:=cast(s32)max(1,rect.bottom-250);
    glViewport(0,134,rect.right,world_height);
    glEnable(0x0B71);
    glMatrixMode(0x1701); glLoadIdentity();
    ratio:=cast(float64)rect.right/cast(float64)world_height;
    glFrustum(-ratio*0.52,ratio*0.52,-0.52,0.52,1,120);
    glMatrixMode(0x1700); glLoadIdentity();
    camera_apply(w);
    scene_world(w);
    glViewport(0,0,rect.right,rect.bottom);
    glDisable(0x0B71);
    glMatrixMode(0x1701); glLoadIdentity();
    glOrtho(0,cast(float64)rect.right,0,cast(float64)rect.bottom,-1,1);
    glMatrixMode(0x1700); glLoadIdentity();
    scene_hud(surface,w,token);
    if swap Wn.SwapBuffers(surface.dc);
}
text :: (font:u32,x:float32,y:float32,s:string,color:Color) {
    if font==0 return;
    shade(color,1); glRasterPos2f(x,y); glListBase(font);
    glCallLists(cast(s32)s.count,0x1401,s.data);
}
bar :: (x:float32,y:float32,width:float32,height:float32,color:Color) {
    shade(color,1); glBegin(7);
    vertex(.{x,y,0}); vertex(.{x+width,y,0}); vertex(.{x+width,y+height,0}); vertex(.{x,y+height,0});
    glEnd();
}
