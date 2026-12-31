//! Here we list all functions and types from the C API in alphabetical order. Each function has an indicator like this: [-o, +p, x]
//! The first field, o, is how many elements the function pops from the stack.
//! The second field, p, is how many elements the function pushes onto the stack.
//! (Any function always pushes its results after popping its arguments.)
//! A field in the form x|y means the function can push (or pop) x or y elements,
//! depending on the situation; an interrogation mark '?' means that we cannot know
//! how many elements the function pops/pushes by looking only at its arguments.
//! (For instance, they may depend on what is in the stack.)
//! The third field, x, tells whether the function may raise errors: '-' means the function never raises any error;
//! 'm' means the function may raise only out-of-memory errors;
//! 'v' means the function may raise the errors explained in the text;
//! 'e' means the function can run arbitrary Lua code, either directly or through metamethods, and therefore may raise any errors.

const std = @import("std");
const Allocator = std.mem.Allocator;
const assert = std.debug.assert;
const builtin = @import("builtin");

const c = @import("c");
pub const LuaState = c.lua_State;
pub const REGISTRYINDEX: Idx = c.LUA_REGISTRYINDEX;
pub const MULTRET: i32 = c.LUA_MULTRET;
pub const MINSTACK: i32 = c.LUA_MINSTACK;
pub const RIDX_GLOBALS: LuaInteger = c.LUA_RIDX_GLOBALS;
pub const RIDX_MAINTHREAD: LuaInteger = c.LUA_RIDX_MAINTHREAD;
pub const NOREF: Idx = c.LUA_NOREF;
pub const REFNIL: Idx = c.LUA_REFNIL;
pub const SIGNATURE: []const u8 = c.LUA_SIGNATURE;
pub const VERSION_NUM: i32 = c.LUA_VERSION_NUM;
pub const VERSION_RELEASE_NUM: i32 = c.LUA_VERSION_RELEASE_NUM;
pub const N2SBUFFSZ: usize = c.LUA_N2SBUFFSZ;

pub const LuaInteger = i64;
pub const LuaUnsigned = u64;
pub const LuaNumber = f64;
pub const KContext = c.lua_KContext;
pub const Idx = i32;

pub const Error = error{
    NewStateError,
    /// a runtime error.
    Run,
    /// memory allocation error. For such errors, Lua does not call the message handler.
    Mem,
    /// stack overflow while running the message handler due to another stack overflow.
    /// More often than not, this error is the result of some other error while running a message handler.
    /// An error in a message handler will call the handler again, which will generate the error again,
    /// and so on, until this loop exhausts the stack and cause this error.
    Err,
    /// syntax error during precompilation or format error in a binary chunk.
    Syntax,
    /// the thread (coroutine) yields.
    Yield,
    ///  a file-related error; e.g., it cannot open or read the file.
    File,

    Unknown,
};

pub const Open = struct {
    pub const base = c.luaopen_base;
    pub const package = c.luaopen_package;
    pub const coroutine = c.luaopen_coroutine;
    pub const debug = c.luaopen_debug;
    pub const io = c.luaopen_io;
    pub const math = c.luaopen_math;
    pub const os = c.luaopen_os;
    pub const string = c.luaopen_string;
    pub const table = c.luaopen_table;
    pub const utf8 = c.luaopen_utf8;
};

