// Redirected input is UTF-8. ReadConsoleW avoids relying on the code page
// selected by a particular terminal for an interactive session.
Line_Input :: struct {
    handle: W.HANDLE;
    interactive: bool;
    raw: [4096] u8;
    wide: [2048] u16;
    cursor: int;
    count: int;
}

Line_Result :: enum { LINE; END; TOO_LONG; READ_ERROR; }

open_input :: () -> (input: Line_Input) {
    input.handle = W.GetStdHandle(W.STD_INPUT_HANDLE);
    mode: u32;
    input.interactive = W.GetConsoleMode(input.handle, *mode) != 0;
    return input;
}

read_input_line :: (input: *Line_Input) -> string, Line_Result {
    raw_line: [4096] u8;
    wide_line: [4096] u16;
    length := 0;
    too_long := false;
    while true {
        if input.cursor == input.count {
            input.cursor = 0;
            count: u32;
            if input.interactive {
                if ReadConsoleW(input.handle, input.wide.data, input.wide.count, *count, null) == 0 return "", .READ_ERROR;
            } else {
                if W.ReadFile(input.handle, input.raw.data, input.raw.count, *count) == 0 {
                    if W.GetLastError() != W.ERROR_BROKEN_PIPE return "", .READ_ERROR;
                }
            }
            input.count = cast(int) count;
            if count == 0 {
                if length == 0 return "", .END;
                break;
            }
        }

        start := input.cursor;
        if input.interactive {
            while input.cursor < input.count && input.wide[input.cursor] != #char "\n" input.cursor += 1;
        } else {
            while input.cursor < input.count && input.raw[input.cursor] != #char "\n" input.cursor += 1;
        }
        width := input.cursor - start;
        if width > raw_line.count - length too_long = true;
        if !too_long {
            if input.interactive {
                for 0..width-1 wide_line[length + it] = input.wide[start + it];
            } else {
                for 0..width-1 raw_line[length + it] = input.raw[start + it];
            }
            length += width;
        }
        if input.cursor < input.count {
            input.cursor += 1;
            break;
        }
    }
    if too_long return "", .TOO_LONG;
    line: string;
    if input.interactive {
        ok: bool;
        line, ok = wide_to_utf8(wide_line.data, length);
        if !ok return "", .READ_ERROR;
    } else {
        line = copy_temporary_string(.{count = length, data = raw_line.data});
    }
    if line.count != 0 && line[line.count - 1] == #char "\r" line.count -= 1;
    return line, .LINE;
}

wide_to_utf8 :: (text: *u16, length: int) -> string, bool {
    if length == 0 return "", true;
    bytes := W.WideCharToMultiByte(W.CP_UTF8, 0, text, cast(s32) length, null, 0, null, null);
    if bytes == 0 return "", false;
    output := talloc_string(bytes);
    result := W.WideCharToMultiByte(W.CP_UTF8, 0, text, cast(s32) length, output.data, bytes, null, null);
    return output, result == bytes;
}

trim_space :: (text: string) -> string {
    return S.trim(text, " \t\r\n");
}

slice :: S.slice;

word :: (line: *string) -> string {
    line.* = trim_space(line.*);
    cursor := 0;
    while cursor < line.count && line.*[cursor] != #char " " && line.*[cursor] != #char "\t" cursor += 1;
    text := slice(line.*, 0, cursor);
    line.* = trim_space(slice(line.*, cursor, line.count - cursor));
    return text;
}

unquote :: (text: string) -> string {
    if text.count >= 2 && text[0] == #char "\"" && text[text.count - 1] == #char "\"" {
        return slice(text, 1, text.count - 2);
    }
    return text;
}

literal_text :: (text: string) -> string {
    builder: String_Builder;
    valid_utf8 := text.count == 0 || W.MultiByteToWideChar(W.CP_UTF8, 8, text.data, cast(s32) text.count, null, 0) > 0;
    for text {
        if it < 32 || it == 127 || (!valid_utf8 && it >= 128) {
            print(*builder, "\\x%", formatInt(it, 16, 2));
        } else {
            append(*builder, it);
        }
    }
    return builder_to_string(*builder,, temp);
}

literal_script :: (text: string) -> string {
    builder: String_Builder;
    for text {
        if it == #char "\\" append(*builder, "\\\\");
        else if it == #char "\n" append(*builder, "\\n");
        else if it == #char "\r" append(*builder, "\\r");
        else if it == #char "\t" append(*builder, "\\t");
        else if it < 32 || it == 127 print(*builder, "\\x%", formatInt(it, 16, 2));
        else append(*builder, it);
    }
    return builder_to_string(*builder,, temp);
}

#scope_file
#import "Basic";
S :: #import "String";
W :: #import "Windows";
kernel32 :: #system_library "kernel32";
ReadConsoleW :: (input: W.HANDLE, buffer: *u16, count: u32, read: *u32, control: *void) -> s32 #foreign kernel32;
