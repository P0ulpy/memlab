#import "Basic";
K :: #system_library "kernel32";
get_pid :: ()->u32 #foreign K "GetCurrentProcessId";
get_input :: (id:s32)->*void #foreign K "GetStdHandle";
read_input :: (handle:*void,buffer:*u8,size:u32,read:*u32,overlapped:*void)->s32 #foreign K "ReadFile";
main :: () {
    memory:[64]u8;
    (cast(*u32)memory.data).*=123;
    (cast(*u64)(memory.data+16)).*=cast(u64)memory.data;
    probe:[20]u8;
    for "MEMLAB_AA_TARGET" probe[it_index]=it;
    value:=cast(*u32)(probe.data+16); value.*=123;
    print("PID % ADDRESS %\n",get_pid(),formatInt(cast(u64)value,16));
    input:=get_input(-10); line:[128]u8; count:=0;
    while true {
        byte:u8; read:u32;
        if read_input(input,*byte,1,*read,null)==0 || read==0 break;
        if byte==13 continue;
        if byte==10 {
            if string.{count=count,data=line.data}=="quit" break;
            if string.{count=count,data=line.data}=="memory" {
                print("MEMORY % % % %\n",get_pid(),formatInt(cast(u64)memory.data,16),formatInt(cast(u64)(memory.data+16),16),formatInt(cast(u64)get_module(null),16)); count=0; continue;
            }
            if string.{count=count,data=line.data}=="change" { (cast(*u32)memory.data).*=12; print("memory=%\n",(cast(*u32)memory.data).*); count=0; continue; }
            if string.{count=count,data=line.data}=="show-memory" { print("memory=%\n",(cast(*u32)memory.data).*); count=0; continue; }
            if string.{count=count,data=line.data}=="functions" {
                print("FUNCTIONS SUM=% MIXED=% TEXT=% ZERO=% SLEEP=% WIDE=% IDENTITY=% SUM16=%\n",formatInt(cast(u64)cast(*void)native_sum,16),formatInt(cast(u64)cast(*void)native_mixed,16),formatInt(cast(u64)cast(*void)native_text,16),formatInt(cast(u64)cast(*void)native_zero,16),formatInt(cast(u64)cast(*void)native_sleep,16),formatInt(cast(u64)cast(*void)native_wide_text,16),formatInt(cast(u64)cast(*void)native_identity,16),formatInt(cast(u64)cast(*void)native_sum16,16));
                count=0; continue;
            }
            print("value=%\n",value.*); count=0;
        } else if count<line.count { line[count]=byte; count+=1; }
    }
}

native_sum :: (a:s64,b:s64,c:s64,d:s64,e:s64,f:s64)->s64 #c_call { return a+b+c+d+e+f; }
native_mixed :: (a:s64,b:float32,c:float64,d:s64,e:s64)->s64 #c_call { return a+cast(s64)(b*4)+cast(s64)(c*8)+d+e; }
native_text :: (text:*u8)->s64 #c_call {
    sum:s64; index:=0;
    while index<4096 && text[index]!=0 { sum+=text[index]; index+=1; }
    return sum;
}
native_zero :: ()->s64 #c_call { return 0; }
native_identity :: (value:s64)->s64 #c_call { return value; }
native_sum16 :: (a:s64,b:s64,c:s64,d:s64,e:s64,f:s64,g:s64,h:s64,i:s64,j:s64,k:s64,l:s64,m:s64,n:s64,o:s64,p:s64)->s64 #c_call { return a+b+c+d+e+f+g+h+i+j+k+l+m+n+o+p; }
native_wide_text :: (text:*u16)->s64 #c_call {
    sum:s64; index:=0;
    while index<4096 && text[index]!=0 { sum+=text[index]; index+=1; }
    return sum;
}
native_sleep :: (ms:u64)->s64 #c_call { target_sleep(cast(u32)ms); return 99; }
target_sleep :: (ms:u32) #foreign K "Sleep";
get_module :: (name:*u16)->*void #foreign K "GetModuleHandleW";
