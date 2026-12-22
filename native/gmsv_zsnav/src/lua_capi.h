#pragma once
#include <dlfcn.h>
#include <link.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// Runtime-resolved standard Lua 5.1 / LuaJIT 2.1 C API.
// GMod x86-64 Linux SRCDS loads `bin/linux64/lua_shared.so` with RTLD_LOCAL,
// so binary modules cannot rely on implicit global symbol resolution.
// Using dl_iterate_phdr + dlopen(path, RTLD_LAZY | RTLD_NOLOAD) + dlsym
// resolves every standard lua_* symbol cleanly with zero hardcoded paths and
// zero dependence on private ILuaBase struct offsets.

struct lua_State;

typedef double lua_Number;
typedef ptrdiff_t lua_Integer;
typedef int (*lua_CFunction)(lua_State* L);

static constexpr int LUA_REGISTRYINDEX = -10000;
static constexpr int LUA_ENVIRONINDEX  = -10001;
static constexpr int LUA_GLOBALSINDEX  = -10002;

static constexpr int LUA_TNONE          = -1;
static constexpr int LUA_TNIL           = 0;
static constexpr int LUA_TBOOLEAN       = 1;
static constexpr int LUA_TLIGHTUSERDATA = 2;
static constexpr int LUA_TNUMBER        = 3;
static constexpr int LUA_TSTRING        = 4;
static constexpr int LUA_TTABLE         = 5;
static constexpr int LUA_TFUNCTION      = 6;
static constexpr int LUA_TUSERDATA      = 7;
static constexpr int LUA_TTHREAD        = 8;

namespace zsnav_lua {

struct Api {
    int         (*gettop)(lua_State*) = nullptr;
    void        (*settop)(lua_State*, int) = nullptr;
    void        (*pushvalue)(lua_State*, int) = nullptr;
    int         (*type)(lua_State*, int) = nullptr;
    int         (*isnumber)(lua_State*, int) = nullptr;
    int         (*isstring)(lua_State*, int) = nullptr;
    lua_Number  (*tonumber)(lua_State*, int) = nullptr;
    lua_Integer (*tointeger)(lua_State*, int) = nullptr;
    int         (*toboolean)(lua_State*, int) = nullptr;
    const char* (*tolstring)(lua_State*, int, size_t*) = nullptr;
    void        (*pushnil)(lua_State*) = nullptr;
    void        (*pushnumber)(lua_State*, lua_Number) = nullptr;
    void        (*pushinteger)(lua_State*, lua_Integer) = nullptr;
    void        (*pushlstring)(lua_State*, const char*, size_t) = nullptr;
    void        (*pushstring)(lua_State*, const char*) = nullptr;
    void        (*pushcclosure)(lua_State*, lua_CFunction, int) = nullptr;
    void        (*pushboolean)(lua_State*, int) = nullptr;
    void        (*createtable)(lua_State*, int, int) = nullptr;
    void        (*getfield)(lua_State*, int, const char*) = nullptr;
    void        (*setfield)(lua_State*, int, const char*) = nullptr;
    void        (*rawgeti)(lua_State*, int, int) = nullptr;
    void        (*rawseti)(lua_State*, int, int) = nullptr;
    bool resolved = false;
};

inline Api& api() {
    static Api instance;
    return instance;
}

struct PhdrFindCtx {
    char matchedPath[1024];
    bool found;
};

inline int findLuaSharedCb(struct dl_phdr_info* info, size_t, void* data) {
    if (!info || !info->dlpi_name || !info->dlpi_name[0]) return 0;
    const char* name = info->dlpi_name;
    const size_t len = strlen(name);
    const char* suffix = "lua_shared.so";
    const size_t slen = strlen(suffix);
    if (len >= slen && strcmp(name + len - slen, suffix) == 0) {
        auto* ctx = static_cast<PhdrFindCtx*>(data);
        if (len < sizeof(ctx->matchedPath)) {
            memcpy(ctx->matchedPath, name, len + 1);
            ctx->found = true;
            return 1;
        }
    }
    return 0;
}

inline bool resolveApi() {
    Api& a = api();
    if (a.resolved) return true;

    void* handle = nullptr;
    PhdrFindCtx ctx {{}, false};
    dl_iterate_phdr(findLuaSharedCb, &ctx);
    if (ctx.found) {
        handle = dlopen(ctx.matchedPath, RTLD_LAZY | RTLD_NOLOAD);
    }
    if (!handle) {
        handle = dlopen("lua_shared.so", RTLD_LAZY | RTLD_NOLOAD);
    }
    if (!handle) {
        // Fallback for standalone luajit / statically linked host
        handle = RTLD_DEFAULT;
    }

    auto loadSym = [handle](auto& fnPtr, const char* sym) -> bool {
        void* p = dlsym(handle, sym);
        if (!p) return false;
        fnPtr = reinterpret_cast<decltype(fnPtr)>(p);
        return true;
    };

    bool ok = true;
    ok = ok && loadSym(a.gettop, "lua_gettop");
    ok = ok && loadSym(a.settop, "lua_settop");
    ok = ok && loadSym(a.pushvalue, "lua_pushvalue");
    ok = ok && loadSym(a.type, "lua_type");
    ok = ok && loadSym(a.isnumber, "lua_isnumber");
    ok = ok && loadSym(a.isstring, "lua_isstring");
    ok = ok && loadSym(a.tonumber, "lua_tonumber");
    ok = ok && loadSym(a.tointeger, "lua_tointeger");
    ok = ok && loadSym(a.toboolean, "lua_toboolean");
    ok = ok && loadSym(a.tolstring, "lua_tolstring");
    ok = ok && loadSym(a.pushnil, "lua_pushnil");
    ok = ok && loadSym(a.pushnumber, "lua_pushnumber");
    ok = ok && loadSym(a.pushinteger, "lua_pushinteger");
    ok = ok && loadSym(a.pushlstring, "lua_pushlstring");
    ok = ok && loadSym(a.pushstring, "lua_pushstring");
    ok = ok && loadSym(a.pushcclosure, "lua_pushcclosure");
    ok = ok && loadSym(a.pushboolean, "lua_pushboolean");
    ok = ok && loadSym(a.createtable, "lua_createtable");
    ok = ok && loadSym(a.getfield, "lua_getfield");
    ok = ok && loadSym(a.setfield, "lua_setfield");
    ok = ok && loadSym(a.rawgeti, "lua_rawgeti");
    ok = ok && loadSym(a.rawseti, "lua_rawseti");

    a.resolved = ok;
    return ok;
}

} // namespace zsnav_lua