pub const State = struct {
    inner: *LuaState = undefined,
    /// The allocator for which lua will use for all allocations.
    /// Set to null to use malloc.
    gpa: ?Allocator = null,

    /// Initialize a Lua State.
    /// This is an intrusive initiatialisation since it
    /// requires a stable pointer to the gpa if one is set.
    ///
    /// # Example:
    ///
    /// ```zig
    /// var lua: zlua.State = .{ .gpa = gpa };
    /// try lua.new();
    /// ```
    pub fn new(self: *State, seed: u32) Error!void {
        if (self.gpa) |*gpa| {
            if (c.lua_newstate(alloc, gpa, seed)) |state| {
                self.inner = state;
                return;
            }
            return Error.NewStateError;
        } else if (c.luaL_newstate()) |state| {
            self.inner = state;
            return;
        } else return Error.NewStateError;
    }

    /// Close all active to-be-closed variables in the main thread,
    /// release all objects in the given Lua state
    /// (calling the corresponding garbage-collection metamethods, if any),
    /// and frees all dynamic memory used by this state.
    ///
    /// On several platforms, you may not need to call this function,
    /// because all resources are naturally released when the host program ends.
    /// On the other hand, long-running programs that create multiple states,
    /// such as daemons or web servers, will probably need to close states as soon as they are not needed.
    pub fn close(self: *const State) void {
        c.lua_close(self.inner);
    }

    /// Resets a thread, cleaning its call stack and closing all pending to-be-closed variables.
    /// `from` represents the coroutine that is resetting `self` (or null).
    pub fn closeThread(self: *const State, from: ?*const State) Error!void {
        const from_inner = if (from) |f| f.inner else null;
        try checkError(c.lua_closethread(self.inner, from_inner));
    }

    /// Resets a thread without a caller coroutine. Equivalent to `closeThread(null)`.
    pub fn resetThread(self: *const State) Error!void {
        try self.closeThread(null);
    }

    /// Sets a new panic function and returns the old one.
    pub fn atPanic(self: *const State, panicf: ?CFunction) ?CFunction {
        return c.lua_atpanic(self.inner, panicf);
    }

    /// Returns the version number of this Lua core.
    pub fn version(self: *const State) LuaNumber {
        return c.lua_version(self.inner);
    }

    /// Returns a pointer to the raw memory area associated with the given Lua state.
    pub fn getExtraSpace(self: *const State) *anyopaque {
        return c.lua_getextraspace(self.inner).?;
    }

    /// Performs an arithmetic or bitwise operation over the two values (or one, in the case of negations)
    /// at the top of the stack, with the value on the top being the second operand,
    /// pops these values, and pushes the result of the operation.
    /// The function follows the semantics of the corresponding Lua operator (that is, it may call metamethods).
    pub fn arith(self: *const State, op: Op) void {
        c.lua_arith(self.inner, @backingInt(op));
    }

    /// Compares two Lua values according to `op`, following Lua operator semantics (may invoke metamethods).
    pub fn compare(self: *const State, idx1: Idx, idx2: Idx, op: CompareOp) bool {
        return c.lua_compare(self.inner, idx1, idx2, @backingInt(op)) != 0;
    }

    /// Opens all standard Lua libraries into the given state.
    pub fn openLibs(self: *const State) void {
        c.luaL_openlibs(self.inner);
    }

    /// Opens selected standard libraries: libraries in `load` are loaded directly,
    /// and libraries in `preload` are registered in `package.preload`.
    pub fn openSelectedLibs(self: *const State, load_libs: Libs, preload_libs: Libs) void {
        c.luaL_openselectedlibs(self.inner, load_libs.toMask(), preload_libs.toMask());
    }

    pub fn openBase(self: *const State) c_int {
        return Open.base(self.inner);
    }

    pub fn openPackage(self: *const State) c_int {
        return Open.package(self.inner);
    }

    pub fn openCoroutine(self: *const State) c_int {
        return Open.coroutine(self.inner);
    }

    pub fn openDebug(self: *const State) c_int {
        return Open.debug(self.inner);
    }

    pub fn openIo(self: *const State) c_int {
        return Open.io(self.inner);
    }

    pub fn openMath(self: *const State) c_int {
        return Open.math(self.inner);
    }

    pub fn openOs(self: *const State) c_int {
        return Open.os(self.inner);
    }
    pub fn openString(self: *const State) c_int {
        return Open.string(self.inner);
    }

    pub fn openTable(self: *const State) c_int {
        return Open.table(self.inner);
    }

    pub fn openUtf8(self: *const State) c_int {
        return Open.utf8(self.inner);
    }

    /// Creates a new empty table and pushes it onto the stack. It is equivalent to `createTable(0, 0)`
    pub fn newTable(self: *const State) void {
        self.createTable(0, 0);
    }

    pub fn createTable(self: *const State, narr: usize, nrec: usize) void {
        c.lua_createtable(self.inner, @intCast(narr), @intCast(nrec));
    }

    /// Does the equivalent to `t[k] = v`,
    /// where t is the value at the given index and v is the value on the top of the stack.
    /// This function pops the value from the stack. As in Lua,
    /// this function may trigger a metamethod for the "newindex" event (see §2.4).
    pub fn setField(self: *const State, index: Idx, k: [:0]const u8) void {
        c.lua_setfield(self.inner, index, k);
    }

    pub fn setTable(self: *const State, index: Idx) void {
        c.lua_settable(self.inner, index);
    }

    /// Does the equivalent to `t[n] = v`, where `t` is the value at `index` and `v` is the value on top of the stack.
    /// Pops the value from the stack. May trigger the `__newindex` metamethod.
    pub fn setI(self: *const State, index: Idx, n: LuaInteger) void {
        c.lua_seti(self.inner, index, n);
    }

    /// Pushes onto the stack the value `t[k]`, where `t` is the value at `index` and `k` is the value on top of the stack.
    /// Pops the key and returns the type of the pushed value. May trigger the `__index` metamethod.
    pub fn getTable(self: *const State, index: Idx) Type {
        return @fromBackingInt(@intCast(c.lua_gettable(self.inner, index)));
    }

    /// Pushes onto the stack the value `t[n]`, where `t` is the value at `index`.
    /// Returns the type of the pushed value. May trigger the `__index` metamethod.
    pub fn getI(self: *const State, index: Idx, n: LuaInteger) Type {
        return @fromBackingInt(@intCast(c.lua_geti(self.inner, index, n)));
    }

    /// Pushes onto the stack the `n`-th user value associated with the full userdata at `index`
    /// and returns the type of the pushed value (or `.none` if the userdata does not have that value).
    pub fn getIUservalue(self: *const State, index: Idx, n: i32) Type {
        return @fromBackingInt(@intCast(c.lua_getiuservalue(self.inner, index, n)));
    }

    /// Pushes onto the stack the first user value associated with the full userdata at `index`.
    pub fn getUservalue(self: *const State, index: Idx) Type {
        return self.getIUservalue(index, 1);
    }

    /// Pops a value from the stack and sets it as the new `n`-th user value associated with the full userdata at `index`.
    /// Returns false if the userdata does not have that value.
    pub fn setIUservalue(self: *const State, index: Idx, n: i32) bool {
        return c.lua_setiuservalue(self.inner, index, n) != 0;
    }

    /// Pops a value from the stack and sets it as the first user value associated with the full userdata at `index`.
    pub fn setUservalue(self: *const State, index: Idx) bool {
        return self.setIUservalue(index, 1);
    }

    const WriteContect = struct {
        w: *std.Io.Writer,
        e: ?std.Io.Writer.Error = null,
    };
    pub fn dump(self: *const State, w: *std.Io.Writer, strip: bool) !void {
        var ctx: WriteContect = .{ .w = w };
        const rc = c.lua_dump(
            self.inner,
            lua_dump_write_fn,
            @ptrCast(@alignCast(&ctx)),
            @intFromBool(strip),
        );
        if (ctx.e) |err| return err;
        if (rc != 0) return error.LuaDumpFail;
    }

    fn lua_dump_write_fn(inner_state: ?*LuaState, p: ?*const anyopaque, sz: usize, ud: ?*anyopaque) callconv(.c) c_int {
        _ = inner_state;

        const ctx: *WriteContect = @ptrCast(@alignCast(ud));
        if (p == null or sz == 0) {
            return 0;
        }
        var slice: []const u8 = undefined;
        slice.ptr = @ptrCast(@alignCast(p.?));
        slice.len = sz;

        ctx.w.writeAll(slice) catch |err| {
            ctx.e = err;
            return 1;
        };

        return 0;
    }

    test dump {
        const gpa = std.testing.allocator;

        var buffer: [1024]u8 = undefined;
        var w = std.Io.Writer.fixed(&buffer);

        var lua: State = .{ .gpa = gpa };
        try lua.new(0);
        defer lua.close();

        const lua_code =
            \\return "hello world"
        ;

        try lua.loadBuffer(lua_code, "@test.lua");
        try lua.dump(&w, false);
        lua.pop(1);

        try lua.loadBuffer(w.buffered(), "@bytecode.lua");

        lua.pcall(0, 1, 0) catch |err| {
            std.log.err("{t}: {s}", .{ err, lua.toLString(-1) });
        };

        try std.testing.expectEqualStrings("hello world", lua.toLString(-1));
    }

    pub fn doFile(self: *const State, io: std.Io, file_name: []const u8) !void {
        try self.loadFile(io, file_name);
        try self.pcall(0, c.LUA_MULTRET, 0);
    }

    /// Loads and runs the given zero-terminated string as a Lua chunk.
    pub fn doString(self: *const State, str: [:0]const u8) Error!void {
        try self.loadString(str);
        try self.pcall(0, MULTRET, 0);
    }

    const ReadContext = struct {
        r: *std.Io.Reader,
        e: ?std.Io.Reader.Error = null,
        buf: [1024]u8 = undefined,
    };

    fn load_reader(_: ?*LuaState, data: ?*anyopaque, size: [*c]usize) callconv(.c) [*c]const u8 {
        const ctx: *ReadContext = @ptrCast(@alignCast(data));

        size.* = ctx.r.readSliceShort(&ctx.buf) catch |err| {
            ctx.e = err;
            return null;
        };

        const str = ctx.buf[0..size.*];
        return str.ptr;
    }

    pub fn load(self: *const State, r: *std.Io.Reader, chunkname: [*c]const u8, mode: [*c]const u8) !void {
        var ctx: ReadContext = .{ .r = r };
        const rc = c.lua_load(self.inner, load_reader, @ptrCast(@alignCast(&ctx)), chunkname, mode);
        if (ctx.e) |err| {
            var buf: [256]u8 = undefined;
            const msg = std.fmt.bufPrint(&buf, "cannot read chunk: {t}", .{err}) catch "cannot read chunk";
            _ = self.pushLString(msg);
            return err;
        }
        try checkError(rc);
    }

    test load {
        const io = std.testing.io;
        var tmp_dir = std.testing.tmpDir(.{ .access_sub_paths = true });
        defer tmp_dir.cleanup();

        const lua_file = try tmp_dir.dir.createFile(io, "test.lua", .{ .read = true });
        defer lua_file.close(io);

        try lua_file.writePositionalAll(io,
            \\return "hello world"
        , 0);

        var file_reader = lua_file.reader(io, &.{});
        const reader = &file_reader.interface;

        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.load(reader, "test chunk", null) catch |err| {
            std.log.err("load failed with err: {t}, {s}", .{ err, lua.toLString(-1) });
            return err;
        };

        try lua.pcall(0, 1, 0);

        try std.testing.expectEqualStrings("hello world", lua.toLString(-1));
    }

    pub fn loadFile(self: *const State, io: std.Io, file_name: []const u8) !void {
        try self.loadFileAt(io, .cwd(), file_name, null);
    }

    pub fn loadFileX(self: *const State, io: std.Io, file_name: []const u8, mode: [*c]const u8) !void {
        try self.loadFileAt(io, .cwd(), file_name, mode);
    }

    fn loadFileAt(self: *const State, io: std.Io, dir: std.Io.Dir, file_name: []const u8, mode: [*c]const u8) !void {
        const file, const should_close = blk: {
            if (file_name.len != 0) {
                break :blk .{ dir.openFile(io, file_name, .{ .mode = .read_only }) catch |err| {
                    var buf: [2 * std.fs.max_path_bytes]u8 = undefined;
                    const msg = std.fmt.bufPrint(&buf, "cannot open {s}: {t}", .{ file_name, err }) catch "file error";
                    _ = self.pushLString(msg);
                    return Error.File;
                }, true };
            }

            break :blk .{ std.Io.File.stdin(), false };
        };
        defer if (should_close) file.close(io);

        var buf: [1024]u8 = undefined;
        var file_reader = file.reader(io, &buf);
        const r: *std.Io.Reader = &file_reader.interface;

        const chunk_name_buf = self.newUserdataSlice(u8, file_name.len + 2);
        const chunk_name_buf_index = self.getTop();
        defer self.remove(chunk_name_buf_index);

        const chunk_name = std.fmt.bufPrintSentinel(chunk_name_buf, "@{s}", .{file_name}, 0) catch file_name;

        return try self.load(r, chunk_name.ptr, mode);
    }

    test loadFileAt {
        const io = std.testing.io;
        var tmp_dir = std.testing.tmpDir(.{ .access_sub_paths = true });
        defer tmp_dir.cleanup();

        const lua_file = try tmp_dir.dir.createFile(io, "test.lua", .{ .read = true });
        defer lua_file.close(io);

        try lua_file.writePositionalAll(io,
            \\return "hello world"
        , 0);

        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        try lua.loadFileAt(io, tmp_dir.dir, "test.lua", null);

        try lua.pcall(0, 1, 0);

        try std.testing.expectEqualStrings("hello world", lua.toLString(-1));
    }

    test "loadFileAtError" {
        const io = std.testing.io;
        var tmp_dir = std.testing.tmpDir(.{ .access_sub_paths = true });
        defer tmp_dir.cleanup();

        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        const res = lua.loadFileAt(io, tmp_dir.dir, "missing.lua", null);
        try std.testing.expectError(Error.File, res);
        try std.testing.expect(std.mem.startsWith(u8, lua.toLString(-1), "cannot open missing.lua: "));
    }

    /// Pushes the string pointed to by s with size len onto the stack.
    /// Lua will make or reuse an internal copy of the given string,
    /// so the memory at `str` can be freed or reused immediately after the function returns.
    /// The string can contain any binary data, including embedded zeros.
    pub fn pushLString(self: *const State, str: []const u8) []const u8 {
        const ptr = c.lua_pushlstring(self.inner, str.ptr, str.len);
        var lua_str: []const u8 = undefined;
        lua_str.ptr = ptr;
        lua_str.len = str.len;
        return lua_str;
    }

    /// Pushes an external string onto the stack without copying its contents.
    /// The string must be zero-terminated and remain valid until `falloc` is called to release it
    /// (or forever if `falloc` is null).
    pub fn pushExternalString(self: *const State, str: [:0]const u8, falloc: AllocFn, ud: ?*anyopaque) []const u8 {
        const ptr = c.lua_pushexternalstring(self.inner, str.ptr, str.len, falloc, ud);
        return ptr[0..str.len];
    }

    pub fn pushString(self: *const State, str: [:0]const u8) [:0]const u8 {
        return std.mem.sliceTo(c.lua_pushstring(self.inner, str), 0);
    }

    pub fn pushfString(self: *const State, fmt: [:0]const u8, args: anytype) [:0]const u8 {
        return std.mem.sliceTo(@call(.auto, c.lua_pushfstring, .{ self.inner, fmt } ++ args), 0);
    }

    /// Pushes the global environment onto the stack.
    pub fn pushGlobalTable(self: *const State) void {
        _ = self.rawGetI(REGISTRYINDEX, RIDX_GLOBALS);
    }

    /// Sets the C function `f` as the new value of global `name`.
    pub fn register(self: *const State, name: [:0]const u8, f: CFunction) void {
        self.pushCFunction(f);
        self.setGlobal(name);
    }

    pub fn @"error"(self: *const State) noreturn {
        _ = c.lua_error(self.inner);
        unreachable;
    }

    pub fn Lerror(self: *const State, fmt: [:0]const u8, args: anytype) noreturn {
        _ = @call(.auto, c.luaL_error, .{ self.inner, fmt.ptr } ++ args);
        unreachable;
    }

    pub fn unref(self: *const State, table: Idx, reference: Idx) void {
        c.luaL_unref(self.inner, table, reference);
    }

    pub fn pushValue(self: *const State, index: Idx) void {
        c.lua_pushvalue(self.inner, index);
    }

    pub fn pushInteger(self: *const State, n: LuaInteger) void {
        c.lua_pushinteger(self.inner, n);
    }

    pub fn pushNumber(self: *const State, n: LuaNumber) void {
        c.lua_pushnumber(self.inner, n);
    }

    /// Returns true if this thread is the main thread of its state.
    pub fn pushThread(self: *const State) bool {
        return c.lua_pushthread(self.inner) == 1;
    }

    pub fn pushLightUserdata(self: *const State, p: ?*anyopaque) void {
        c.lua_pushlightuserdata(self.inner, p);
    }

    pub fn pushCFunction(self: *const State, f: CFunction) void {
        pushCClosure(self, f, 0);
    }
    pub fn pushCClosure(self: *const State, f: CFunction, n: usize) void {
        c.lua_pushcclosure(self.inner, f, @intCast(n));
    }

    pub fn upvalueIndex(self: *const State, n: u32) i32 {
        _ = self;
        assert(n >= 1 and n <= 256);
        return c.lua_upvalueindex(@as(c_int, @intCast(n)));
    }

    /// Calls a function (or callable object) in unprotected mode.
    pub fn call(self: *const State, nargs: u32, nresults: i32) void {
        self.callk(nargs, nresults, 0, null);
    }

    /// Behaves like `call`, but allows the called function to yield.
    pub fn callk(self: *const State, nargs: u32, nresults: i32, ctx: KContext, k: KFunction) void {
        c.lua_callk(
            self.inner,
            @as(c_int, @intCast(nargs)),
            @as(c_int, @intCast(nresults)),
            ctx,
            @ptrCast(k),
        );
    }

    /// Calls a function (or a callable object) in protected mode.
    /// Both nargs and nresults have the same meaning as in lua_call.
    /// If there are no errors during the call, lua_pcall behaves exactly like lua_call.
    /// However, if there is any error, lua_pcall catches it, pushes a single value on the stack (the error object),
    /// and returns an error code. Like lua_call, lua_pcall always removes the function and its arguments from the stack.
    ///
    /// If msgh is 0, then the error object returned on the stack is exactly the original error object.
    /// Otherwise, msgh is the stack index of a message handler.
    /// (This index cannot be a pseudo-index.) In case of runtime errors,
    /// this handler will be called with the error object and its return value will be the object returned on the stack by lua_pcall.
    ///
    /// Typically, the message handler is used to add more debug information to the error object,
    /// such as a stack traceback. Such information cannot be gathered after the return of lua_pcall,
    /// since by then the stack has unwound.
    ///
    /// The lua_pcall function returns one of the following status codes: LUA_OK, LUA_ERRRUN, LUA_ERRMEM, or LUA_ERRERR.
    pub fn pcall(state: *const State, nargs: u32, nresults: i32, msgh: isize) !void {
        try state.pcallk(nargs, nresults, msgh, 0, null);
    }

    /// This function behaves exactly like lua_pcall, except that it allows the called function to yield (see §4.5).
    pub fn pcallk(state: *const State, nargs: u32, nresults: i32, msgh: isize, ctx: isize, k: KFunction) Error!void {
        try checkError(c.lua_pcallk(
            state.inner,
            @as(c_int, @intCast(nargs)),
            @as(c_int, @intCast(nresults)),
            @as(c_int, @intCast(msgh)),
            ctx,
            @ptrCast(k),
        ));
    }

    /// Yields a coroutine (thread).
    pub fn yield(self: *const State, nresults: i32) c_int {
        return self.yieldk(nresults, 0, null);
    }

    /// Yields a coroutine (thread) with a continuation function.
    pub fn yieldk(self: *const State, nresults: i32, ctx: KContext, k: KFunction) c_int {
        return c.lua_yieldk(self.inner, nresults, ctx, @ptrCast(k));
    }

    /// Starts and resumes a coroutine in the given thread.
    /// Returns `.ok` if the coroutine finished or `.yield` if it yielded; otherwise returns an error.
    pub fn resumeThread(self: *const State, from: ?*const State, nargs: i32, nresults: *i32) Error!Status {
        const from_inner = if (from) |f| f.inner else null;
        var c_nres: c_int = 0;
        const rc = c.lua_resume(self.inner, from_inner, nargs, &c_nres);
        nresults.* = c_nres;
        return switch (rc) {
            c.LUA_OK => .ok,
            c.LUA_YIELD => .yield,
            else => {
                try checkError(rc);
                unreachable;
            },
        };
    }

    /// Returns the status of the thread.
    pub fn status(self: *const State) Status {
        return @fromBackingInt(@intCast(c.lua_status(self.inner)));
    }

    /// Sets the warning function to be used by Lua to emit warnings.
    pub fn setWarnf(self: *const State, f: WarnFn, ud: ?*anyopaque) void {
        c.lua_setwarnf(self.inner, f, ud);
    }

    /// Emits a warning with the given message.
    pub fn warning(self: *const State, msg: [:0]const u8, tocont: bool) void {
        c.lua_warning(self.inner, msg, @intFromBool(tocont));
    }

    fn checkError(rc: c_int) Error!void {
        switch (rc) {
            c.LUA_OK => return,
            c.LUA_ERRRUN => return Error.Run,
            c.LUA_ERRMEM => return Error.Mem,
            c.LUA_ERRERR => return Error.Err,
            c.LUA_ERRSYNTAX => return Error.Syntax,
            c.LUA_YIELD => return Error.Yield,
            c.LUA_ERRFILE => return Error.File,
            else => return Error.Unknown,
        }
    }

    pub fn toInteger(self: *const State, index: Idx) LuaInteger {
        return self.toIntegerX(index, null);
    }

    pub fn toIntegerX(self: *const State, index: Idx, is_num: ?*bool) LuaInteger {
        var c_is_num: c_int = 0;
        const res = c.lua_tointegerx(self.inner, index, if (is_num != null) &c_is_num else null);
        if (is_num) |b| {
            b.* = if (c_is_num == 0) false else true;
        }
        return res;
    }

    pub fn toNumber(self: *const State, index: Idx) LuaNumber {
        return self.toNumberX(index, null);
    }

    pub fn toNumberX(self: *const State, index: Idx, is_num: ?*bool) LuaNumber {
        var c_is_num: c_int = 0;
        const res = c.lua_tonumberx(self.inner, index, if (is_num != null) &c_is_num else null);
        if (is_num) |b| {
            b.* = c_is_num != 0;
        }
        return res;
    }

    test toNumberX {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.pushNumber(3.5);
        var ok = false;
        try std.testing.expectEqual(@as(LuaNumber, 3.5), lua.toNumberX(-1, &ok));
        try std.testing.expect(ok);
        try std.testing.expectEqual(@as(LuaNumber, 3.5), lua.toNumber(-1));

        _ = lua.pushString("not a number");
        try std.testing.expectEqual(@as(LuaNumber, 0), lua.toNumberX(-1, &ok));
        try std.testing.expect(!ok);
    }

    /// Converts the value at the given index to a generic C pointer.
    pub fn toPointer(self: *const State, index: Idx) ?*const anyopaque {
        return c.lua_topointer(self.inner, index);
    }

    test toPointer {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.newTable();
        const p1 = lua.toPointer(-1);
        try std.testing.expect(p1 != null);

        lua.pushValue(-1);
        try std.testing.expectEqual(p1, lua.toPointer(-1));

        lua.newTable();
        try std.testing.expect(lua.toPointer(-1) != p1);

        lua.pushInteger(42);
        try std.testing.expect(lua.toPointer(-1) == null);
    }

    ///Pushes onto the stack the value `t[k]`, where t is the value at the given index.
    ///As in Lua, this function may trigger a metamethod for the "index" event (see §2.4).
    //Returns the type of the pushed value.
    pub fn getField(state: *const State, index: Idx, field: [:0]const u8) Type {
        return @fromBackingInt(@intCast(c.lua_getfield(state.inner, index, field)));
    }

    pub fn isBoolean(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .boolean;
    }

    pub fn isCFunction(self: *const State, index: Idx) bool {
        return c.lua_iscfunction(self.inner, index) == 1;
    }

    pub fn isFunction(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .function;
    }

    pub fn isInteger(self: *const State, index: Idx) bool {
        return c.lua_isinteger(self.inner, index) == 1;
    }

    pub fn isLightUserdata(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .light_userdata;
    }

    pub fn isNil(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .nil;
    }

    pub fn isNone(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .none;
    }

    pub fn isNoneOrNil(self: *const State, index: Idx) bool {
        switch (self.typeOf(index)) {
            .none, .nil => return true,
            else => return false,
        }
    }

    pub fn isNumber(self: *const State, index: Idx) bool {
        return c.lua_isnumber(self.inner, index) == 1;
    }

    pub fn isString(self: *const State, index: Idx) bool {
        return c.lua_isstring(self.inner, index) == 1;
    }

    pub fn isTable(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .table;
    }

    pub fn isThread(self: *const State, index: Idx) bool {
        return self.typeOf(index) == .thread;
    }

    pub fn isUserdata(self: *const State, index: Idx) bool {
        return c.lua_isuserdata(self.inner, index) == 1;
    }

    pub fn isYieldable(self: *const State) bool {
        return c.lua_isyieldable(self.inner) == 1;
    }

    test "is" {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.pushNil();
        try std.testing.expect(lua.isNil(-1));
        try std.testing.expect(lua.isNoneOrNil(-1));
        try std.testing.expect(!lua.isBoolean(-1));

        lua.pushBoolean(true);
        try std.testing.expect(lua.isBoolean(-1));
        try std.testing.expect(!lua.isNumber(-1));

        lua.pushInteger(42);
        try std.testing.expect(lua.isInteger(-1));
        try std.testing.expect(lua.isNumber(-1));

        lua.pushLightUserdata(null);
        try std.testing.expect(lua.isLightUserdata(-1));
        try std.testing.expect(lua.isUserdata(-1));

        lua.pushNumber(3.14);
        try std.testing.expect(lua.isNumber(-1));
        try std.testing.expect(!lua.isInteger(-1));

        try std.testing.expectEqualStrings("hello", lua.pushString("hello"));
        try std.testing.expect(lua.isString(-1));
        try std.testing.expect(!lua.isNumber(-1));

        try std.testing.expectEqualStrings("123", lua.pushString("123"));
        try std.testing.expect(lua.isNumber(-1));

        lua.createTable(0, 0);
        try std.testing.expect(lua.isTable(-1));

        _ = lua.pushThread();
        try std.testing.expect(lua.isThread(-1));

        const Wrapper = struct {
            fn func(_: ?*LuaState) callconv(.c) c_int {
                return 0;
            }
        };
        lua.pushCFunction(Wrapper.func);
        try std.testing.expect(lua.isCFunction(-1));
        try std.testing.expect(lua.isFunction(-1));

        try std.testing.expect(lua.isNone(42));

        _ = lua.newUserdata(f32);
        try std.testing.expect(lua.isUserdata(-1));
        try std.testing.expect(!lua.isLightUserdata(-1));

        try std.testing.expect(!lua.isYieldable());
        const co = lua.newThread();
        try std.testing.expect(co.isYieldable());
    }

    pub fn newUserdataUv(self: *const State, size: usize, nuvalue: usize) ?*anyopaque {
        return c.lua_newuserdatauv(self.inner, size, @intCast(nuvalue));
    }

    pub fn newUserdata(self: *const State, T: type) *T {
        const typed_ptr: *T = @ptrCast(@alignCast(self.newUserdataUv(@sizeOf(T), 1)));
        if (builtin.mode == .debug) typed_ptr.* = undefined;
        return typed_ptr;
    }

    pub fn newUserdataSlice(self: *const State, T: type, n: usize) []T {
        var slice: []T = undefined;
        slice.ptr = @ptrCast(@alignCast(self.newUserdataUv(@sizeOf(T) * n, 1)));
        slice.len = n;
        if (builtin.mode == .debug) @memset(slice, undefined);
        return slice;
    }

    test newUserdataUv {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        const num: *u8 = @ptrCast(@alignCast(lua.newUserdataUv(@sizeOf(u8), 1)));
        num.* = 3;

        const num2 = lua.newUserdata(u8);
        num2.* = 10;

        try std.testing.expectEqual(3, num.*);
        try std.testing.expectEqual(10, num2.*);

        const str = lua.newUserdataSlice(u8, 5);
        @memcpy(str, "hello");
        try std.testing.expectEqualStrings("hello", str);
    }

    /// Returns the type of the value in the given valid index
    pub fn typeOf(state: *const State, index: Idx) Type {
        return @fromBackingInt(@intCast(c.lua_type(state.inner, index)));
    }

    /// Returns the name of the type encoded by the value `tp`.
    pub fn typeName(self: *const State, tp: Type) [:0]const u8 {
        return std.mem.sliceTo(c.lua_typename(self.inner, @backingInt(tp)), 0);
    }

    /// Converts a value at the given index to a C function, or returns null if it is not one.
    pub fn toCFunction(self: *const State, index: Idx) ?CFunction {
        return c.lua_tocfunction(self.inner, index);
    }

    /// Converts the value at the given index to a Lua thread, or returns null if it is not a thread.
    pub fn toThread(self: *const State, index: Idx) ?State {
        const thread = c.lua_tothread(self.inner, index) orelse return null;
        return .{ .inner = thread };
    }

    fn toLStringInner(state: *const State, index: Idx, length: ?*usize) [*:0]const u8 {
        return c.lua_tolstring(state.inner, index, length);
    }

    pub fn toString(self: *const State, index: Idx) [:0]const u8 {
        return std.mem.sliceTo(self.toLStringInner(index, null), 0);
    }

    test toString {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();
        const expected = lua.pushString("Hello");
        try std.testing.expectEqualStrings(expected, lua.toString(-1));
    }

    pub fn toLString(self: *const State, index: Idx) []const u8 {
        var length: usize = 0;
        const ptr = self.toLStringInner(index, &length);
        var slice: []const u8 = undefined;
        slice.ptr = ptr;
        slice.len = length;
        return slice;
    }

    pub fn newThread(self: *const State) State {
        return .{ .inner = c.lua_newthread(self.inner).? };
    }

    pub fn rawLen(self: *const State, index: Idx) usize {
        return c.lua_rawlen(self.inner, index);
    }

    /// Returns true if the two values in indices `idx1` and `idx2` are primitively equal
    /// (that is, equal without calling the `__eq` metamethod).
    pub fn rawEqual(self: *const State, idx1: Idx, idx2: Idx) bool {
        return c.lua_rawequal(self.inner, idx1, idx2) != 0;
    }

    /// Similar to `getTable`, but does a raw access (without metamethods).
    /// Returns the type of the pushed value.
    pub fn rawGet(self: *const State, index: Idx) Type {
        return @fromBackingInt(@intCast(c.lua_rawget(self.inner, index)));
    }

    /// Similar to `setTable`, but does a raw assignment (without metamethods).
    pub fn rawSet(self: *const State, index: Idx) void {
        c.lua_rawset(self.inner, index);
    }

    pub fn rawGetI(self: *const State, index: Idx, n: isize) Type {
        return @fromBackingInt(@intCast(c.lua_rawgeti(self.inner, index, n)));
    }

    pub fn rawSetI(self: *const State, index: Idx, i: LuaInteger) void {
        c.lua_rawseti(self.inner, index, i);
    }

    /// Pushes onto the stack the value `t[k]`, where `t` is the table at `index`
    /// and `k` is the pointer `p` represented as a light userdata.
    /// Access is raw (without metamethods). Returns the type of the pushed value.
    pub fn rawGetP(self: *const State, index: Idx, p: ?*const anyopaque) Type {
        return @fromBackingInt(@intCast(c.lua_rawgetp(self.inner, index, p)));
    }

    /// Does the equivalent of `t[p] = v`, where `t` is the table at `index`,
    /// `p` is encoded as a light userdata, and `v` is the value on the top of the stack.
    /// Pops the value from the stack. Assignment is raw (without metamethods).
    pub fn rawSetP(self: *const State, index: Idx, p: ?*const anyopaque) void {
        c.lua_rawsetp(self.inner, index, p);
    }

    test "raw operations" {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        var key: u8 = 0;

        lua.newTable();
        _ = lua.pushString("hello");
        _ = lua.pushString("world");
        lua.rawSet(-3);

        _ = lua.pushString("hello");
        try std.testing.expectEqual(Type.string, lua.rawGet(-2));
        try std.testing.expectEqualStrings("world", lua.toLString(-1));
        lua.pop(1);

        lua.pushInteger(99);
        lua.rawSetP(REGISTRYINDEX, &key);
        try std.testing.expectEqual(Type.number, lua.rawGetP(REGISTRYINDEX, &key));
        try std.testing.expectEqual(@as(LuaInteger, 99), lua.toInteger(-1));
        lua.pop(1);

        lua.pushValue(-1);
        try std.testing.expect(lua.rawEqual(-1, -2));
        lua.newTable();
        try std.testing.expect(!lua.rawEqual(-1, -2));
    }

    /// If the value at the given index has a metatable, pushes that metatable onto the stack
    /// and returns true. Otherwise pushes nothing and returns false.
    pub fn getMetatable(self: *const State, index: Idx) bool {
        return c.lua_getmetatable(self.inner, index) != 0;
    }

    /// Pops a table or nil from the stack and sets that value as the new metatable
    /// for the value at the given index.
    pub fn setMetatable(self: *const State, index: Idx) void {
        _ = c.lua_setmetatable(self.inner, index);
    }

    test "metatables" {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.newTable();
        try std.testing.expect(!lua.getMetatable(-1));

        lua.newTable();
        _ = lua.pushString("custom");
        lua.setField(-2, "tag");
        lua.setMetatable(-2);

        try std.testing.expect(lua.getMetatable(-1));
        try std.testing.expectEqual(Type.string, lua.getField(-1, "tag"));
        try std.testing.expectEqualStrings("custom", lua.toLString(-1));
    }

    /// Pops a key from the stack, and pushes a key-value pair from the table at `index`.
    /// Returns false if there are no more elements in the table.
    pub fn next(self: *const State, index: Idx) bool {
        return c.lua_next(self.inner, index) != 0;
    }

    test next {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.newTable();
        lua.pushInteger(10);
        lua.setField(-2, "a");
        lua.pushInteger(20);
        lua.setField(-2, "b");

        var sum: LuaInteger = 0;
        var count: usize = 0;
        lua.pushNil();
        while (lua.next(-2)) {
            sum += lua.toInteger(-1);
            count += 1;
            lua.pop(1);
        }
        try std.testing.expectEqual(@as(usize, 2), count);
        try std.testing.expectEqual(@as(LuaInteger, 30), sum);
    }

    /// Ensures that the stack has space for at least `n` extra elements.
    /// Returns false if it cannot fulfill the request.
    pub fn checkStack(self: *const State, n: i32) bool {
        return c.lua_checkstack(self.inner, n) != 0;
    }

    /// Copies the element at index `from_idx` into the valid index `to_idx`,
    /// replacing the value at that position.
    pub fn copy(self: *const State, from_idx: Idx, to_idx: Idx) void {
        c.lua_copy(self.inner, from_idx, to_idx);
    }

    test "checkStack and copy" {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        try std.testing.expect(lua.checkStack(64));
        lua.pushInteger(1);
        lua.pushInteger(2);
        lua.pushInteger(3);
        lua.copy(-1, 1);
        try std.testing.expectEqual(@as(LuaInteger, 3), lua.toInteger(1));
        try std.testing.expectEqual(@as(LuaInteger, 2), lua.toInteger(2));
        try std.testing.expectEqual(@as(LuaInteger, 3), lua.toInteger(3));
    }

    /// Controls the garbage collector.
    pub fn gc(self: *const State, what: GcWhat) i32 {
        return switch (what) {
            .stop => c.lua_gc(self.inner, c.LUA_GCSTOP),
            .restart => c.lua_gc(self.inner, c.LUA_GCRESTART),
            .collect => c.lua_gc(self.inner, c.LUA_GCCOLLECT),
            .count => c.lua_gc(self.inner, c.LUA_GCCOUNT),
            .count_b => c.lua_gc(self.inner, c.LUA_GCCOUNTB),
            .step => |n| c.lua_gc(self.inner, c.LUA_GCSTEP, n),
            .is_running => c.lua_gc(self.inner, c.LUA_GCISRUNNING),
            .gen => c.lua_gc(self.inner, c.LUA_GCGEN),
            .inc => c.lua_gc(self.inner, c.LUA_GCINC),
            .param => |p| c.lua_gc(self.inner, c.LUA_GCPARAM, @as(c_int, @backingInt(p.param)), @as(c_int, p.value)),
        };
    }

    test gc {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        try std.testing.expectEqual(@as(i32, 1), lua.gc(.is_running));
        _ = lua.gc(.stop);
        try std.testing.expectEqual(@as(i32, 0), lua.gc(.is_running));
        _ = lua.gc(.restart);
        try std.testing.expectEqual(@as(i32, 1), lua.gc(.is_running));

        _ = lua.gc(.gen);
        _ = lua.gc(.collect);
        try std.testing.expect(lua.gc(.count) >= 0);
        try std.testing.expect(lua.gc(.count_b) >= 0);
        _ = lua.gc(.{ .step = 0 });
        _ = lua.gc(.inc);
        try std.testing.expect(lua.gc(.{ .param = .{ .param = .pause, .value = -1 } }) >= 0);
    }

    pub fn toUserdata(self: *const State, index: Idx) ?*anyopaque {
        return c.lua_touserdata(self.inner, index);
    }

    pub fn toUserdataT(self: *const State, T: type, index: Idx) !*T {
        if (self.toUserdata(index)) |ptr| {
            return @ptrCast(@alignCast(ptr));
        }
        return error.NullUserData;
    }

    pub fn toBoolean(self: *const State, index: Idx) bool {
        return c.lua_toboolean(self.inner, index) == 1;
    }

    /// Pops a value from the stack and sets it as the new value of global name.
    pub fn setGlobal(self: *const State, name: [:0]const u8) void {
        c.lua_setglobal(self.inner, name);
    }

    pub fn getGlobal(self: *const State, name: [:0]const u8) Type {
        return @fromBackingInt(@intCast(c.lua_getglobal(self.inner, name)));
    }

    /// Pushes a nil value onto the stack.
    pub fn pushNil(self: *const State) void {
        c.lua_pushnil(self.inner);
    }

    pub fn pushBoolean(self: *const State, b: bool) void {
        c.lua_pushboolean(self.inner, @intFromBool(b));
    }

    /// Converts the acceptable index `idx` into an equivalent absolute index.
    pub fn absIndex(self: *const State, idx: Idx) Idx {
        return c.lua_absindex(self.inner, idx);
    }

    pub fn getTop(self: *const State) i32 {
        return c.lua_gettop(self.inner);
    }

    /// Accepts any index, or 0, and sets the stack top to this index.
    pub fn setTop(self: *const State, idx: Idx) void {
        c.lua_settop(self.inner, idx);
    }

    /// Rotates the stack elements between the valid index `idx` and the top of the stack.
    pub fn rotate(self: *const State, idx: Idx, n: i32) void {
        c.lua_rotate(self.inner, idx, n);
    }

    /// Exchanges values between different threads of the same state.
    /// Pops `n` values from `self` and pushes them onto `to`.
    pub fn xMove(self: *const State, to: *const State, n: i32) void {
        c.lua_xmove(self.inner, to.inner, n);
    }

    ///Pops n elements from the stack.
    pub fn pop(self: *const State, n: i32) void {
        c.lua_pop(self.inner, n);
    }

    /// Moves the top element into the given valid index, shifting up the elements above it.
    pub fn insert(self: *const State, idx: Idx) void {
        self.rotate(idx, 1);
    }

    /// Removes the element at the given valid index,
    /// shifting down the elements above this index to fill the gap.
    /// This function cannot be called with a pseudo-index, because a pseudo-index is not an actual stack position.
    pub fn remove(self: *const State, idx: i32) void {
        c.lua_remove(self.inner, idx);
    }

    /// Moves the top element into the given valid index without shifting any element
    /// (therefore replacing the value at that given index), and then pops the top element.
    pub fn replace(self: *const State, idx: Idx) void {
        self.copy(-1, idx);
        self.pop(1);
    }

    /// Concatenates the `n` values at the top of the stack, pops them, and leaves the result on the top.
    pub fn concat(self: *const State, n: i32) void {
        c.lua_concat(self.inner, n);
    }

    /// Returns the length of the value at the given index, pushing the result onto the stack.
    /// May trigger a `__len` metamethod.
    pub fn len(self: *const State, index: Idx) void {
        c.lua_len(self.inner, index);
    }

    /// Converts the number at `index` to a zero-terminated string in `buff`.
    /// Returns null if the value at `index` is not a number.
    pub fn numberToCString(self: *const State, index: Idx, buff: *[N2SBUFFSZ]u8) ?[:0]const u8 {
        const n = c.lua_numbertocstring(self.inner, index, buff);
        if (n == 0) return null;
        return buff[0 .. n - 1 :0];
    }

    /// Converts the zero-terminated string `s` to a number, pushes that number onto the stack,
    /// and returns the total size of the string (len + 1), or 0 on failure.
    pub fn stringToNumber(self: *const State, s: [:0]const u8) usize {
        return c.lua_stringtonumber(self.inner, s);
    }

    /// Returns the memory-allocation function of the state, optionally writing its userdata pointer into `ud`.
    pub fn getAllocf(self: *const State, ud: ?*?*anyopaque) AllocFn {
        return c.lua_getallocf(self.inner, ud);
    }

    /// Changes the allocator function of the given state to `f` with user data `ud`.
    pub fn setAllocf(self: *const State, f: AllocFn, ud: ?*anyopaque) void {
        c.lua_setallocf(self.inner, f, ud);
    }

    /// Marks the given index in the stack as a to-be-closed slot.
    pub fn toClose(self: *const State, index: Idx) void {
        c.lua_toclose(self.inner, index);
    }

    /// Closes the to-be-closed slot at the given index and sets its value to nil.
    pub fn closeSlot(self: *const State, index: Idx) void {
        c.lua_closeslot(self.inner, index);
    }

    // =============== Debug API ==============================================

    /// Gets information about the interpreter runtime stack at `level`.
    /// Returns false if `level` is greater than the stack depth.
    pub fn getStack(self: *const State, level: i32, ar: *Debug) bool {
        return c.lua_getstack(self.inner, level, ar) != 0;
    }

    /// Gets information about a specific function or function invocation.
    pub fn getInfo(self: *const State, what: [:0]const u8, ar: *Debug) bool {
        return c.lua_getinfo(self.inner, what, ar) != 0;
    }

    /// Gets information about a local variable or temporary value of a given activation record or function.
    /// Pushes its value onto the stack and returns its name, or null if not found.
    pub fn getLocal(self: *const State, ar: ?*const Debug, n: i32) ?[:0]const u8 {
        const ptr = c.lua_getlocal(self.inner, ar, n) orelse return null;
        return std.mem.sliceTo(ptr, 0);
    }

    /// Sets the value of a local variable of a given activation record.
    /// Pops the value from the stack and returns the variable name, or null if not found.
    pub fn setLocal(self: *const State, ar: *const Debug, n: i32) ?[:0]const u8 {
        const ptr = c.lua_setlocal(self.inner, ar, n) orelse return null;
        return std.mem.sliceTo(ptr, 0);
    }

    /// Gets information about the `n`-th upvalue of the closure at `funcindex`.
    /// Pushes its value onto the stack and returns its name, or null if out of range.
    pub fn getUpvalue(self: *const State, funcindex: Idx, n: i32) ?[:0]const u8 {
        const ptr = c.lua_getupvalue(self.inner, funcindex, n) orelse return null;
        return std.mem.sliceTo(ptr, 0);
    }

    /// Sets the value of a closure's upvalue. Pops the value from the stack and returns its name, or null if out of range.
    pub fn setUpvalue(self: *const State, funcindex: Idx, n: i32) ?[:0]const u8 {
        const ptr = c.lua_setupvalue(self.inner, funcindex, n) orelse return null;
        return std.mem.sliceTo(ptr, 0);
    }

    /// Returns a unique identifier for the `n`-th upvalue of the closure at `fidx`.
    pub fn upvalueId(self: *const State, fidx: Idx, n: i32) ?*anyopaque {
        return c.lua_upvalueid(self.inner, fidx, n);
    }

    /// Makes the `n1`-th upvalue of the Lua closure at `fidx1` refer to the `n2`-th upvalue of the Lua closure at `fidx2`.
    pub fn upvalueJoin(self: *const State, fidx1: Idx, n1: i32, fidx2: Idx, n2: i32) void {
        c.lua_upvaluejoin(self.inner, fidx1, n1, fidx2, n2);
    }

    /// Sets the debugging hook function.
    pub fn setHook(self: *const State, func: HookFn, mask: HookMask, count: i32) void {
        c.lua_sethook(self.inner, func, mask.toMask(), count);
    }

    /// Returns the current hook function.
    pub fn getHook(self: *const State) HookFn {
        return c.lua_gethook(self.inner);
    }

    /// Returns the current hook mask.
    pub fn getHookMask(self: *const State) HookMask {
        return HookMask.fromMask(c.lua_gethookmask(self.inner));
    }

    /// Returns the current hook count.
    pub fn getHookCount(self: *const State) i32 {
        return c.lua_gethookcount(self.inner);
    }

    // =============== Auxiliary Library ======================================

    /// Checks whether the code making the call and the Lua library being called are using the same version and numeric types.
    pub fn checkVersion(self: *const State) void {
        c.luaL_checkversion(self.inner);
    }

    /// Pushes onto the stack the field `e` from the metatable of the object at `obj` and returns its type.
    /// Returns `.nil` (without pushing anything) if there is no metatable or no such field.
    pub fn getMetafield(self: *const State, obj: Idx, e: [:0]const u8) Type {
        return @fromBackingInt(@intCast(c.luaL_getmetafield(self.inner, obj, e)));
    }

    /// Calls the metamethod `e` on the object at `obj` if present, pushing its return value and returning true.
    pub fn callMeta(self: *const State, obj: Idx, e: [:0]const u8) bool {
        return c.luaL_callmeta(self.inner, obj, e) != 0;
    }

    /// Raises an error reporting a problem with argument `arg` of the C function that called it.
    pub fn argError(self: *const State, arg: Idx, extramsg: [:0]const u8) noreturn {
        _ = c.luaL_argerror(self.inner, arg, extramsg);
        unreachable;
    }

    /// Raises a type error for argument `arg`, reporting expected type `tname`.
    pub fn typeError(self: *const State, arg: Idx, tname: [:0]const u8) noreturn {
        _ = c.luaL_typeerror(self.inner, arg, tname);
        unreachable;
    }

    /// Checks whether `cond` is true; if not, raises an argument error with `extramsg`.
    pub fn argCheck(self: *const State, cond: bool, arg: Idx, extramsg: [:0]const u8) void {
        if (!cond) self.argError(arg, extramsg);
    }

    /// Checks whether `cond` is true; if not, raises a type error expecting `tname`.
    pub fn argExpected(self: *const State, cond: bool, arg: Idx, tname: [:0]const u8) void {
        if (!cond) self.typeError(arg, tname);
    }

    pub fn checkAny(self: *const State, arg: Idx) void {
        c.luaL_checkany(self.inner, arg);
    }

    pub fn checkInteger(self: *const State, index: Idx) LuaInteger {
        return c.luaL_checkinteger(self.inner, index);
    }

    /// If argument `arg` is an integer (or convertible to one), returns it; if absent or nil, returns `def`.
    pub fn optInteger(self: *const State, arg: Idx, def: LuaInteger) LuaInteger {
        return c.luaL_optinteger(self.inner, arg, def);
    }

    /// Checks whether argument `arg` is a number and returns it.
    pub fn checkNumber(self: *const State, arg: Idx) LuaNumber {
        return c.luaL_checknumber(self.inner, arg);
    }

    /// If argument `arg` is a number, returns it; if absent or nil, returns `def`.
    pub fn optNumber(self: *const State, arg: Idx, def: LuaNumber) LuaNumber {
        return c.luaL_optnumber(self.inner, arg, def);
    }

    /// If argument `arg` is a string, returns it; if absent or nil, returns `def`.
    pub fn optLString(self: *const State, arg: Idx, def: ?[:0]const u8) ?[]const u8 {
        var length: usize = 0;
        const ptr = c.luaL_optlstring(self.inner, arg, if (def) |d| d.ptr else null, &length) orelse return null;
        return ptr[0..length];
    }

    /// If argument `arg` is a string, returns it as a zero-terminated slice; if absent or nil, returns `def`.
    pub fn optString(self: *const State, arg: Idx, def: ?[:0]const u8) ?[:0]const u8 {
        const ptr = c.luaL_optlstring(self.inner, arg, if (def) |d| d.ptr else null, null) orelse return null;
        return std.mem.sliceTo(ptr, 0);
    }

    /// Grows the stack size to `top + sz` elements, raising a Lua error if the stack cannot grow.
    pub fn LcheckStack(self: *const State, sz: i32, msg: ?[:0]const u8) void {
        c.luaL_checkstack(self.inner, sz, if (msg) |m| m.ptr else null);
    }

    /// Pushes onto the stack a string identifying the current position of the control at level `lvl` in the call stack.
    pub fn where(self: *const State, lvl: i32) void {
        c.luaL_where(self.inner, lvl);
    }

    /// Checks whether argument `arg` is a string and searches for it in `lst` (null-terminated).
    /// Returns the matching index, or raises a Lua error if not found.
    pub fn checkOption(self: *const State, arg: Idx, def: ?[:0]const u8, lst: [*:null]const ?[*:0]const u8) usize {
        return @intCast(c.luaL_checkoption(self.inner, arg, if (def) |d| d.ptr else null, @ptrCast(lst)));
    }

    /// Produces the return values for file-related functions in the standard library.
    pub fn fileResult(self: *const State, stat: bool, fname: ?[:0]const u8) i32 {
        return c.luaL_fileresult(self.inner, @intFromBool(stat), if (fname) |f| f.ptr else null);
    }

    /// Produces the return values for process-related functions in the standard library.
    pub fn execResult(self: *const State, stat: i32) i32 {
        return c.luaL_execresult(self.inner, stat);
    }

    /// Returns a random seed usable with `State.new`.
    pub fn makeSeed(self: *const State) u32 {
        return c.luaL_makeseed(self.inner);
    }

    /// Returns the length of the value at `index` as an integer (respecting `__len`).
    pub fn Llen(self: *const State, index: Idx) LuaInteger {
        return c.luaL_len(self.inner, index);
    }

    /// Returns the name of the type of the value at `index`.
    pub fn LtypeName(self: *const State, index: Idx) [:0]const u8 {
        return self.typeName(self.typeOf(index));
    }

    /// Creates a copy of string `s`, replacing any occurrence of `p` with `r`, pushes it onto the stack, and returns it.
    pub fn gsub(self: *const State, s: [:0]const u8, p: [:0]const u8, r: [:0]const u8) [:0]const u8 {
        return std.mem.sliceTo(c.luaL_gsub(self.inner, s, p, r), 0);
    }

    /// Registers all functions in `funcs` into the table on the top of the stack (below optional `nup` upvalues).
    /// Entries with `func == null` are registered as `false` placeholders.
    pub fn setFuncs(self: *const State, funcs: []const Reg, nup: u32) void {
        const nup_i32: i32 = @intCast(nup);
        self.LcheckStack(nup_i32, "too many upvalues");
        for (funcs) |entry| {
            const name = entry.name orelse break;
            if (entry.func) |func| {
                for (0..nup) |_| self.pushValue(-nup_i32);
                self.pushCClosure(func, nup);
            } else {
                self.pushBoolean(false);
            }
            c.lua_setfield(self.inner, -(nup_i32 + 2), name);
        }
        self.pop(nup_i32);
    }

    /// Creates a new table with a size optimized to store all entries in `funcs`.
    pub fn newLibTable(self: *const State, funcs: []const Reg) void {
        self.createTable(0, funcs.len);
    }

    /// Creates a new table and registers the functions in `funcs` into it.
    pub fn newLib(self: *const State, funcs: []const Reg) void {
        self.checkVersion();
        self.newLibTable(funcs);
        self.setFuncs(funcs, 0);
    }

    /// Ensures that `t[fname]` (where `t` is at `index`) is a table and pushes it onto the stack.
    /// Returns true if it found a previous table there and false if it created a new table.
    pub fn getSubtable(self: *const State, index: Idx, fname: [:0]const u8) bool {
        return c.luaL_getsubtable(self.inner, index, fname) != 0;
    }

    /// Pushes the value used by the standard libraries to represent failure (nil).
    pub fn pushFail(self: *const State) void {
        c.luaL_pushfail(self.inner);
    }
    test checkInteger {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.requiref("_G", Open.base, true);
        lua.requiref("string", Open.string, true);

        const FnWrapper = struct {
            fn add(state: ?*LuaState) callconv(.c) c_int {
                const l: State = .{ .inner = state.? };
                l.checkAny(2);
                l.pushInteger(l.checkInteger(1) + l.checkInteger(2));
                return 1;
            }
        };

        lua.pushCFunction(FnWrapper.add);
        lua.setGlobal("add");

        try lua.loadBuffer(
            \\local expected = 15
            \\local res = add(5, 10)
            \\
            \\assert(res == expected, string.format("expected %d, got %d", expected, res))
        , "@checkInteger");
        lua.pcall(0, 0, 0) catch |err| {
            std.debug.print("{s}\n", .{lua.toLString(-1)});
            return err;
        };
    }

    fn checkLStringInner(self: *const State, arg: Idx, length: ?*usize) [*:0]const u8 {
        return c.luaL_checklstring(self.inner, arg, length);
    }

    pub fn checkString(self: *const State, arg: Idx) [:0]const u8 {
        return std.mem.sliceTo(self.checkLStringInner(arg, null), 0);
    }

    pub fn checkLString(self: *const State, arg: Idx) []const u8 {
        var length: usize = undefined;
        const ptr = self.checkLStringInner(arg, &length);
        var slice: [:0]const u8 = undefined;
        slice.ptr = ptr;
        slice.len = length;
        return slice;
    }
    test checkLString {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.requiref("_G", Open.base, true);
        lua.requiref("string", Open.string, true);

        const FnWrapper = struct {
            fn concat(state: ?*LuaState) callconv(.c) c_int {
                const l: State = .{ .inner = state.? };
                l.checkAny(1);
                const str1 = l.checkLString(1);
                const str2 = l.checkLString(2);
                const res = l.newUserdataSlice(u8, str1.len + str2.len);
                @memcpy(res[0..str1.len], str1);
                @memcpy(res[str1.len..], str2);
                _ = l.pushLString(res);
                return 1;
            }
        };

        lua.pushCFunction(FnWrapper.concat);
        lua.setGlobal("concat");

        try lua.loadBuffer(
            \\local expected = "hello world"
            \\local res = concat("hello", " world")
            \\
            \\assert(res == expected, string.format("expected %s, got %s", expected, res))
        , "@checkLString");
        lua.pcall(0, 0, 0) catch |err| {
            std.debug.print("{s}\n", .{lua.toLString(-1)});
            return err;
        };
    }

    test checkString {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.requiref("_G", Open.base, true);
        lua.requiref("string", Open.string, true);

        const FnWrapper = struct {
            fn concat(state: ?*LuaState) callconv(.c) c_int {
                const l: State = .{ .inner = state.? };
                const str1 = l.checkString(1);
                const str2 = l.checkString(2);
                const res = l.newUserdataSlice(u8, str1.len + str2.len);
                @memcpy(res[0..str1.len], str1);
                @memcpy(res[str1.len..], str2);
                _ = l.pushLString(res);
                return 1;
            }
        };

        lua.pushCFunction(FnWrapper.concat);
        lua.setGlobal("concat");

        try lua.loadBuffer(
            \\local expected = "hello world"
            \\local res = concat("hello", " world")
            \\
            \\assert(res == expected, string.format("expected %s, got %s", expected, res))
        , "@checkString");
        lua.pcall(0, 0, 0) catch |err| {
            std.debug.print("{s}\n", .{lua.toLString(-1)});
            return err;
        };
    }

    pub fn checkType(self: *const State, arg: Idx, t: Type) void {
        c.luaL_checktype(self.inner, arg, @backingInt(t));
    }
    test checkType {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.requiref("_G", Open.base, true);
        lua.requiref("string", Open.string, true);

        const FnWrapper = struct {
            fn add(state: ?*LuaState) callconv(.c) c_int {
                const inner_lua: State = .{ .inner = state.? };
                inner_lua.checkType(1, .number);
                inner_lua.checkType(2, .number);
                const a = inner_lua.toInteger(1);
                const b = inner_lua.toInteger(2);
                inner_lua.pushInteger(a + b);
                return 1;
            }
        };

        lua.pushCFunction(FnWrapper.add);
        lua.setGlobal("add");

        try lua.loadBuffer(
            \\local expected = 15
            \\local res = add(5, 10)
            \\
            \\assert(res == expected, string.format("expected %d, got %d", expected, res))
        , "@checkType");
        lua.pcall(0, 0, 0) catch |err| {
            std.debug.print("{s}\n", .{lua.toLString(-1)});
            return err;
        };
    }

    pub fn loadBuffer(self: *const State, buff: []const u8, name: [:0]const u8) Error!void {
        try self.loadBufferx(buff, name, null);
    }

    pub fn ref(self: *const State, t: Idx) Idx {
        return c.luaL_ref(self.inner, t);
    }

    pub fn loadBufferx(self: *const State, buff: []const u8, name: [:0]const u8, mode: [*c]const u8) Error!void {
        try checkError(c.luaL_loadbufferx(self.inner, buff.ptr, buff.len, name, mode));
    }

    /// Loads a string as a Lua chunk. This function uses lua_load to load the chunk in the zero-terminated string s.
    /// This function returns the same results as lua_load.
    /// Also as lua_load, this function only loads the chunk; it does not run it.
    pub fn loadString(state: *const State, string: [:0]const u8) Error!void {
        try checkError(c.luaL_loadstring(state.inner, string));
    }

    /// If package.loaded[modname] is not true,
    /// calls the function openf with the string modname as an argument
    /// and sets the call result to package.loaded[modname], as if that function has been called through require.
    ///
    /// If glb is true, also stores the module into the global modname.
    ///
    /// Leaves a copy of the module on the stack.
    pub fn requiref(self: *const State, modname: [:0]const u8, open_l: CFunction, glb: bool) void {
        c.luaL_requiref(self.inner, modname, open_l, @intFromBool(glb));
    }

    /// If the registry already has the key `tname`, returns false.
    /// Otherwise creates a new table to be used as a metatable for userdata,
    /// adds `__name = tname`, stores it in the registry under `tname`, and returns true.
    /// In both cases pushes the metatable onto the stack.
    pub fn newMetatable(self: *const State, tname: [:0]const u8) bool {
        return c.luaL_newmetatable(self.inner, tname) != 0;
    }

    /// Pushes onto the stack the metatable associated with name `tname` in the registry
    /// (or nil if there is no metatable associated with that name).
    /// Returns the type of the pushed value.
    pub fn LgetMetatable(self: *const State, tname: [:0]const u8) Type {
        return self.getField(REGISTRYINDEX, tname);
    }

    /// Sets the metatable of the object on the top of the stack as the metatable
    /// associated with name `tname` in the registry.
    pub fn LsetMetatable(self: *const State, tname: [:0]const u8) void {
        c.luaL_setmetatable(self.inner, tname);
    }

    /// Checks whether the function argument `ud` is a userdata of the type `tname`
    /// and returns its address. Raises a Lua error if it does not match.
    pub fn checkUdata(self: *const State, ud: Idx, tname: [:0]const u8) *anyopaque {
        return c.luaL_checkudata(self.inner, ud, tname).?;
    }

    /// Typed convenience wrapper around `checkUdata`.
    pub fn checkUdataT(self: *const State, comptime T: type, ud: Idx, tname: [:0]const u8) *T {
        return @ptrCast(@alignCast(self.checkUdata(ud, tname)));
    }

    /// Works like `checkUdata`, except that when the test fails it returns null
    /// instead of raising a Lua error.
    pub fn testUdata(self: *const State, ud: Idx, tname: [:0]const u8) ?*anyopaque {
        return c.luaL_testudata(self.inner, ud, tname);
    }

    /// Typed convenience wrapper around `testUdata`.
    pub fn testUdataT(self: *const State, comptime T: type, ud: Idx, tname: [:0]const u8) ?*T {
        const ptr = self.testUdata(ud, tname) orelse return null;
        return @ptrCast(@alignCast(ptr));
    }

    test "registry metatables and checkUdata" {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        const Box = struct { value: i64 };

        try std.testing.expect(lua.newMetatable("test.box"));
        try std.testing.expect(!lua.newMetatable("test.box"));
        lua.pop(2);

        try std.testing.expectEqual(Type.table, lua.LgetMetatable("test.box"));
        lua.pop(1);

        const box = lua.newUserdata(Box);
        box.* = .{ .value = 77 };
        lua.LsetMetatable("test.box");

        try std.testing.expectEqual(@as(i64, 77), lua.checkUdataT(Box, -1, "test.box").value);
        try std.testing.expectEqual(@as(i64, 77), lua.testUdataT(Box, -1, "test.box").?.value);
        try std.testing.expect(lua.testUdataT(Box, -1, "test.other") == null);
    }

    /// Converts any Lua value at `index` to a string, invoking its `__tostring` metamethod
    /// if present. Pushes the resulting string onto the stack and returns it as a slice.
    pub fn LtoLString(self: *const State, index: Idx) []const u8 {
        var length: usize = 0;
        const ptr = c.luaL_tolstring(self.inner, index, &length);
        return ptr[0..length];
    }

    test LtoLString {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.pushInteger(123);
        try std.testing.expectEqualStrings("123", lua.LtoLString(-1));
        lua.pop(2);

        lua.newTable();
        lua.newTable();
        const Meta = struct {
            fn toString(s: ?*LuaState) callconv(.c) c_int {
                const l: State = .{ .inner = s.? };
                _ = l.pushString("custom-str");
                return 1;
            }
        };
        lua.pushCFunction(Meta.toString);
        lua.setField(-2, "__tostring");
        lua.setMetatable(-2);
        try std.testing.expectEqualStrings("custom-str", lua.LtoLString(-1));
    }

    /// Creates and pushes a traceback of the stack `state1`.
    /// If `msg` is not null, it is appended at the beginning of the traceback.
    /// `level` tells at which level to start the traceback.
    pub fn traceback(self: *const State, state1: *const State, msg: ?[:0]const u8, level: i32) void {
        c.luaL_traceback(self.inner, state1.inner, if (msg) |m| m.ptr else null, level);
    }

    test traceback {
        var lua: State = .{ .gpa = std.testing.allocator };
        try lua.new(0);
        defer lua.close();

        lua.traceback(&lua, "boom", 0);
        const tb = lua.toLString(-1);
        try std.testing.expect(std.mem.startsWith(u8, tb, "boom\nstack traceback:"));
    }
};

