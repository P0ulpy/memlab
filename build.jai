#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});
    build_executable("memlab", "src/inspector.jai");
    build_executable("memlab-demo", "src/demo.jai");
    build_executable("memlab-rover", "src/rover.jai");
    build_executable("memlab-workshop", "src/workshop.jai");
}

build_executable :: (name: string, source: string) {
    workspace := compiler_create_workspace(name);
    options := get_build_options(workspace);
    options.output_executable_name = name;
    options.output_path = "bin";
    set_build_options(options, workspace);

    compiler_begin_intercept(workspace);
    add_build_file(source, workspace);
    while compiler_wait_for_message().kind != .COMPLETE {}
    compiler_end_intercept(workspace);
}

