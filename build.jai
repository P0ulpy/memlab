#import "Compiler";
#load "tools/tasks_main.jai";

#run {
    set_build_options_dc(.{output_executable_name="memlab-tasks",output_path="bin"});
    assert(set_working_directory(#filepath));
    arguments:[..]string;
    for get_toplevel_command_line() {
        if it=="--dry-run" || it=="help" || it=="--help" set_build_options_dc(.{do_output=false});
        if it=="--skip-runner" { build_runner=false; set_build_options_dc(.{do_output=false}); continue; }
        array_add(*arguments,it);
    }
    // The `- command` form executes at compile time. With +AutoRun the plugin
    // runs the emitted runner's main and forwards its own arguments there.
    compile_time_invocation=arguments.count>0;
    code:s32;
    if arguments.count>0 code=task_main(arguments,compile_memlab);
    else if !compile_memlab("memlab") code=1;
    if code!=0 exit(code);
}
build_runner:=true;
compile_time_invocation:bool;
compile_memlab :: (name:string)->bool {
    if !build_executable(name,"src/main.jai") return false;
    if !build_executable("memlab-tests","tests/main.jai") return false;
    // Compile-time tasks may package/use the runner before this root
    // workspace emits its own executable. Materialize it first in that case.
    if build_runner && compile_time_invocation && !build_executable("memlab-tasks","tools/tasks_main.jai") return false;
    return true;
}
build_executable :: (name: string, source: string)->bool {
    workspace := compiler_create_workspace(name);
    options := get_build_options(workspace);
    options.output_executable_name = name;
    options.output_path = "bin";
    set_build_options(options, workspace);

    compiler_begin_intercept(workspace);
    add_build_file(source, workspace);
    success:=false;
    while true {
        message:=compiler_wait_for_message();
        if message.kind==.COMPLETE { success=(cast(*Message_Complete)message).error_code==.NONE; break; }
    }
    compiler_end_intercept(workspace);
    return success;
}