const alignment = @alignOf(std.c.max_align_t);
fn alloc(
    maybe_ud: ?*anyopaque,
    ptr: ?*anyopaque,
    osize: usize,
    nsize: usize,
) callconv(.c) ?*align(alignment) anyopaque {
    const gpa: *Allocator = @ptrCast(@alignCast(maybe_ud));

    // https://github.com/natecraddock/ziglua/blob/188ba36e8054bcf1929117fb7c96d9f939296059/src/lib.zig#L599C5-L628C6
    // ziglua MIT Copyright (c) 2022 Nathan Craddock
    if (@as(?[*]align(alignment) u8, @ptrCast(@alignCast(ptr)))) |prev_ptr| {
        const prev_slice = prev_ptr[0..osize];

        // when nsize is zero the allocator must behave like free and return null
        if (nsize == 0) {
            gpa.free(prev_slice);
            return null;
        }

        // when nsize is not zero the allocator must behave like realloc
        const new_ptr = gpa.realloc(prev_slice, nsize) catch return null;
        return new_ptr.ptr;
    } else if (nsize == 0) {
        return null;
    } else { // ptr is null, allocate a new block of memory
        const new_ptr = gpa.alignedAlloc(u8, .fromByteUnits(alignment), nsize) catch return null;
        return new_ptr.ptr;
    }
}

