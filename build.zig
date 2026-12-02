const std = @import("std");
const zon = @import("build.zig.zon");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lua_dep = b.dependency("lua", .{});
    const lua_headers = lua_dep.path("src/");

    const no_gestures = b.option(bool, "no_gestures", "Build without libinput touchpad gestures (implied on BSD targets)") orelse false;
    const gestures = !no_gestures and !isBsd(target.result.os.tag);

    const lua = buildLua(b, lua_dep, target, optimize);

    const exe_options = b.addOptions();
    exe_options.addOption([]const u8, "version", zon.version);
    exe_options.addOption(bool, "gestures", gestures);

    const exe = addOxwm(b, target, optimize, lua, lua_headers, exe_options, gestures);
    b.installArtifact(exe);

    const bsd_options = b.addOptions();
    bsd_options.addOption([]const u8, "version", zon.version);
    bsd_options.addOption(bool, "gestures", false);
    const bsd_exe = addOxwm(b, target, optimize, lua, lua_headers, bsd_options, false);
    const bsd_install = b.addInstallArtifact(bsd_exe, .{});
    for ([_][]const u8{ "openbsd", "freebsd", "netbsd", "bsd" }) |name| {
        const bsd_step = b.step(name, "Build oxwm without linux-isms (libinput gestures)");
        bsd_step.dependOn(&bsd_install.step);
    }

    const run_step = b.step("run", "Run oxwm");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const clean_step = b.step("clean", "Remove build artifacts");
    clean_step.dependOn(&b.addSystemCommand(&.{ "rm", "-rf", "zig-out", ".zig-cache" }).step);
}

fn isBsd(tag: std.Target.Os.Tag) bool {
    return switch (tag) {
        .freebsd, .openbsd, .netbsd, .dragonfly => true,
        else => false,
    };
}

fn addOxwm(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    lua: *std.Build.Step.Compile,
    lua_headers: std.Build.LazyPath,
    options: *std.Build.Step.Options,
    gestures: bool,
) *std.Build.Step.Compile {
    const exe = b.addExecutable(.{
        .name = "oxwm",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });

    exe.root_module.addOptions("build_options", options);
    exe.root_module.addAnonymousImport("templates/config.lua", .{
        .root_source_file = b.path("templates/config.lua"),
    });

    exe.use_lld = false;
    addCImports(b, exe.root_module, target, optimize, lua_headers, gestures);

    exe.root_module.linkLibrary(lua);
    exe.root_module.linkSystemLibrary("X11", .{});
    exe.root_module.linkSystemLibrary("Xinerama", .{});
    exe.root_module.linkSystemLibrary("Xft", .{});
    exe.root_module.linkSystemLibrary("fontconfig", .{});
    if (gestures) {
        exe.root_module.linkSystemLibrary("libinput", .{});
        exe.root_module.linkSystemLibrary("libudev", .{});
    }
    return exe;
}

fn translateC(
    b: *std.Build,
    header: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    include: ?std.Build.LazyPath,
    system_libs: []const []const u8,
) *std.Build.Module {
    const tc = b.addTranslateC(.{
        .root_source_file = b.path(header),
        .target = target,
        .optimize = optimize,
    });
    if (include) |path| tc.addIncludePath(path);
    for (system_libs) |lib| tc.linkSystemLibrary(lib, .{});
    return tc.createModule();
}

fn addCImports(
    b: *std.Build,
    module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    lua_headers: std.Build.LazyPath,
    gestures: bool,
) void {
    module.addImport("c_x11", translateC(b, "src/c/x11.h", target, optimize, null, &.{ "X11", "Xinerama", "Xft", "fontconfig" }));
    module.addImport("c_lua", translateC(b, "src/c/lua.h", target, optimize, lua_headers, &.{}));
    module.addImport("c_time", translateC(b, "src/c/time.h", target, optimize, null, &.{}));
    module.addImport("c_libinput", if (gestures)
        translateC(b, "src/c/libinput.h", target, optimize, null, &.{ "libinput", "libudev" })
    else
        b.createModule(.{ .root_source_file = b.path("src/c/no_libinput.zig") }));
}

fn buildLua(
        b: *std.Build,
        lua_dep: *std.Build.Dependency,
        target: std.Build.ResolvedTarget,
        optimize: std.builtin.OptimizeMode
    ) *std.Build.Step.Compile {
    const lua_src = lua_dep;
    const lua = b.addLibrary(.{
        .name = "lua",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    lua.root_module.addIncludePath(lua_src.path("src/"));
    lua.root_module.addCSourceFiles(.{
        .root = lua_src.path("src/"),
        .files = &.{
            "lapi.c",
            "lauxlib.c",
            "lbaselib.c",
            "lcode.c",
            "lcorolib.c",
            "lctype.c",
            "ldblib.c",
            "ldebug.c",
            "ldo.c",
            "ldump.c",
            "lfunc.c",
            "lgc.c",
            "linit.c",
            "liolib.c",
            "llex.c",
            "lmathlib.c",
            "lmem.c",
            "loadlib.c",
            "lobject.c",
            "lopcodes.c",
            "loslib.c",
            "lparser.c",
            "lstate.c",
            "lstring.c",
            "lstrlib.c",
            "ltable.c",
            "ltablib.c",
            "ltm.c",
            "lundump.c",
            "lutf8lib.c",
            "lvm.c",
            "lzio.c",
        },
    });
    lua.installHeader(lua_src.path("src/lua.h"), "lua.h");
    lua.installHeader(lua_src.path("src/lualib.h"), "lualib.h");
    lua.installHeader(lua_src.path("src/lauxlib.h"), "lauxlib.h");
    lua.installHeader(lua_src.path("src/luaconf.h"), "luaconf.h");

    return lua;
}
