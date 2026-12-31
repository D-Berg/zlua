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
const builting = @import("builtin");

const c = @import("c");
pub const LuaState = c.lua_State;
pub const REGISTRYINDEX: Idx = c.LUA_REGISTRYINDEX;

pub const LuaInteger = i64;
pub const LuaNumber = f64;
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
    /// Performs an arithmetic or bitwise operation over the two values (or one, in the case of negations)
    /// at the top of the stack, with the value on the top being the second operand,
    /// pops these values, and pushes the result of the operation.
    /// The function follows the semantics of the corresponding Lua operator (that is, it may call metamethods).
    pub fn arith(self: *const State, op: Op) void {
        c.lua_arith(self.inner, @backingInt(op));
    }

    /// Opens all standard Lua libraries into the given state.
    pub fn openLibs(self: *const State) void {
        c.luaL_openlibs(self.inner);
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

    pub fn pushString(self: *const State, str: [:0]const u8) [:0]const u8 {
        return std.mem.sliceTo(c.lua_pushstring(self.inner, str), 0);
    }

    pub fn pushfString(self: *const State, fmt: [:0]const u8, args: anytype) [:0]const u8 {
        return std.mem.sliceTo(@call(.auto, c.lua_pushfstring, .{ self.inner, fmt } ++ args), 0);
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
    pub fn pcallk(state: *const State, nargs: u32, nresults: i32, msgh: isize, ctx: isize, k: KFunction) !void {
        try checkError(c.lua_pcallk(
            state.inner,
            @as(c_int, @intCast(nargs)),
            @as(c_int, @intCast(nresults)),
            @as(c_int, @intCast(msgh)),
            ctx,
            @ptrCast(k),
        ));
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
        if (builting.mode == .debug) typed_ptr.* = undefined;
        return typed_ptr;
    }

    pub fn newUserdataSlice(self: *const State, T: type, n: usize) []T {
        var slice: []T = undefined;
        slice.ptr = @ptrCast(@alignCast(self.newUserdataUv(@sizeOf(T) * n, 1)));
        slice.len = n;
        if (builting.mode == .debug) @memset(slice, undefined);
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

    fn toLStringInner(state: *const State, index: Idx, len: ?*usize) [*:0]const u8 {
        return c.lua_tolstring(state.inner, index, len);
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
        var len: usize = 0;
        const ptr = self.toLStringInner(index, &len);
        var slice: []const u8 = undefined;
        slice.ptr = ptr;
        slice.len = len;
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

    pub fn getTop(self: *const State) i32 {
        return c.lua_gettop(self.inner);
    }

    ///Pops n elements from the stack.
    pub fn pop(self: *const State, n: i32) void {
        c.lua_pop(self.inner, n);
    }

    /// Removes the element at the given valid index,
    /// shifting down the elements above this index to fill the gap.
    /// This function cannot be called with a pseudo-index, because a pseudo-index is not an actual stack position.
    pub fn remove(self: *const State, idx: i32) void {
        c.lua_remove(self.inner, idx);
    }

    // =============== Auxiliary Library ======================================

    pub fn checkAny(self: *const State, arg: Idx) void {
        c.luaL_checkany(self.inner, arg);
    }

    pub fn checkInteger(self: *const State, index: Idx) LuaInteger {
        return c.luaL_checkinteger(self.inner, index);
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

    fn checkLStringInner(self: *const State, arg: Idx, len: ?*usize) [*:0]const u8 {
        return c.luaL_checklstring(self.inner, arg, len);
    }

    pub fn checkString(self: *const State, arg: Idx) [:0]const u8 {
        return std.mem.sliceTo(self.checkLStringInner(arg, null), 0);
    }

    pub fn checkLString(self: *const State, arg: Idx) []const u8 {
        var len: usize = undefined;
        const ptr = self.checkLStringInner(arg, &len);
        var slice: [:0]const u8 = undefined;
        slice.ptr = ptr;
        slice.len = len;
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
        var len: usize = 0;
        const ptr = c.luaL_tolstring(self.inner, index, &len);
        return ptr[0..len];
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
    // TODO: add more ops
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

test {
    _ = State;
}