pub const Type = enum(c_int) {
    none = c.LUA_TNONE,
    nil = c.LUA_TNIL,
    boolean = c.LUA_TBOOLEAN,
    light_userdata = c.LUA_TLIGHTUSERDATA,
    number = c.LUA_TNUMBER,
    string = c.LUA_TSTRING,
    table = c.LUA_TTABLE,
    function = c.LUA_TFUNCTION,
    userdata = c.LUA_TUSERDATA,
    thread = c.LUA_TTHREAD,
};

pub const Status = enum(c_int) {
    ok = c.LUA_OK,
    yield = c.LUA_YIELD,
    err_run = c.LUA_ERRRUN,
    err_syntax = c.LUA_ERRSYNTAX,
    err_mem = c.LUA_ERRMEM,
    err_err = c.LUA_ERRERR,
    err_file = c.LUA_ERRFILE,
};

pub const Libs = struct {
    base: bool = false,
    package: bool = false,
    coroutine: bool = false,
    debug: bool = false,
    io: bool = false,
    math: bool = false,
    os: bool = false,
    string: bool = false,
    table: bool = false,
    utf8: bool = false,

    pub const all: Libs = .{
        .base = true,
        .package = true,
        .coroutine = true,
        .debug = true,
        .io = true,
        .math = true,
        .os = true,
        .string = true,
        .table = true,
        .utf8 = true,
    };

    pub const none: Libs = .{};

    pub fn toMask(self: Libs) c_int {
        var mask: c_int = 0;
        if (self.base) mask |= c.LUA_GLIBK;
        if (self.package) mask |= c.LUA_LOADLIBK;
        if (self.coroutine) mask |= c.LUA_COLIBK;
        if (self.debug) mask |= c.LUA_DBLIBK;
        if (self.io) mask |= c.LUA_IOLIBK;
        if (self.math) mask |= c.LUA_MATHLIBK;
        if (self.os) mask |= c.LUA_OSLIBK;
        if (self.string) mask |= c.LUA_STRLIBK;
        if (self.table) mask |= c.LUA_TABLIBK;
        if (self.utf8) mask |= c.LUA_UTF8LIBK;
        return mask;
    }
};

