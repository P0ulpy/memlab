#import "Basic";
C :: #import "Compiler";
B :: #import "BuildCpp";
F :: #import "File";
#run {
    C.set_build_options_dc(.{do_output=false});
    assert(set_working_directory(tprint("%/..",#filepath)));
    args:=C.get_toplevel_command_line();
    if args.count!=1 { print("usage: jaic tools/build_c.jai - dll|lua\n"); exit(2); }
    assert(F.make_directory_if_it_does_not_exist("bin"));
    if args[0]=="dll" {
        // BuildCpp chooses C for a .c source and discovers the native toolchain.
        if !B.build_cpp_dynamic_lib("bin/aa-fixture","tests/aa-fixture.c") exit(1);
    } else if args[0]=="lua" {
        names:=string.["lapi","lcode","lctype","ldebug","ldo","ldump","lfunc","lgc","llex","lmem","lobject","lopcodes","lparser","lstate","lstring","ltable","ltm","lundump","lvm","lzio","lauxlib","lbaselib","lbitlib","lcorolib","ldblib","liolib","lmathlib","loslib","lstrlib","ltablib","lutf8lib","loadlib","linit"];
        files:[..]string;
        for names array_add(*files,tprint(".build/lua-5.3.6/src/%.c",it));
        if !B.build_cpp_dynamic_lib("bin/lua53",..files,extra=string.["/DLUA_BUILD_AS_DLL","/DLUA_COMPAT_5_2"]) exit(1);
        text,ok:=F.read_entire_file(".build/lua-5.3.6/doc/readme.html"); assert(ok);
        assert(F.write_entire_file("bin/lua53-license-and-readme.html",text)); free(text);
    } else exit(2);
}
