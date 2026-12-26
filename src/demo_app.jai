// Explicit test publisher. All changing state is in its exported data block.
#import "Basic";
#load "console.jai";
#load "region.jai";
#load "value.jai";

HEALTH :: 0x00;
GOLD :: 0x04;
SPEED :: 0x08;
TEMPERATURE :: 0x10;
TITLE :: 0x20;
POINTER :: 0x40;
INDIRECT :: 0x50;
MARKER :: 0x60;

main :: () {
    region: Region;
    token, ok := region_publish(*region);
    if !ok {
        print("Error: could not publish the demo region.\n", to_standard_error = true);
        exit(1);
    }
    defer free(token);
    defer region_close(*region);
    if !update_demo(*region, "reset") {
        print("Error: could not initialize the demo region.\n", to_standard_error = true);
        exit(1);
    }

    print("Session: %\n", token);
    print("Commands: show, tick, relocate, reset, quit\n");
    input := open_input();
    while true {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        if input.interactive print("demo> ");
        line, status := read_input_line(*input);
        if status == .END break;
        if status != .LINE {
            print("Error: could not read command.\n");
            if status == .READ_ERROR break;
            continue;
        }
        command := trim_space(line);
        if command == "" continue;
        if command == "quit" break;
        if command != "show" && command != "tick" && command != "relocate" && command != "reset" {
            print("Commands: show, tick, relocate, reset, quit\n");
            continue;
        }
        if !update_demo(*region, command) {
            print("Error: demo region unavailable.\n");
            break;
        }
        snapshot: Region_Snapshot;
        if !region_snapshot(*region, *snapshot) {
            print("Error: demo region unavailable.\n");
            break;
        }
        print_demo(*snapshot);
    }
}

update_demo :: (region: *Region, command: string) -> bool {
    if !region_begin(region) return false;
    defer region_end(region);
    bytes := region.view.bytes.data;
    if command == {
    case "reset";
        blank: [REGION_SIZE] u8;
        region.view.bytes = blank;
        write_le(bytes + HEALTH, 4, 100);
        write_le(bytes + GOLD, 4, 25);
        speed: float32 = 1.5;
        write_le(bytes + SPEED, 4, (cast(*u32) *speed).*);
        temperature: float64 = -3.25;
        write_le(bytes + TEMPERATURE, 8, (cast(*u64) *temperature).*);
        title :: "Training Lab";
        label := title;
        #if DEMO_PROFILE == "rover" {
            label = "Survey Rover";
            write_le(bytes + HEALTH, 4, 80);
            write_le(bytes + GOLD, 4, 12);
            write_le(bytes + MARKER, 4, 5);
        }
        #if DEMO_PROFILE == "workshop" {
            label = "Parts Workshop";
            write_le(bytes + HEALTH, 4, 160);
            write_le(bytes + GOLD, 4, 40);
            write_le(bytes + TEMPERATURE, 8, 0x4046800000000000);
        }
        for label bytes[TITLE + it_index] = it;
        write_le(bytes + POINTER, 8, REGION_BASE + INDIRECT);
        write_le(bytes + INDIRECT, 8, REGION_BASE + HEALTH);
        write_le(bytes + MARKER, 4, 0x4ab27fdb);
    case "tick";
        health := read_le(bytes + HEALTH, 4);
        cost: u64 = 7;
        reward: u64 = 3;
        #if DEMO_PROFILE == "rover" { cost = 4; reward = 1; }
        #if DEMO_PROFILE == "workshop" { cost = 12; reward = 8; }
        if health >= cost health -= cost;
        else health = 0;
        write_le(bytes + HEALTH, 4, health);
        gold := read_le(bytes + GOLD, 4);
        write_le(bytes + GOLD, 4, (gold + reward) & 0xffffffff);
    case "relocate";
        address := read_le(bytes + INDIRECT, 8);
        if address == REGION_BASE + GOLD address = REGION_BASE + HEALTH;
        else address = REGION_BASE + GOLD;
        write_le(bytes + INDIRECT, 8, address);
    }
    return true;
}

print_demo :: (snapshot: *Region_Snapshot) {
    bytes := snapshot.bytes.data;
    #if DEMO_PROFILE != "training" {
        left := ifx DEMO_PROFILE == "rover" then "battery" else "stock";
        right := ifx DEMO_PROFILE == "rover" then "samples" else "parts";
        print("%=%  %=%  rate=%  temperature=%  title=%  indirect=%\n",
              left, read_le(bytes + HEALTH, 4), right, read_le(bytes + GOLD, 4),
              format_value(.{kind = .FLOAT32, width = 4}, bytes + SPEED),
              format_value(.{kind = .FLOAT64, width = 8}, bytes + TEMPERATURE),
              format_value(.{kind = .TEXT, width = 16}, bytes + TITLE),
              show_address(read_le(bytes + INDIRECT, 8)));
        return;
    }
    print("health=% gold=% speed=% temperature=% title=% indirect=%\n",
          read_le(bytes + HEALTH, 4), read_le(bytes + GOLD, 4),
          format_value(.{kind = .FLOAT32, width = 4}, bytes + SPEED),
          format_value(.{kind = .FLOAT64, width = 8}, bytes + TEMPERATURE),
          format_value(.{kind = .TEXT, width = 16}, bytes + TITLE),
          show_address(read_le(bytes + INDIRECT, 8)));
}