pub const Op = enum(c_int) {
    /// performs addition (+)
    add = c.LUA_OPADD,
    sub = c.LUA_OPSUB,
    mul = c.LUA_OPMUL,
    div = c.LUA_OPDIV,
    idiv = c.LUA_OPIDIV,
    mod = c.LUA_OPMOD,
    pow = c.LUA_OPPOW,
    /// performs mathematical negation (unary -)
    unm = c.LUA_OPUNM,
    /// performs bitwise NOT (~)
    bnot = c.LUA_OPBNOT,
    /// performs bitwise AND (&)
    band = c.LUA_OPBAND,
    /// performs bitwise OR (|)
    bor = c.LUA_OPBOR,
    /// performs bitwise exclusive OR (~)
    bxor = c.LUA_OPBXOR,
    /// performs left shift (<<)
    shl = c.LUA_OPSHL,
    /// performs right shift (>>)
    shr = c.LUA_OPSHR,
};

pub const CompareOp = enum(c_int) {
    /// compares for equality (==)
    eq = c.LUA_OPEQ,
    /// compares for less than (<)
    lt = c.LUA_OPLT,
    /// compares for less or equal (<=)
    le = c.LUA_OPLE,
};

pub const HookEvent = enum(c_int) {
    call = c.LUA_HOOKCALL,
    ret = c.LUA_HOOKRET,
    line = c.LUA_HOOKLINE,
    count = c.LUA_HOOKCOUNT,
    tail_call = c.LUA_HOOKTAILCALL,
};

