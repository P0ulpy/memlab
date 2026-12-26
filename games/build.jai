#import "Compiler";
#import "Basic";

#run {
    set_build_options_dc(.{do_output = false});
    build_executable("memlab-demo", "src/demo.jai");
    build_executable("memlab-rover", "src/rover.jai");
    build_executable("memlab-workshop", "src/workshop.jai");
    games := string.["orbit-salvage", "alpine-slalom", "foundry-siege", "tide-survey",
                      "canopy-courier", "prism-lab", "metro-switch", "glider-ring-run",
                      "relay-defense", "crater-rally"];
    for games build_executable(it, "src/game.jai", it_index);
}

build_executable :: (name: string, source: string, game_index := -1) {
    workspace := compiler_create_workspace(name);
    options := get_build_options(workspace);
    options.output_executable_name = name;
    options.output_path = "bin";
    set_build_options(options, workspace);

    compiler_begin_intercept(workspace);
    if game_index >= 0 add_build_string(tprint("GAME_INDEX :: %;", game_index), workspace);
    add_build_file(source, workspace);
    while compiler_wait_for_message().kind != .COMPLETE {}
    compiler_end_intercept(workspace);
}
