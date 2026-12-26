camera_apply :: (w:*World) {
    focus:=w.camera_target;
    ahead:=direction(w.camera_yaw*360/M.TAU+180);
    target:=Vec.{focus.x+ahead.x*1.6,1.05,focus.z+ahead.z*1.6};
    eye:=Vec.{focus.x+M.sin(w.camera_yaw)*M.cos(w.camera_pitch)*w.camera_distance,
              1.05+M.sin(w.camera_pitch)*w.camera_distance,
              focus.z+M.cos(w.camera_yaw)*w.camera_distance};
    eye.x=bound(eye.x,-8.8,8.8); eye.z=bound(eye.z,-16.2,13);
    eye.x+=M.sin(w.clock*97)*w.shake*0.12;
    delta:=Vec.{target.x-eye.x,target.y-eye.y,target.z-eye.z};
    length:=M.sqrt(delta.x*delta.x+delta.y*delta.y+delta.z*delta.z);
    if length<0.01 length=0.01;
    f:=Vec.{delta.x/length,delta.y/length,delta.z/length};
    right:=unit_xz(.{-f.z,0,f.x});
    up:=Vec.{-right.z*f.y,right.z*f.x-right.x*f.z,right.x*f.y};
    matrix:=float32.[right.x,up.x,-f.x,0, right.y,up.y,-f.y,0, right.z,up.z,-f.z,0,
        -(right.x*eye.x+right.z*eye.z),-(up.x*eye.x+up.y*eye.y+up.z*eye.z),f.x*eye.x+f.y*eye.y+f.z*eye.z,1];
    glLoadMatrixf(matrix.data);
}