pub const HookMask = struct {
    call: bool = false,
    ret: bool = false,
    line: bool = false,
    count: bool = false,

    pub fn toMask(self: HookMask) c_int {
        var mask: c_int = 0;
        if (self.call) mask |= c.LUA_MASKCALL;
        if (self.ret) mask |= c.LUA_MASKRET;
        if (self.line) mask |= c.LUA_MASKLINE;
        if (self.count) mask |= c.LUA_MASKCOUNT;
        return mask;
    }

    pub fn fromMask(mask: c_int) HookMask {
        return .{
            .call = (mask & c.LUA_MASKCALL) != 0,
            .ret = (mask & c.LUA_MASKRET) != 0,
            .line = (mask & c.LUA_MASKLINE) != 0,
            .count = (mask & c.LUA_MASKCOUNT) != 0,
        };
    }
};

pub const GcParam = enum(c_int) {
    minor_mul = c.LUA_GCPMINORMUL,
    major_minor = c.LUA_GCPMAJORMINOR,
    minor_major = c.LUA_GCPMINORMAJOR,
    pause = c.LUA_GCPPAUSE,
    step_mul = c.LUA_GCPSTEPMUL,
    step_size = c.LUA_GCPSTEPSIZE,
};

pub const GcWhat = union(enum) {
    stop,
    restart,
    collect,
    count,
    count_b,
    step: usize,
    is_running,
    gen,
    inc,
    param: struct {
        param: GcParam,
        value: i32,
    },
};

