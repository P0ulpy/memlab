#load "native_tools.jai";
// Single public task registry shared by build.jai and the portable Jai runner.
#import "Basic";
Task_Process :: #import "Process";
Task_File :: #import "File";
Task_Compile :: #type (name:string)->bool;
Task_Options :: struct { name:string="memlab"; dry:bool; portable:bool; prebuilt:bool; compile:Task_Compile; }
task_options:Task_Options;
task_native_prepared:bool;
task_souls_prepared:bool;
Task_Test :: struct { name:string; }
TASK_TESTS :: Task_Test.[
    .{"utilities"}, .{"scans"},
    .{"files"}, .{"codec"},
    .{"gui"}, .{"full-table"},
    .{"games"}, .{"integration"},
    .{"assembler"},
    .{"tasks"},
    .{"lua-expansion"},
    .{"forms"},
    .{"item-give"},
    .{"contract-readonly"},
    .{"gaps"},
];
task_parent :: (path:string)->string {
    last:= -1; for path if it==47 || it==92 last=it_index;
    if last<0 return ".";
    return .{count=last,data=path.data};
}
task_exists :: (path:string)->bool {
    file,ok:=Task_File.file_open(path); if ok Task_File.file_close(*file); return ok;
}
task_exec :: (args:[]string,directory:string="")->bool {
    print("[task]"); for args print(" [%]",it); if directory!="" print(" (in %)",directory); print("\n");
    if task_options.dry return true;
    result,_,_,timed_out:=Task_Process.run_command(..args,working_directory=directory);
    if timed_out || result.type!=.EXITED || result.exit_code!=0 {
        print("Task failed; stopping. Result: %, exit code: %\n",result.type,result.exit_code,to_standard_error=true); return false;
    }
    return true;
}
task_core :: ()->bool {
    if task_options.prebuilt {
        for path:string.[tprint("bin/%.exe",task_options.name),"bin/memlab-tests.exe"] if !task_options.dry && !task_exists(path) {
            print("Missing %; build before using --no-build.\n",path,to_standard_error=true);return false;
        }
        return true;
    }
    if task_options.portable {
        if task_options.dry || task_exists(tprint("bin/%.exe",task_options.name)) return true;
        print("Missing bin/%.exe; extract the whole kit.\n",task_options.name,to_standard_error=true); return false;
    }
    if task_options.dry { print("[task] build bin/%.exe and Jai task runner\n",task_options.name); return true; }
    return task_options.compile(task_options.name);
}
task_subbuild :: (directory:string,source:string="build.jai")->bool {
    if task_options.portable && task_options.dry { print("[task] require prebuilt target from %\n",directory); return true; }
    if task_options.portable { print("This build requires the source checkout and jaic.\n",to_standard_error=true); return false; }
    return task_exec(string.["jaic",source,"-D","warnings"],directory);
}
task_lua :: ()->bool {
    if task_exists("bin/lua53.dll") return true;
    if task_options.portable || task_options.prebuilt {
        if task_options.dry { print("[task] require packaged bin/lua53.dll\n"); return true; }
        print("Missing bin/lua53.dll; extract the whole kit.\n",to_standard_error=true); return false;
    }
    return tools_lua();
}
task_native :: ()->bool {
    if task_native_prepared return true;
    if task_options.portable || task_options.prebuilt {
        for string.["bin/aa-target.exe","bin/aa-fixture.dll"] if !task_options.dry && !task_exists(it) {
            print("Missing %; extract the whole kit.\n",it,to_standard_error=true); return false;
        }
    } else {
        if !task_subbuild("tests","aa-build.jai") || !task_exec(string.["jaic","tools/build_c.jai","-","dll"]) return false;
    }
    task_native_prepared=true; return true;
}
task_souls :: ()->bool {
    if task_souls_prepared return true;
    if task_options.portable || task_options.prebuilt {
        for path:string.["standalone-souls/bin/cinder-hollow.exe","standalone-souls/bin/eldenring.exe"] if !task_options.dry && !task_exists(path) {
            print("Missing %; build the standalone game first.\n",path,to_standard_error=true);return false;
        }
    } else if !task_subbuild("standalone-souls") return false;
    task_souls_prepared=true; return true;
}
task_test :: (name:string)->bool {
    executable:=tprint("bin/%.exe",task_options.name);
    if name=="image" return task_exec(string.[executable,"--native-image-test"]);
    if name=="dialogs" return task_exec(string.[executable,"--dialog-test"]);
    if name=="smoke" return task_exec(string.[executable,"--gui-test"]);
    if name=="safe" {
        for string.["tasks","image","dialogs","lua-expansion","utilities","scans","files","codec","gui","forms","gaps","contract-readonly","full-table"] if !task_test(it) return false;
        return true;
    }
    for TASK_TESTS if it.name==name {
        if (name=="scans" || name=="full-table" || name=="forms" || name=="gaps" || name=="item-give" || name=="contract-readonly") && !task_souls() return false;
        if !task_options.prebuilt && (name=="games" || name=="integration") && !task_subbuild("games") return false;
        if !task_options.prebuilt && name=="integration" && !task_subbuild("tests","aa-build.jai") return false;
        if name=="assembler" && !task_native() return false;
        return task_exec(string.["bin/memlab-tests.exe",name,executable]);
    }
    return false;
}
task_help :: () {
    print(#string HELP
MemLab: jaic build.jai - COMMAND [OPTION]
Portable kit: bin/memlab-tasks.exe COMMAND [OPTION]

  build             Build MemLab and the Jai runner (default).
  gui | cli [TOKEN] Build and open MemLab, optionally attached to a session.
  inject            Build prerequisites; native-call, AA/DLL and strict ItemGib tests.
  test [GROUP]      Default: safe (never injection). Named groups below.
  games | souls     Build standalone games, or Cinder Hollow.
  target | dll | lua  Build the native target, test DLL, or Lua 5.3 runtime.
  report            Refresh the original table's Lua API dependency report.
  package           Build and package the other-computer injection test kit.
  help              Show this list.

Options: name=memlab (output basename), --dry-run (execute nothing).
Tests/package: --no-build (use the current inspector, Jai harness and prerequisites).
Test groups: safe, tasks, image, dialogs, lua-expansion, smoke, utilities, scans, files, codec, gui,
             forms, gaps, contract-readonly, full-table, games, integration, assembler, item-give.
LIVE injection: inject, test assembler, test item-give. Never included in test safe.
All task orchestration and tests are Jai. C fixtures are built with BuildCpp.
Portable kits include the compiled Jai test harness; source builds need the checkout.
HELP);
}
task_main :: (args:[]string,compile:Task_Compile)->s32 {
    task_options=.{compile=compile}; task_options.portable=!task_exists("build.jai");
    task_native_prepared=false;
    task_souls_prepared=false;
    positional:[..]string; defer array_free(positional);
    for args {
        if it=="--dry-run" { task_options.dry=true; continue; }
        if it=="--no-build" { task_options.prebuilt=true;continue; }
        if it.count>=5 && string.{count=5,data=it.data}=="name=" {
            name:=string.{count=it.count-5,data=it.data+5};
            if name.count==0 || name.count>64 return 2;
            for character:name if !((character>=65 && character<=90)||(character>=97 && character<=122)||(character>=48 && character<=57)||character==45||character==95) return 2;
            task_options.name=name; continue;
        }
        array_add(*positional,it);
    }
    command:=ifx positional.count==0 then "build" else positional[0];
    if command=="help" || command=="--help" { task_help(); return 0; }
    if task_options.prebuilt && command!="test" && command!="package" { print("--no-build is only supported for test/package.\n",to_standard_error=true);return 2; }
    if positional.count>2 || (positional.count==2 && command!="test" && command!="cli") { task_help(); return 2; }
    group:=ifx positional.count==2 then positional[1] else "safe";
    known:=command=="build"||command=="gui"||command=="cli"||command=="inject"||command=="test"||command=="games"||command=="souls"||command=="target"||command=="dll"||command=="lua"||command=="report"||command=="package";
    if command=="test" {
        valid:=group=="safe"||group=="image"||group=="dialogs"||group=="smoke";
        for TASK_TESTS if it.name==group valid=true;
        known=valid;
    }
    if !known { print("Unknown command or test group.\n",to_standard_error=true); task_help(); return 2; }
    success:=true;
    if command=="games" success=task_subbuild("games");
    else if command=="souls" success=task_subbuild("standalone-souls");
    else if command=="target" success=task_subbuild("tests","aa-build.jai");
    else if command=="dll" success=task_exec(string.["jaic","tools/build_c.jai","-","dll"]);
    else if command=="lua" success=tools_lua();
    else {
        success=task_core();
        if success && (command=="inject"||command=="package"||command=="report"||command=="test") success=task_lua();
        if success && (command=="inject"||command=="package") success=task_native();
        if success && command=="package" success=task_souls();
        if success {
            executable:=tprint("bin/%.exe",task_options.name);
            if command=="gui" success=task_exec(string.[executable,"--gui"]);
            else if command=="cli" {
                if positional.count==2 success=task_exec(string.[executable,positional[1]]);
                else success=task_exec(string.[executable]);
            }
            else if command=="test" success=task_test(group);
            else if command=="inject" {
                print("LIVE injection tests: owned AA target and fresh Cinder Hollow only.\n");
                success=task_exec(string.["bin/memlab-tests.exe","native-calls",executable]);
                if success success=task_test("assembler");
                if success success=task_test("item-give");
            } else if command=="report" success=task_exec(string.["bin/memlab-tests.exe","report",executable]);
            else if command=="package" success=tools_package();
        }
    }
    return ifx success then cast(s32)0 else cast(s32)1;
}
