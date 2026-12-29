#include "lua_capi.h"
#include "nav_engine.h"

#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <vector>

namespace {

std::unique_ptr<zsnav::NavEngine> g_engine;

zsnav::NavEngine& getEngine() {
    if (!g_engine) {
        g_engine = std::make_unique<zsnav::NavEngine>();
    }
    return *g_engine;
}

float readOptFloatField(lua_State* L, int tblIdx, const char* key, float defVal) {
    lua_getfield(L, tblIdx, key);
    float val = lua_isnumber(L, -1) ? static_cast<float>(lua_tonumber(L, -1)) : defVal;
    lua_pop(L, 1);
    return val;
}

int readOptIntField(lua_State* L, int tblIdx, const char* key, int defVal) {
    lua_getfield(L, tblIdx, key);
    int val = lua_isnumber(L, -1) ? static_cast<int>(lua_tointeger(L, -1)) : defVal;
    lua_pop(L, 1);
    return val;
}

int l_Version(lua_State* L) {
    lua_pushstring(L, "0.2.0-recast-linux64");
    return 1;
}

int l_IsReady(lua_State* L) {
    lua_pushboolean(L, (g_engine && g_engine->isReady()) ? 1 : 0);
    return 1;
}

// zsnav.LoadMapAsync(mapName, bspPath, cachePath [, optsTable])
int l_LoadMapAsync(lua_State* L) {
    const char* mapName = lua_tostring(L, 1);
    const char* bspPath = lua_tostring(L, 2);
    const char* cachePath = lua_isstring(L, 3) ? lua_tostring(L, 3) : "";
    if (!mapName || !bspPath) {
        lua_pushboolean(L, 0);
        lua_pushstring(L, "expected (mapName, bspPath, [cachePath, opts])");
        return 2;
    }

    zsnav::BuildConfig cfg;
    if (lua_istable(L, 4)) {
        cfg.cellSize = readOptFloatField(L, 4, "cellSize", cfg.cellSize);
        cfg.cellHeight = readOptFloatField(L, 4, "cellHeight", cfg.cellHeight);
        cfg.tileSize = readOptIntField(L, 4, "tileSize", cfg.tileSize);
        cfg.agentHeight = readOptFloatField(L, 4, "agentHeight", cfg.agentHeight);
        cfg.agentRadius = readOptFloatField(L, 4, "agentRadius", cfg.agentRadius);
        cfg.agentMaxClimb = readOptFloatField(L, 4, "agentMaxClimb", cfg.agentMaxClimb);
        cfg.agentMaxSlope = readOptFloatField(L, 4, "agentMaxSlope", cfg.agentMaxSlope);
        cfg.maxObstacles = readOptIntField(L, 4, "maxObstacles", cfg.maxObstacles);
        cfg.maxLayersPerTile = readOptIntField(L, 4, "maxLayersPerTile", cfg.maxLayersPerTile);

        if (!std::isfinite(cfg.cellSize) || cfg.cellSize <= 0.0f ||
            !std::isfinite(cfg.cellHeight) || cfg.cellHeight <= 0.0f ||
            !std::isfinite(cfg.agentHeight) || cfg.agentHeight <= 0.0f ||
            !std::isfinite(cfg.agentRadius) || cfg.agentRadius < 0.0f ||
            !std::isfinite(cfg.agentMaxClimb) || cfg.agentMaxClimb < 0.0f ||
            !std::isfinite(cfg.agentMaxSlope) || cfg.agentMaxSlope <= 0.0f ||
            cfg.tileSize < 16 || cfg.maxObstacles < 16 || cfg.maxLayersPerTile < 2) {
            lua_pushboolean(L, 0);
            lua_pushstring(L, "invalid BuildConfig parameter");
            return 2;
        }
        const int walkableRadius = static_cast<int>(std::ceil(cfg.agentRadius / std::clamp(cfg.cellSize, 1.0f, 64.0f)));
        const int borderSize = walkableRadius + 3;
        if (cfg.tileSize + borderSize * 2 > 255) {
            lua_pushboolean(L, 0);
            lua_pushstring(L, "tileSize + 2*borderSize must be <= 255");
            return 2;
        }
    }

    bool ok = getEngine().loadMapAsync(mapName, bspPath, cachePath ? cachePath : "", cfg);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

int l_GetState(lua_State* L) {
    auto st = getEngine().getStatus();
    lua_createtable(L, 0, 10);

    lua_pushstring(L, st.status.c_str()); lua_setfield(L, -2, "status");
    lua_pushstring(L, st.mapName.c_str()); lua_setfield(L, -2, "map");
    lua_pushstring(L, st.error.c_str()); lua_setfield(L, -2, "error");
    lua_pushinteger(L, st.tileCount); lua_setfield(L, -2, "tiles");
    lua_pushinteger(L, st.polyCount); lua_setfield(L, -2, "polys");
    lua_pushinteger(L, st.vertCount); lua_setfield(L, -2, "verts");
    lua_pushnumber(L, st.buildMs); lua_setfield(L, -2, "buildMs");
    lua_pushboolean(L, st.fromCache ? 1 : 0); lua_setfield(L, -2, "fromCache");
    lua_pushnumber(L, static_cast<double>(st.memBytes)); lua_setfield(L, -2, "memBytes");
    lua_pushinteger(L, st.obstacleCount); lua_setfield(L, -2, "obstacles");
    return 1;
}

int l_Poll(lua_State* L) {
    if (!g_engine) {
        lua_pushnil(L);
        return 1;
    }
    zsnav::PollEvent ev;
    if (!g_engine->pollEvent(ev)) {
        lua_pushnil(L);
        return 1;
    }
    lua_createtable(L, 0, 7);
    lua_pushstring(L, ev.type.c_str()); lua_setfield(L, -2, "type");
    lua_pushstring(L, ev.mapName.c_str()); lua_setfield(L, -2, "map");
    lua_pushstring(L, ev.error.c_str()); lua_setfield(L, -2, "error");
    lua_pushnumber(L, ev.buildMs); lua_setfield(L, -2, "buildMs");
    lua_pushinteger(L, ev.tileCount); lua_setfield(L, -2, "tiles");
    lua_pushinteger(L, ev.polyCount); lua_setfield(L, -2, "polys");
    lua_pushboolean(L, ev.fromCache ? 1 : 0); lua_setfield(L, -2, "fromCache");
    return 1;
}

// zsnav.FindNearestPoint(x, y, z [, extX, extY, extZ]) -> ok, nx, ny, nz, polyRef
int l_FindNearestPoint(lua_State* L) {
    if (!g_engine || lua_gettop(L) < 3) {
        lua_pushboolean(L, 0);
        return 1;
    }
    float sx = static_cast<float>(lua_tonumber(L, 1));
    float sy = static_cast<float>(lua_tonumber(L, 2));
    float sz = static_cast<float>(lua_tonumber(L, 3));
    float ex = lua_isnumber(L, 4) ? static_cast<float>(lua_tonumber(L, 4)) : 128.0f;
    float ey = lua_isnumber(L, 5) ? static_cast<float>(lua_tonumber(L, 5)) : 128.0f;
    float ez = lua_isnumber(L, 6) ? static_cast<float>(lua_tonumber(L, 6)) : 192.0f;

    zsnav::Vec3Point pt {};
    uint32_t ref = 0;
    if (!g_engine->findNearestPoint(sx, sy, sz, ex, ey, ez, pt, ref)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, 1);
    lua_pushnumber(L, pt.x);
    lua_pushnumber(L, pt.y);
    lua_pushnumber(L, pt.z);
    lua_pushnumber(L, static_cast<double>(ref));
    return 5;
}

// zsnav.FindPath(sx, sy, sz, ex, ey, ez [, maxPoints]) -> { {x,y,z}, ... }, isPartial  OR  nil, err
int l_FindPath(lua_State* L) {
    if (!g_engine || lua_gettop(L) < 6) {
        lua_pushnil(L);
        lua_pushstring(L, "expected 6 coordinates");
        return 2;
    }
    float sx = static_cast<float>(lua_tonumber(L, 1));
    float sy = static_cast<float>(lua_tonumber(L, 2));
    float sz = static_cast<float>(lua_tonumber(L, 3));
    float ex = static_cast<float>(lua_tonumber(L, 4));
    float ey = static_cast<float>(lua_tonumber(L, 5));
    float ez = static_cast<float>(lua_tonumber(L, 6));
    int maxPts = lua_isnumber(L, 7) ? static_cast<int>(lua_tointeger(L, 7)) : 64;

    std::vector<zsnav::Vec3Point> path;
    bool isPartial = false;
    std::string err;
    if (!g_engine->findPath(sx, sy, sz, ex, ey, ez, maxPts, path, isPartial, err)) {
        lua_pushnil(L);
        lua_pushstring(L, err.c_str());
        return 2;
    }

    lua_createtable(L, static_cast<int>(path.size()), 0);
    for (size_t i = 0; i < path.size(); ++i) {
        lua_createtable(L, 3, 0);
        lua_pushnumber(L, path[i].x); lua_rawseti(L, -2, 1);
        lua_pushnumber(L, path[i].y); lua_rawseti(L, -2, 2);
        lua_pushnumber(L, path[i].z); lua_rawseti(L, -2, 3);
        lua_rawseti(L, -2, static_cast<int>(i + 1));
    }
    lua_pushboolean(L, isPartial ? 1 : 0);
    return 2;
}

// zsnav.Raycast(sx, sy, sz, ex, ey, ez) -> ok, t, hx, hy, hz
int l_Raycast(lua_State* L) {
    if (!g_engine || lua_gettop(L) < 6) {
        lua_pushboolean(L, 0);
        return 1;
    }
    float sx = static_cast<float>(lua_tonumber(L, 1));
    float sy = static_cast<float>(lua_tonumber(L, 2));
    float sz = static_cast<float>(lua_tonumber(L, 3));
    float ex = static_cast<float>(lua_tonumber(L, 4));
    float ey = static_cast<float>(lua_tonumber(L, 5));
    float ez = static_cast<float>(lua_tonumber(L, 6));

    float t = 0.0f;
    zsnav::Vec3Point hit {};
    if (!g_engine->raycast(sx, sy, sz, ex, ey, ez, t, hit)) {
        lua_pushboolean(L, 0);
        return 1;
    }
    lua_pushboolean(L, 1);
    lua_pushnumber(L, t);
    lua_pushnumber(L, hit.x);
    lua_pushnumber(L, hit.y);
    lua_pushnumber(L, hit.z);
    return 5;
}

// zsnav.AddObstacle(id, cx, cy, cz, hx, hy, hz [, yawDeg])
int l_AddObstacle(lua_State* L) {
    if (lua_gettop(L) < 7) {
        lua_pushboolean(L, 0);
        return 1;
    }
    int id = static_cast<int>(lua_tointeger(L, 1));
    float cx = static_cast<float>(lua_tonumber(L, 2));
    float cy = static_cast<float>(lua_tonumber(L, 3));
    float cz = static_cast<float>(lua_tonumber(L, 4));
    float hx = static_cast<float>(lua_tonumber(L, 5));
    float hy = static_cast<float>(lua_tonumber(L, 6));
    float hz = static_cast<float>(lua_tonumber(L, 7));
    float yaw = lua_isnumber(L, 8) ? static_cast<float>(lua_tonumber(L, 8)) : 0.0f;
    bool ok = getEngine().queueAddObstacle(id, cx, cy, cz, hx, hy, hz, yaw);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

int l_RemoveObstacle(lua_State* L) {
    if (lua_gettop(L) < 1) {
        lua_pushboolean(L, 0);
        return 1;
    }
    int id = static_cast<int>(lua_tointeger(L, 1));
    bool ok = getEngine().queueRemoveObstacle(id);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

int l_ClearObstacles(lua_State* L) {
    bool ok = getEngine().queueClearObstacles();
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// zsnav.GetDebugTris(cx, cy, cz [, radius, maxTris]) -> { {x1,y1,z1, x2,y2,z2, x3,y3,z3}, ... }
int l_GetDebugTris(lua_State* L) {
    if (!g_engine || lua_gettop(L) < 3) {
        lua_createtable(L, 0, 0);
        return 1;
    }
    float cx = static_cast<float>(lua_tonumber(L, 1));
    float cy = static_cast<float>(lua_tonumber(L, 2));
    float cz = static_cast<float>(lua_tonumber(L, 3));
    float radius = lua_isnumber(L, 4) ? static_cast<float>(lua_tonumber(L, 4)) : 900.0f;
    int maxTris = lua_isnumber(L, 5) ? static_cast<int>(lua_tointeger(L, 5)) : 320;

    std::vector<zsnav::DebugTri> tris;
    g_engine->getDebugTris(cx, cy, cz, radius, maxTris, tris);

    lua_createtable(L, static_cast<int>(tris.size()), 0);
    for (size_t i = 0; i < tris.size(); ++i) {
        const auto& t = tris[i];
        lua_createtable(L, 9, 0);
        lua_pushnumber(L, t.x1); lua_rawseti(L, -2, 1);
        lua_pushnumber(L, t.y1); lua_rawseti(L, -2, 2);
        lua_pushnumber(L, t.z1); lua_rawseti(L, -2, 3);
        lua_pushnumber(L, t.x2); lua_rawseti(L, -2, 4);
        lua_pushnumber(L, t.y2); lua_rawseti(L, -2, 5);
        lua_pushnumber(L, t.z2); lua_rawseti(L, -2, 6);
        lua_pushnumber(L, t.x3); lua_rawseti(L, -2, 7);
        lua_pushnumber(L, t.y3); lua_rawseti(L, -2, 8);
        lua_pushnumber(L, t.z3); lua_rawseti(L, -2, 9);
        lua_rawseti(L, -2, static_cast<int>(i + 1));
    }
    return 1;
}

int l_Shutdown(lua_State* L) {
    if (g_engine) {
        g_engine->shutdown();
        g_engine.reset();
    }
    lua_pushboolean(L, 1);
    return 1;
}

int registerModule(lua_State* L) {
    if (!zsnav_lua::resolveApi()) {
        return 0;
    }
    getEngine().startWorker();

    lua_createtable(L, 0, 12);
    auto bind = [L](const char* name, lua_CFunction fn) {
        lua_pushcfunction(L, fn);
        lua_setfield(L, -2, name);
    };

    bind("Version", l_Version);
    bind("IsReady", l_IsReady);
    bind("LoadMapAsync", l_LoadMapAsync);
    bind("GetState", l_GetState);
    bind("Poll", l_Poll);
    bind("FindNearestPoint", l_FindNearestPoint);
    bind("FindPath", l_FindPath);
    bind("Raycast", l_Raycast);
    bind("GetDebugTris", l_GetDebugTris);
    bind("AddObstacle", l_AddObstacle);
    bind("RemoveObstacle", l_RemoveObstacle);
    bind("ClearObstacles", l_ClearObstacles);
    bind("Shutdown", l_Shutdown);

    // Register global `zsnav` table AND return it on the stack
    lua_pushvalue(L, -1);
    lua_setfield(L, LUA_GLOBALSINDEX, "zsnav");
    return 1;
}

} // namespace

extern "C" {

__attribute__((visibility("default")))
int gmod13_open(lua_State* L) {
    return registerModule(L);
}

__attribute__((visibility("default")))
int gmod13_close(lua_State* L) {
    (void)L;
    if (g_engine) {
        g_engine->shutdown();
        g_engine.reset();
    }
    return 0;
}

__attribute__((visibility("default")))
int luaopen_zsnav(lua_State* L) {
    return registerModule(L);
}

} // extern "C"