pub const CFunction = *const fn (?*LuaState) callconv(.c) c_int;
pub const KFunction = ?*const fn (state: ?*LuaState, status: isize, ctx: isize) callconv(.c) isize;
pub const AllocFn = c.lua_Alloc;
pub const ReaderFn = c.lua_Reader;
pub const WriterFn = c.lua_Writer;
pub const WarnFn = c.lua_WarnFunction;
pub const HookFn = c.lua_Hook;
pub const Debug = c.lua_Debug;
pub const Reg = c.luaL_Reg;

/// Wrapper around `luaL_Buffer` for building Lua strings incrementally.
/// Instances must stay pinned in memory after `init` / `initSize` until `pushResult` / `pushResultSize`.
pub const Buffer = struct {
    inner: c.luaL_Buffer = undefined,

    /// Initializes the buffer for use with `lua`.
    pub fn init(self: *Buffer, lua: *const State) void {
        c.luaL_buffinit(lua.inner, &self.inner);
    }

    /// Initializes the buffer and preallocates a writable area of `sz` bytes.
    pub fn initSize(self: *Buffer, lua: *const State, sz: usize) []u8 {
        const ptr = c.luaL_buffinitsize(lua.inner, &self.inner, sz);
        return ptr[0..sz];
    }

    /// Returns a writable slice of size `sz` where data can be written before calling `addSize`.
    pub fn prepSize(self: *Buffer, sz: usize) []u8 {
        const ptr = c.luaL_prepbuffsize(&self.inner, sz);
        return ptr[0..sz];
    }

    /// Returns a writable slice of size `LUAL_BUFFERSIZE`.
    pub fn prep(self: *Buffer) []u8 {
        return self.prepSize(c.LUAL_BUFFERSIZE);
    }

    /// Adds a single byte to the buffer.
    pub fn addChar(self: *Buffer, ch: u8) void {
        if (self.inner.n >= self.inner.size) {
            _ = c.luaL_prepbuffsize(&self.inner, 1);
        }
        self.inner.b[self.inner.n] = ch;
        self.inner.n += 1;
    }

    /// Adds `n` bytes previously written into the slice returned by `prep` / `prepSize`.
    pub fn addSize(self: *Buffer, n: usize) void {
        self.inner.n += n;
    }

    /// Removes `n` bytes from the end of the buffer.
    pub fn sub(self: *Buffer, n: usize) void {
        self.inner.n -= n;
    }

    /// Adds the byte slice `s` to the buffer.
    pub fn addLString(self: *Buffer, s: []const u8) void {
        c.luaL_addlstring(&self.inner, s.ptr, s.len);
    }

    /// Adds the zero-terminated string `s` to the buffer.
    pub fn addString(self: *Buffer, s: [:0]const u8) void {
        c.luaL_addstring(&self.inner, s);
    }

    /// Pops the value on the top of the stack and adds it to the buffer.
    pub fn addValue(self: *Buffer) void {
        c.luaL_addvalue(&self.inner);
    }

    /// Adds a copy of `s` to the buffer, replacing any occurrence of `p` with `r`.
    pub fn addGsub(self: *Buffer, s: [:0]const u8, p: [:0]const u8, r: [:0]const u8) void {
        c.luaL_addgsub(&self.inner, s, p, r);
    }

    /// Finishes use of the buffer, leaving the final string on top of the stack.
    pub fn pushResult(self: *Buffer) void {
        c.luaL_pushresult(&self.inner);
    }

    /// Equivalent to `addSize(sz)` followed by `pushResult()`.
    pub fn pushResultSize(self: *Buffer, sz: usize) void {
        c.luaL_pushresultsize(&self.inner, sz);
    }

    /// Returns the current number of bytes stored in the buffer.
    pub fn len(self: *const Buffer) usize {
        return self.inner.n;
    }

    /// Returns the current bytes stored in the buffer.
    pub fn slice(self: *const Buffer) []const u8 {
        return self.inner.b[0..self.inner.n];
    }
};

test "state manipulation and stack operations" {
    var lua: State = .{ .gpa = std.testing.allocator };
    try lua.new(0);
    defer lua.close();

    lua.checkVersion();
    try std.testing.expectEqual(@as(LuaNumber, VERSION_NUM), lua.version());
    _ = lua.makeSeed();

    const extra: *usize = @ptrCast(@alignCast(lua.getExtraSpace()));
    extra.* = 0x1234;
    try std.testing.expectEqual(@as(usize, 0x1234), @as(*usize, @ptrCast(@alignCast(lua.getExtraSpace()))).*);

    const Panic = struct {
        fn onPanic(_: ?*LuaState) callconv(.c) c_int {
            return 0;
        }
    };
    const prev_panic = lua.atPanic(Panic.onPanic);
    try std.testing.expectEqual(@as(?CFunction, Panic.onPanic), lua.atPanic(prev_panic));

    var ud: ?*anyopaque = null;
    const alloc_fn = lua.getAllocf(&ud);
    try std.testing.expect(alloc_fn != null);
    lua.setAllocf(alloc_fn, ud);

    lua.pushInteger(10);
    lua.pushInteger(20);
    lua.pushInteger(30);
    try std.testing.expectEqual(@as(Idx, 2), lua.absIndex(-2));

    lua.rotate(1, 1); // [30, 10, 20]
    try std.testing.expectEqual(@as(LuaInteger, 30), lua.toInteger(1));
    try std.testing.expectEqual(@as(LuaInteger, 10), lua.toInteger(2));
    try std.testing.expectEqual(@as(LuaInteger, 20), lua.toInteger(3));

    lua.pushInteger(40);
    lua.insert(2); // [30, 40, 10, 20]
    try std.testing.expectEqual(@as(LuaInteger, 40), lua.toInteger(2));

    lua.pushInteger(99);
    lua.replace(1); // [99, 40, 10, 20]
    try std.testing.expectEqual(@as(LuaInteger, 99), lua.toInteger(1));

    const co = lua.newThread();
    try std.testing.expect(lua.toThread(-1) != null);
    lua.pop(1);
    lua.xMove(&co, 2);
    try std.testing.expectEqual(@as(i32, 2), co.getTop());
    try std.testing.expectEqual(@as(LuaInteger, 20), co.toInteger(2));
    try co.resetThread();

    lua.setTop(0);
    try std.testing.expectEqual(@as(i32, 0), lua.getTop());
}

