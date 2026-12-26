aa_register :: (source:string)->int,int,bool {
    text:=aa_lower(trim_space(source));
    names64:=string.["rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi","r8","r9","r10","r11","r12","r13","r14","r15"];
    names32:=string.["eax","ecx","edx","ebx","esp","ebp","esi","edi","r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"];
    for names64 if text==it return it_index,8,true;
    for names32 if text==it return it_index,4,true;
    return 0,0,false;
}

aa_xmm :: (source:string)->int,bool {
    text:=aa_lower(trim_space(source));
    if text.count<4 || slice(text,0,3)!="xmm" return 0,false;
    index,ok:=parse_unsigned(slice(text,3,text.count-3));
    return cast(int)index,ok && index<16;
}

aa_memory_operand :: (source:string)->int,s64,int,bool {
    text:=aa_lower(trim_space(source)); width:=0;
    for prefix:string.["dword ptr","qword ptr","byte ptr","word ptr","dword","qword","byte","word"] {
        if text.count>prefix.count && slice(text,0,prefix.count)==prefix {
            width=ifx prefix[0]==98 then 1 else ifx prefix[0]==119 then 2 else ifx prefix[0]==100 then 4 else 8;
            text=trim_space(slice(text,prefix.count,text.count-prefix.count)); break;
        }
    }
    if text.count<3 || text[0]!=91 || text[text.count-1]!=93 return 0,0,0,false;
    body:=trim_space(slice(text,1,text.count-2)); split:=0;
    while split<body.count && body[split]!=43 && body[split]!=45 split+=1;
    register,bits,ok:=aa_register(slice(body,0,split));
    if !ok || bits!=8 return 0,0,0,false;
    displacement:s64;
    if split<body.count {
        number,valid:=aa_number(slice(body,split+1,body.count-split-1));
        if !valid || number>0x80000000 return 0,0,0,false;
        displacement=cast(s64)number;
        if body[split]==45 displacement= -displacement;
        if displacement>0x7fffffff return 0,0,0,false;
    }
    return register,displacement,width,true;
}

aa_emit_rex :: (output:*Value_Buffer,width:int,reg:int,base:int)->int {
    value:u8=0x40;
    if width==8 value|=8;
    if reg>=8 value|=4;
    if base>=8 value|=1;
    if value==0x40 return 0;
    output.bytes[0]=value;
    return 1;
}

aa_symbol_memory :: (engine:*AA_Engine,session:*AA_Session,region:*Region,source:string,pass:int)->u64,int,bool {
    text:=trim_space(source); lower:=aa_lower(text); width:=0;
    for prefix:string.["dword ptr","qword ptr","byte ptr","word ptr","dword","qword","byte","word"] {
        if lower.count>prefix.count && slice(lower,0,prefix.count)==prefix {
            width=ifx prefix[0]==98 then 1 else ifx prefix[0]==119 then 2 else ifx prefix[0]==100 then 4 else 8;
            text=trim_space(slice(text,prefix.count,text.count-prefix.count)); break;
        }
    }
    if text.count<3 || text[0]!=91 || text[text.count-1]!=93 return 0,0,false;
    value,ok:=aa_address(engine,session,region,slice(text,1,text.count-2));
    return value,width,ok || pass==0;
}

aa_emit_rip :: (output:*Value_Buffer,at:int,opcode:u8,reg:int,target:u64,pc:u64,pass:int,tail:int=0)->int,string {
    length:=at+6+tail;
    if target>0x7fffffffffffffff return 0,"RIP target is outside user address space";
    delta:=cast,no_check(s64)target-cast(s64)pc-length;
    if pass==1 && (delta< -2147483648 || delta>2147483647) return 0,"RIP-relative memory operand is beyond 2 GiB; allocate near its target";
    output.bytes[at]=opcode; output.bytes[at+1]=cast(u8)(5|((reg&7)<<3));
    write_le(output.bytes.data+at+2,4,cast,no_check(u64)delta&0xffffffff);
    return at+6,"";
}

aa_emit_memory :: (output:*Value_Buffer,start:int,opcode:u8,reg:int,base:int,displacement:s64)->int {
    at:=start;
    output.bytes[at]=opcode; at+=1;
    output.bytes[at]=cast(u8)(0x80|((reg&7)<<3)|(base&7)); at+=1;
    if (base&7)==4 { output.bytes[at]=0x24; at+=1; }
    write_le(output.bytes.data+at,4,cast,no_check(u64)displacement&0xffffffff);
    return at+4;
}

