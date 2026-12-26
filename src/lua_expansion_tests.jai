lua_expansion_tests :: (path:string)->bool {
    app:Inspector; app.lua.owner=*app;
    issue:=lua_open(*app.lua,path); defer lua_close_runtime(*app.lua);
    if issue!="" { print("FAIL LuaCall runtime: %\n",issue); return false; }
    app.assembler.lua=*app.lua;
    source::#string AA
{
LuaCall(error('comment must not run'))
}
[ENABLE]
LuaCall(local values={text='(){} // markers'}; assert(values.text=='(){} // markers'); _inline_count=(_inline_count or 0)+1; return {ignored=true})
LuaCall (return 'this is not assembler output')
[DISABLE]
LuaCall(_inline_count=_inline_count+10)
AA;
    _,checked:=aa_expand_lua(*app.assembler,*app.region,source,true,syntax_only=true);
    if checked!="" { print("FAIL LuaCall syntax: %\n",checked); return false; }
    app.lua.get_field(app.lua.state,-10002,"_inline_count\0".data);
    if app.lua.type(app.lua.state,-1)!=0 return false;
    app.lua.set_top(app.lua.state,0);
    _,enabled:=aa_expand_lua(*app.assembler,*app.region,source,true);
    if enabled!="" { print("FAIL LuaCall enable: %\n",enabled); return false; }
    app.lua.get_field(app.lua.state,-10002,"_inline_count\0".data);
    if app.lua.to_integer(app.lua.state,-1)!=1 return false;
    app.lua.set_top(app.lua.state,0);
    _,disabled:=aa_expand_lua(*app.assembler,*app.region,source,false);
    if disabled!="" return false;
    app.lua.get_field(app.lua.state,-10002,"_inline_count\0".data);
    if app.lua.to_integer(app.lua.state,-1)!=11 return false;
    app.lua.set_top(app.lua.state,0);
    _,bad:=aa_expand_lua(*app.assembler,*app.region,"[ENABLE]\nLuaCall(local = broken)\n",true,syntax_only=true);
    if bad=="" return false;
    print("PASS LuaCall: inline chunks, braces/strings, section selection, discarded results, syntax-only non-execution and invalid syntax. No target code executed.\n");
    return true;
}
