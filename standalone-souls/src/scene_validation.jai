// Native framebuffer verification, independent of any inspector or image tool.
validate_scenes :: (surface:*Surface,window:Wn.HWND,world:*World,token:string,prefix:string) -> bool {
    widths:=int.[1120,640,1440,1120,1120,1120,1120,1120,1120];
    heights:=int.[800,480,900,800,800,800,800,800,800];
    for 0..8 {
        index:=it;
        rect:=Wn.RECT.{0,0,cast(s32)widths[index],cast(s32)heights[index]};
        Wn.AdjustWindowRectEx(*rect,Wn.WS_OVERLAPPEDWINDOW|Wn.WS_CLIPCHILDREN,0,0);
        scene_move(window,0,0,rect.right-rect.left,rect.bottom-rect.top,0);
        native_pump();
        preview:=world.*;
        preview.clock=2.3;
        preview.name_count=8;
        for "Wanderer" preview.name[it_index]=it;
        if index==1 { preview.hp=31; preview.fp=7; preview.stamina=44; preview.lost_runes=125; }
        if index==2 {
            for 0..2 preview.actors[it].state=.DEAD;
            preview.actors[3].state=.WINDUP; preview.actors[3].timer=0.3;
            preview.actors[3].p=.{1,1.3,1}; preview.action=.HEAVY; preview.action_time=0.38; preview.action_duration=0.9; preview.guarding=true; preview.lock_target=3;
        }
        if index==3 {
            preview.victorious=true;
            for *actor:preview.actors actor.state=.DEAD;
        }
        if index==4 { preview.action=.ROLL; preview.action_duration=0.55; preview.action_time=0.26; preview.roll_direction=.{0,0,-1}; }
        if index==5 { preview.action=.HEAL; preview.action_duration=0.9; preview.action_time=0.5; }
        if index==6 { preview.action=.GUARD_BREAK; preview.action_duration=1.1; preview.action_time=0.2; }
        if index==7 preview.paused=true;
        if index==8 { preview.hp=0; preview.death_time=1.1; }
        render(surface,window,*preview,token,false);
        if glGetError()!=0 return false;
        hits:=0;
        for row:1..4 for column:1..4 {
            depth:float32;
            glReadPixels(cast(s32)(surface.width*column/5),cast(s32)(surface.height*row/5),1,1,0x1902,0x1406,*depth);
            if depth>0 && depth<1 hits+=1;
        }
        if hits<2 || glGetError()!=0 return false;
        if prefix!="" && !capture_scene(surface,tprint("%-%.bmp",prefix,index)) return false;
    }
    print("PASS Cinder Hollow scenes: nine framebuffer/depth checks: layouts, combat poses, pause, death and victory.\n");
    return true;
}

capture_scene :: (surface:*Surface,path:string) -> bool {
    stride:=(cast(int)surface.width*3+3)&~3;
    count:=stride*cast(int)surface.height;
    rgb:=NewArray(count,u8);
    defer free(rgb.data);
    glReadPixels(0,0,surface.width,surface.height,0x1907,0x1401,rgb.data);
    if glGetError()!=0 return false;
    output:=NewArray(count+54,u8);
    defer free(output.data);
    output[0]=66; output[1]=77;
    write_le(output.data+2,4,cast(u64)(count+54));
    write_le(output.data+10,4,54); write_le(output.data+14,4,40);
    write_le(output.data+18,4,cast(u64)surface.width);
    write_le(output.data+22,4,cast(u64)surface.height);
    write_le(output.data+26,2,1); write_le(output.data+28,2,24);
    write_le(output.data+34,4,cast(u64)count);
    // Both BMP and OpenGL use a bottom-left origin here; only swap RGB to BGR.
    for row:0..cast(int)surface.height-1 for column:0..cast(int)surface.width-1 {
        offset:=row*stride+column*3;
        output[54+offset]=rgb[offset+2]; output[55+offset]=rgb[offset+1]; output[56+offset]=rgb[offset];
    }
    return Scene_File.write_entire_file(path,string.{count=output.count,data=output.data});
}

#scope_file
Scene_File :: #import "File";
scene_user :: #system_library "user32";
scene_move :: (window:Wn.HWND,x:s32,y:s32,width:s32,height:s32,repaint:s32)->s32 #foreign scene_user "MoveWindow";