inline int lua_gettop(lua_State* L) { return zsnav_lua::api().gettop(L); }
inline void lua_settop(lua_State* L, int idx) { zsnav_lua::api().settop(L, idx); }
inline void lua_pushvalue(lua_State* L, int idx) { zsnav_lua::api().pushvalue(L, idx); }
inline int lua_type(lua_State* L, int idx) { return zsnav_lua::api().type(L, idx); }
inline int lua_isnumber(lua_State* L, int idx) { return zsnav_lua::api().isnumber(L, idx); }
inline int lua_isstring(lua_State* L, int idx) { return zsnav_lua::api().isstring(L, idx); }
inline lua_Number lua_tonumber(lua_State* L, int idx) { return zsnav_lua::api().tonumber(L, idx); }
inline lua_Integer lua_tointeger(lua_State* L, int idx) { return zsnav_lua::api().tointeger(L, idx); }
inline int lua_toboolean(lua_State* L, int idx) { return zsnav_lua::api().toboolean(L, idx); }
inline const char* lua_tolstring(lua_State* L, int idx, size_t* len) { return zsnav_lua::api().tolstring(L, idx, len); }
inline void lua_pushnil(lua_State* L) { zsnav_lua::api().pushnil(L); }
inline void lua_pushnumber(lua_State* L, lua_Number n) { zsnav_lua::api().pushnumber(L, n); }
inline void lua_pushinteger(lua_State* L, lua_Integer n) { zsnav_lua::api().pushinteger(L, n); }
inline void lua_pushlstring(lua_State* L, const char* s, size_t l) { zsnav_lua::api().pushlstring(L, s, l); }
inline void lua_pushstring(lua_State* L, const char* s) { zsnav_lua::api().pushstring(L, s); }
inline void lua_pushcclosure(lua_State* L, lua_CFunction fn, int n) { zsnav_lua::api().pushcclosure(L, fn, n); }
inline void lua_pushboolean(lua_State* L, int b) { zsnav_lua::api().pushboolean(L, b); }
inline void lua_createtable(lua_State* L, int narr, int nrec) { zsnav_lua::api().createtable(L, narr, nrec); }
inline void lua_getfield(lua_State* L, int idx, const char* k) { zsnav_lua::api().getfield(L, idx, k); }
inline void lua_setfield(lua_State* L, int idx, const char* k) { zsnav_lua::api().setfield(L, idx, k); }
inline void lua_rawgeti(lua_State* L, int idx, int n) { zsnav_lua::api().rawgeti(L, idx, n); }
inline void lua_rawseti(lua_State* L, int idx, int n) { zsnav_lua::api().rawseti(L, idx, n); }

inline void lua_pop(lua_State* L, int n) { lua_settop(L, -(n)-1); }
inline void lua_pushcfunction(lua_State* L, lua_CFunction f) { lua_pushcclosure(L, f, 0); }
inline bool lua_istable(lua_State* L, int idx) { return lua_type(L, idx) == LUA_TTABLE; }
inline bool lua_isnil(lua_State* L, int idx) { return lua_type(L, idx) == LUA_TNIL; }
inline const char* lua_tostring(lua_State* L, int idx) { return lua_tolstring(L, idx, nullptr); }