aa_encode_instruction :: (engine:*AA_Engine,session:*AA_Session,region:*Region,line:string,pc:u64,pass:int,output:*Value_Buffer)->int,string {
    rest:=line; instruction:=aa_lower(word(*rest));
    if instruction=="cdqe" {
        if trim_space(rest)!="" return 0,"cdqe takes no operands";
        output.bytes[0]=0x48; output.bytes[1]=0x98; return 2,"";
    }
    comma:=0; while comma<rest.count && rest[comma]!=44 comma+=1;
    left:=trim_space(slice(rest,0,comma));
    right:=ifx comma<rest.count then trim_space(slice(rest,comma+1,rest.count-comma-1)) else "";
    dest,width,is_reg:=aa_register(left);
    source,source_width,source_reg:=aa_register(right);
    if instruction=="not" || instruction=="neg" {
        if !is_reg || right!="" return 0,"not/neg requires one 32/64-bit register";
        at:=aa_emit_rex(output,width,0,dest);output.bytes[at]=0xf7;
        output.bytes[at+1]=cast(u8)(0xc0|((ifx instruction=="not" then 2 else 3)<<3)|(dest&7));return at+2,"";
    }
    for group:int.[0,1,4,4,5,7] {
        names:=string.["rol","ror","shl","sal","shr","sar"];
        if instruction!=names[it_index] continue;
        if !is_reg return 0,"shift/rotate requires a register destination";
        cl:=aa_lower(right)=="cl";value:u64;
        if !cl { ok:bool;value,ok=aa_number(right);if !ok || value>255 return 0,"shift count must be CL or imm8"; }
        at:=aa_emit_rex(output,width,0,dest);output.bytes[at]=ifx cl then cast(u8)0xd3 else cast(u8)0xc1;
        output.bytes[at+1]=cast(u8)(0xc0|(group<<3)|(dest&7));
        if cl return at+2,"";
        output.bytes[at+2]=cast(u8)value;return at+3,"";
    }
    if instruction=="imul" && is_reg && source_reg {
        if width!=source_width return 0,"imul register widths differ";
        at:=aa_emit_rex(output,width,dest,source);output.bytes[at]=0x0f;output.bytes[at+1]=0xaf;
        output.bytes[at+2]=cast(u8)(0xc0|((dest&7)<<3)|(source&7));return at+3,"";
    }
    if instruction=="movsxd" && is_reg && width==8 && source_reg && source_width==4 {
        at:=aa_emit_rex(output,8,dest,source);output.bytes[at]=0x63;
        output.bytes[at+1]=cast(u8)(0xc0|((dest&7)<<3)|(source&7));return at+2,"";
    }
    if (instruction=="movzx" || instruction=="movsx") && is_reg {
        base,displacement,storage,mem:=aa_memory_operand(right);
        target:u64;symbolic:bool;
        if !mem target,storage,symbolic=aa_symbol_memory(engine,session,region,right,pass);
        if (!mem && !symbolic) || (storage!=1 && storage!=2) return 0,"movzx/movsx requires an explicit byte/word memory operand";
        at:=aa_emit_rex(output,width,dest,ifx mem then base else 0);output.bytes[at]=0x0f;
        opcode:u8=ifx instruction=="movzx" then cast(u8)0xb6 else cast(u8)0xbe;if storage==2 opcode+=1;
        if mem return aa_emit_memory(output,at+1,opcode,dest,base,displacement),"";
        return aa_emit_rip(output,at+1,opcode,dest,target,pc,pass);
    }
    scalar:=string.["movss","movsd","addss","addsd","mulss","mulsd","subss","subsd","divss","divsd","minss","minsd","maxss","maxsd","sqrtss","sqrtsd"];
    scalar_op:=u8.[0x10,0x10,0x58,0x58,0x59,0x59,0x5c,0x5c,0x5e,0x5e,0x5d,0x5d,0x5f,0x5f,0x51,0x51];
    for scalar if instruction==it {
        op:=it_index;
        dx,dest_xmm:=aa_xmm(left); sx,source_xmm:=aa_xmm(right);
        base,displacement,memory_width,right_memory:=aa_memory_operand(right);
        store:=false;
        symbolic_target:u64; symbolic_width:int; symbolic:=false;
        if !dest_xmm {
            if op>1 || !source_xmm return 0,"scalar SSE destination must be XMM or a movss/movsd memory store";
            valid:bool; base,displacement,memory_width,valid=aa_memory_operand(left);
            if !valid {
                symbolic_target,symbolic_width,symbolic=aa_symbol_memory(engine,session,region,left,pass);
                if !symbolic return 0,"unsupported scalar SSE memory operand";
                base=0;
            }
            dx=sx; store=true;
        }
        if !dest_xmm && !store return 0,"invalid SSE destination";
        if dest_xmm && !source_xmm && !right_memory {
            symbolic_target,symbolic_width,symbolic=aa_symbol_memory(engine,session,region,right,pass);
            if !symbolic return 0,"scalar SSE source must be XMM or a memory expression";
            base=0;
        }
        storage:=ifx symbolic then symbolic_width else memory_width;
        if (store || !source_xmm) && storage!=0 && storage!=(ifx op%2==0 then 4 else 8) return 0,"scalar SSE memory width does not match instruction";
        rex_buffer:Value_Buffer;
        rex_base:=ifx dest_xmm && source_xmm then sx else base;
        rex_count:=aa_emit_rex(*rex_buffer,4,dx,rex_base);
        output.bytes[0]=ifx op%2==0 then 0xf3 else 0xf2;
        at:=1;
        if rex_count!=0 { output.bytes[at]=rex_buffer.bytes[0]; at+=1; }
        output.bytes[at]=0x0f; at+=1;
        opcode:=ifx store then cast(u8)0x11 else scalar_op[op];
        if dest_xmm && source_xmm {
            output.bytes[at]=opcode;
            output.bytes[at+1]=cast(u8)(0xc0|((dx&7)<<3)|(sx&7)); return at+2,"";
        }
        if symbolic return aa_emit_rip(output,at,opcode,dx,symbolic_target,pc,pass);
        return aa_emit_memory(output,at,opcode,dx,base,displacement),"";
    }
    if (instruction=="push" || instruction=="pop") && is_reg && width==8 && right=="" {
        at:=aa_emit_rex(output,4,0,dest);
        output.bytes[at]=cast(u8)((ifx instruction=="push" then 0x50 else 0x58)+(dest&7));
        return at+1,"";
    }
    if instruction=="inc" || instruction=="dec" {
        if !is_reg || right!="" return 0,"inc/dec requires a 32/64-bit register";
        at:=aa_emit_rex(output,width,0,dest); output.bytes[at]=0xff;
        output.bytes[at+1]=cast(u8)(0xc0|(ifx instruction=="dec" then 8 else 0)|(dest&7));
        return at+2,"";
    }
    conditions:=string.["jo","jno","jb","jae","je","jne","jbe","ja","js","jns","jp","jnp","jl","jge","jle","jg"];
    branch:=instruction;
    if branch=="jz" branch="je";
    if branch=="jnz" branch="jne";
    for conditions if branch==it {
        target,ok:=aa_address(engine,session,region,rest);
        if target>0x7fffffffffffffff return 0,"conditional branch target is outside user address space";
        delta:=cast,no_check(s64)target-cast(s64)pc-6;
        if pass==1 && (!ok || delta< -2147483648 || delta>2147483647) return 0,"unresolved conditional branch or rel32 overflow";
        output.bytes[0]=0x0f; output.bytes[1]=cast(u8)(0x80+it_index);
        write_le(output.bytes.data+2,4,cast,no_check(u64)delta&0xffffffff);
        return 6,"";
    }
    if instruction=="lea" {
        if !is_reg || width!=8 return 0,"lea requires a 64-bit destination register";
        base,displacement,_,ok:=aa_memory_operand(right);
        if ok {
            at:=aa_emit_rex(output,8,dest,base);
            return aa_emit_memory(output,at,0x8d,dest,base,displacement),"";
        }
        target,_,symbolic:=aa_symbol_memory(engine,session,region,right,pass);
        if !symbolic return 0,"invalid lea memory expression";
        at:=aa_emit_rex(output,8,dest,0);
        return aa_emit_rip(output,at,0x8d,dest,target,pc,pass);
    }
    if instruction=="mov" {
        if is_reg && source_reg {
            if width!=source_width return 0,"mov register widths differ";
            at:=aa_emit_rex(output,width,source,dest); output.bytes[at]=0x89;
            output.bytes[at+1]=cast(u8)(0xc0|((source&7)<<3)|(dest&7)); return at+2,"";
        }
        mem,displacement,mem_width,left_memory:=aa_memory_operand(left);
        if left_memory {
            if source_reg {
                if mem_width!=0 && mem_width!=source_width return 0,"mov memory/register widths differ";
                at:=aa_emit_rex(output,source_width,source,mem);
                return aa_emit_memory(output,at,0x89,source,mem,displacement),"";
            }
            if mem_width==0 mem_width=4;
            value,ok:=aa_address(engine,session,region,right);
            if pass==1 && !ok return 0,"unresolved memory immediate";
            if (mem_width==1 && value>0xff) || (mem_width==2 && value>0xffff) return 0,"memory immediate exceeds byte/word width";
            if value>0x7fffffff && mem_width==8 return 0,"qword memory immediate must fit signed imm32";
            if value>0xffffffff return 0,"memory immediate exceeds 32 bits";
            prefix:=cast(int)(mem_width==2); if prefix!=0 output.bytes[0]=0x66;
            rex:Value_Buffer; rex_count:=aa_emit_rex(*rex,mem_width,0,mem);
            if rex_count!=0 output.bytes[prefix]=rex.bytes[0];
            at:=aa_emit_memory(output,prefix+rex_count,ifx mem_width==1 then cast(u8)0xc6 else cast(u8)0xc7,0,mem,displacement);
            immediate_width:=min(mem_width,4);write_le(output.bytes.data+at,immediate_width,value); return at+immediate_width,"";
        }
        right_memory:bool; mem,displacement,mem_width,right_memory=aa_memory_operand(right);
        if is_reg && right_memory {
            if mem_width!=0 && mem_width!=width return 0,"mov register/memory widths differ";
            at:=aa_emit_rex(output,width,dest,mem);
            return aa_emit_memory(output,at,0x8b,dest,mem,displacement),"";
        }
        if !is_reg {
            target,storage_width,symbolic:=aa_symbol_memory(engine,session,region,left,pass);
            if !symbolic return 0,"unsupported mov destination";
            if source_reg {
                if storage_width!=0 && storage_width!=source_width return 0,"symbol memory/register widths differ";
                at:=aa_emit_rex(output,source_width,source,0);
                return aa_emit_rip(output,at,0x89,source,target,pc,pass);
            }
            if storage_width==0 storage_width=4;
            immediate,ok:=aa_address(engine,session,region,right);
            if (!ok && pass==1) || immediate>0xffffffff || (storage_width==8 && immediate>0x7fffffff) return 0,"invalid memory immediate";
            if (storage_width==1 && immediate>0xff) || (storage_width==2 && immediate>0xffff) return 0,"memory immediate exceeds byte/word width";
            at:=aa_emit_rex(output,storage_width,0,0);
            if storage_width==2 { output.bytes[0]=0x66;at=1; }
            immediate_width:=min(storage_width,4);
            count,issue:=aa_emit_rip(output,at,ifx storage_width==1 then cast(u8)0xc6 else cast(u8)0xc7,0,target,pc,pass,immediate_width);
            if issue!="" return 0,issue;
            write_le(output.bytes.data+count,immediate_width,immediate); return count+immediate_width,"";
        }
        if right.count>0 && right[right.count-1]==93 {
            target,storage_width,symbolic:=aa_symbol_memory(engine,session,region,right,pass);
            if !symbolic || (storage_width!=0 && storage_width!=width) return 0,"invalid symbolic memory operand";
            at:=aa_emit_rex(output,width,dest,0);
            return aa_emit_rip(output,at,0x8b,dest,target,pc,pass);
        }
        value,ok:=aa_address(engine,session,region,right);
        if pass==1 && !ok return 0,"unresolved mov immediate";
        if width==4 && value>0xffffffff return 0,"mov immediate exceeds register width";
        at:=aa_emit_rex(output,width,0,dest);
        output.bytes[at]=cast(u8)(0xb8+(dest&7)); write_le(output.bytes.data+at+1,width,value);
        return at+1+width,"";
    }
    operations:=string.["add","or","and","sub","xor","cmp","test"];
    opcodes:=u8.[0x01,0x09,0x21,0x29,0x31,0x39,0x85];
    groups:=int.[0,1,4,5,6,7,0];
    for operations if instruction==it {
        op:=it_index;
        if !is_reg return 0,"arithmetic destination must be a register";
        if source_reg {
            if width!=source_width return 0,"arithmetic register widths differ";
            at:=aa_emit_rex(output,width,source,dest); output.bytes[at]=opcodes[op];
            output.bytes[at+1]=cast(u8)(0xc0|((source&7)<<3)|(dest&7)); return at+2,"";
        }
        value,ok:=aa_address(engine,session,region,right);
        if pass==1 && !ok return 0,"unresolved arithmetic immediate";
        if value>0xffffffff || (width==8 && value>0x7fffffff) return 0,"immediate does not fit the encoded arithmetic width";
        at:=aa_emit_rex(output,width,0,dest); output.bytes[at]=ifx instruction=="test" then 0xf7 else 0x81;
        output.bytes[at+1]=cast(u8)(0xc0|(groups[op]<<3)|(dest&7));
        write_le(output.bytes.data+at+2,4,value); return at+6,"";
    }
    return 0,tprint("unsupported instruction or operand form: %",instruction);
}