test "arith, compare, strings, tables, and uservalues" {
    var lua: State = .{ .gpa = std.testing.allocator };
    try lua.new(0);
    defer lua.close();

    // Arithmetic & bitwise ops
    lua.pushInteger(0b1100);
    lua.pushInteger(0b1010);
    lua.arith(.band);
    try std.testing.expectEqual(@as(LuaInteger, 0b1000), lua.toInteger(-1));

    lua.pushInteger(0b0011);
    lua.arith(.bor);
    try std.testing.expectEqual(@as(LuaInteger, 0b1011), lua.toInteger(-1));

    lua.pushInteger(0b1111);
    lua.arith(.bxor);
    try std.testing.expectEqual(@as(LuaInteger, 0b0100), lua.toInteger(-1));

    lua.pushInteger(2);
    lua.arith(.shl);
    try std.testing.expectEqual(@as(LuaInteger, 16), lua.toInteger(-1));

    lua.pushInteger(1);
    lua.arith(.shr);
    try std.testing.expectEqual(@as(LuaInteger, 8), lua.toInteger(-1));

    lua.arith(.bnot);
    try std.testing.expectEqual(@as(LuaInteger, ~@as(LuaInteger, 8)), lua.toInteger(-1));
    lua.pop(1);

    // Compare
    lua.pushInteger(5);
    lua.pushInteger(10);
    try std.testing.expect(lua.compare(-2, -1, .lt));
    try std.testing.expect(lua.compare(-2, -1, .le));
    try std.testing.expect(!lua.compare(-2, -1, .eq));
    lua.pop(2);

    // String & number helpers
    try std.testing.expectEqualStrings("number", lua.typeName(.number));
    lua.pushNumber(42.5);
    try std.testing.expectEqualStrings("number", lua.LtypeName(-1));
    var num_buf: [N2SBUFFSZ]u8 = undefined;
    try std.testing.expectEqualStrings("42.5", lua.numberToCString(-1, &num_buf).?);
    lua.pop(1);

    try std.testing.expect(lua.stringToNumber("123") > 0);
    try std.testing.expectEqual(@as(LuaInteger, 123), lua.toInteger(-1));
    lua.pop(1);

    const ext = lua.pushExternalString("external", null, null);
    try std.testing.expectEqualStrings("external", ext);
    _ = lua.pushString("-ok");
    lua.concat(2);
    try std.testing.expectEqualStrings("external-ok", lua.toLString(-1));
    lua.pop(1);

    // Tables, getI/setI, getTable, len/Llen
    lua.newTable();
    lua.pushInteger(111);
    lua.setI(-2, 1);
    try std.testing.expectEqual(Type.number, lua.getI(-1, 1));
    try std.testing.expectEqual(@as(LuaInteger, 111), lua.toInteger(-1));
    lua.pop(1);

    lua.pushInteger(1);
    try std.testing.expectEqual(Type.number, lua.getTable(-2));
    lua.pop(1);

    lua.len(-1);
    try std.testing.expectEqual(@as(LuaInteger, 1), lua.toInteger(-1));
    lua.pop(1);
    try std.testing.expectEqual(@as(LuaInteger, 1), lua.Llen(-1));
    lua.pop(1);

    // Userdata uservalues
    _ = lua.newUserdataUv(@sizeOf(u64), 2);
    _ = lua.pushString("uv1");
    try std.testing.expect(lua.setUservalue(-2));
    _ = lua.pushString("uv2");
    try std.testing.expect(lua.setIUservalue(-2, 2));
    try std.testing.expectEqual(Type.string, lua.getUservalue(-1));
    try std.testing.expectEqualStrings("uv1", lua.toLString(-1));
    lua.pop(1);
    try std.testing.expectEqual(Type.string, lua.getIUservalue(-1, 2));
    try std.testing.expectEqualStrings("uv2", lua.toLString(-1));
    lua.pop(2);
}

test "coroutines, warnings, selected libs, and toClose" {
    var lua: State = .{ .gpa = std.testing.allocator };
    try lua.new(0);
    defer lua.close();

    lua.openSelectedLibs(.{ .base = true, .coroutine = true }, .{ .math = true });
    try std.testing.expectEqual(Type.function, lua.getGlobal("assert"));
    lua.pop(1);

    // Warnings
    const WarnCtx = struct {
        called: bool = false,
        fn onWarn(ud: ?*anyopaque, _: [*c]const u8, _: c_int) callconv(.c) void {
            const self: *@This() = @ptrCast(@alignCast(ud.?));
            self.called = true;
        }
    };
    var warn_ctx: WarnCtx = .{};
    lua.setWarnf(WarnCtx.onWarn, &warn_ctx);
    lua.warning("test warning", false);
    try std.testing.expect(warn_ctx.called);

    // Coroutine yield & resumeThread
    const co = lua.newThread();
    try co.loadString("coroutine.yield(10, 20); return 30");
    var nres: i32 = 0;
    try std.testing.expectEqual(Status.yield, try co.resumeThread(&lua, 0, &nres));
    try std.testing.expectEqual(@as(i32, 2), nres);
    try std.testing.expectEqual(Status.yield, co.status());
    try std.testing.expectEqual(@as(LuaInteger, 10), co.toInteger(1));
    try std.testing.expectEqual(@as(LuaInteger, 20), co.toInteger(2));
    co.pop(nres);

    try std.testing.expectEqual(Status.ok, try co.resumeThread(&lua, 0, &nres));
    try std.testing.expectEqual(@as(i32, 1), nres);
    try std.testing.expectEqual(@as(LuaInteger, 30), co.toInteger(1));
    try co.closeThread(&lua);
    lua.pop(1);

    // toClose & closeSlot
    const CloseCtx = struct {
        closed: bool = false,
        fn onClose(s: ?*LuaState) callconv(.c) c_int {
            const l: State = .{ .inner = s.? };
            const ctx = l.toUserdataT(@This(), l.upvalueIndex(1)) catch unreachable;
            ctx.closed = true;
            return 0;
        }
    };
    var close_ctx: CloseCtx = .{};
    lua.newTable();
    lua.newTable();
    lua.pushLightUserdata(&close_ctx);
    lua.pushCClosure(CloseCtx.onClose, 1);
    lua.setField(-2, "__close");
    lua.setMetatable(-2);
    const slot = lua.getTop();
    lua.toClose(slot);
    lua.closeSlot(slot);
    try std.testing.expect(close_ctx.closed);
    lua.pop(1);
}

test "debug API" {
    var lua: State = .{ .gpa = std.testing.allocator };
    try lua.new(0);
    defer lua.close();
    lua.openLibs();

    const Hook = struct {
        var hits: usize = 0;
        fn onHook(_: ?*LuaState, _: [*c]Debug) callconv(.c) void {
            hits += 1;
        }
    };
    Hook.hits = 0;
    lua.setHook(Hook.onHook, .{ .line = true }, 0);
    try std.testing.expectEqual(@as(HookFn, Hook.onHook), lua.getHook());
    try std.testing.expect(lua.getHookMask().line);
    try std.testing.expectEqual(@as(i32, 0), lua.getHookCount());

    try lua.doString(
        \\local x = 1
        \\local function f() return x end
        \\local function g() return x end
        \\return f, g
    );
    try std.testing.expect(Hook.hits > 0);
    lua.setHook(null, .{}, 0);

    // Upvalues
    const up_name = lua.getUpvalue(-2, 1).?;
    try std.testing.expectEqualStrings("x", up_name);
    try std.testing.expectEqual(@as(LuaInteger, 1), lua.toInteger(-1));
    lua.pop(1);

    lua.pushInteger(77);
    try std.testing.expectEqualStrings("x", lua.setUpvalue(-3, 1).?);

    const id1 = lua.upvalueId(-2, 1);
    const id2 = lua.upvalueId(-1, 1);
    try std.testing.expect(id1 != null and id1 == id2);
    lua.upvalueJoin(-2, 1, -1, 1);

    // getInfo on function
    lua.pushValue(-2);
    var ar: Debug = std.mem.zeroes(Debug);
    try std.testing.expect(lua.getInfo(">u", &ar));
    try std.testing.expectEqual(@as(u8, 1), ar.nups);

    // getStack + getLocal + setLocal inside C callback
    const Inspector = struct {
        fn inspect(s: ?*LuaState) callconv(.c) c_int {
            const l: State = .{ .inner = s.? };
            var frame: Debug = std.mem.zeroes(Debug);
            if (!l.getStack(1, &frame)) return 0;
            const local_name = l.getLocal(&frame, 1) orelse return 0;
            _ = local_name;
            l.pop(1);
            l.pushInteger(555);
            _ = l.setLocal(&frame, 1);
            return 0;
        }
    };
    lua.register("inspect", Inspector.inspect);
    try std.testing.expectEqual(@as(?CFunction, Inspector.inspect), blk: {
        _ = lua.getGlobal("inspect");
        defer lua.pop(1);
        break :blk lua.toCFunction(-1);
    });
    try lua.doString(
        \\local v = 10
        \\inspect()
        \\assert(v == 555)
    );
}

test "auxiliary library and Buffer" {
    var lua: State = .{ .gpa = std.testing.allocator };
    try lua.new(0);
    defer lua.close();
    lua.openLibs();

    // gsub & getSubtable & pushGlobalTable & pushFail
    const replaced = lua.gsub("foo-bar-foo", "foo", "baz");
    try std.testing.expectEqualStrings("baz-bar-baz", replaced);
    lua.pop(1);

    lua.pushGlobalTable();
    try std.testing.expect(!lua.getSubtable(-1, "my_sub"));
    try std.testing.expect(lua.getSubtable(-2, "my_sub"));
    lua.pop(3);

    lua.pushFail();
    try std.testing.expect(lua.isNil(-1));
    lua.pop(1);

    // newLib / setFuncs / opt* / checkNumber / checkOption / getMetafield / callMeta / where
    const Lib = struct {
        fn sum(s: ?*LuaState) callconv(.c) c_int {
            const l: State = .{ .inner = s.? };
            l.LcheckStack(4, "stack");
            const a = l.checkNumber(1);
            const b = l.optNumber(2, 1.5);
            const c_val = l.optInteger(3, 2);
            const label = l.optString(4, "ok").?;
            const label2 = l.optLString(4, "ok").?;
            const mode = l.checkOption(5, "add", &.{ "add", "sub", null });
            l.argCheck(std.mem.eql(u8, label, label2), 4, "mismatch");
            l.argExpected(mode == 0, 5, "add");
            l.where(1);
            l.pop(1);
            l.pushNumber(a + b + @as(LuaNumber, @floatFromInt(c_val)));
            return 1;
        }
    };
    const funcs = [_]Reg{
        .{ .name = "sum", .func = Lib.sum },
        .{ .name = "placeholder", .func = null },
    };
    lua.newLib(&funcs);
    lua.setGlobal("mylib");
    try lua.doString("assert(mylib.sum(10) == 13.5); assert(mylib.placeholder == false)");

    // call (unprotected)
    _ = lua.getGlobal("mylib");
    _ = lua.getField(-1, "sum");
    lua.pushNumber(2.0);
    lua.call(1, 1);
    try std.testing.expectEqual(@as(LuaNumber, 5.5), lua.toNumber(-1));
    lua.pop(2);

    // getMetafield & callMeta
    lua.newTable();
    lua.newTable();
    const Meta = struct {
        fn toStr(s: ?*LuaState) callconv(.c) c_int {
            const l: State = .{ .inner = s.? };
            _ = l.pushString("meta-ok");
            return 1;
        }
    };
    lua.pushCFunction(Meta.toStr);
    lua.setField(-2, "__tostring");
    lua.setMetatable(-2);
    try std.testing.expectEqual(Type.function, lua.getMetafield(-1, "__tostring"));
    lua.pop(1);
    try std.testing.expect(lua.callMeta(-1, "__tostring"));
    try std.testing.expectEqualStrings("meta-ok", lua.toLString(-1));
    lua.pop(2);

    // fileResult & execResult
    const fr = lua.fileResult(true, null);
    try std.testing.expectEqual(@as(i32, 1), fr);
    lua.pop(fr);
    const er = lua.execResult(0);
    try std.testing.expect(er >= 1);
    lua.pop(er);

    // Buffer
    var buf: Buffer = .{};
    buf.init(&lua);
    buf.addString("hello");
    buf.addChar(' ');
    buf.addLString("world!!");
    buf.sub(1);
    buf.addGsub(" [x]", "x", "y");
    const scratch = buf.prepSize(3);
    @memcpy(scratch, "123");
    buf.addSize(3);
    _ = lua.pushString("!");
    buf.addValue();
    try std.testing.expectEqualStrings("hello world! [y]123!", buf.slice());
    try std.testing.expectEqual(@as(usize, 20), buf.len());
    buf.pushResult();
    try std.testing.expectEqualStrings("hello world! [y]123!", lua.toLString(-1));
    lua.pop(1);

    var buf2: Buffer = .{};
    const area = buf2.initSize(&lua, 4);
    @memcpy(area, "abcd");
    buf2.pushResultSize(4);
    try std.testing.expectEqualStrings("abcd", lua.toLString(-1));
    lua.pop(1);
}

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(State);
    std.testing.refAllDecls(Buffer);
    std.testing.refAllDecls(Libs);
    std.testing.refAllDecls(HookMask);
}
