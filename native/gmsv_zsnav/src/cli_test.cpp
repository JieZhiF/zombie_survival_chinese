#include "bsp_loader.h"
#include "nav_engine.h"

#include <chrono>
#include <cstdio>
#include <string>
#include <vector>

int main(int argc, char** argv) {
    if (argc < 2) {
        std::printf("Usage: %s <map.bsp> [cache.dat]\n", argv[0]);
        return 1;
    }
    const std::string bspPath = argv[1];
    const std::string cachePath = (argc >= 3) ? argv[2] : "/tmp/zsnav_test_cache.dat";
    const bool keepCache = (argc >= 4 && std::string(argv[3]) == "--keep");
    const bool probeMode = (argc >= 7 && std::string(argv[3]) == "--probe");

    std::remove(cachePath.c_str());

    zsnav::NavEngine eng;
    zsnav::BuildConfig cfg;

    // 1. Cold build from .bsp + write cache
    if (!eng.loadMapSync("test_map", bspPath, cachePath, cfg)) {
        auto st = eng.getStatus();
        std::fprintf(stderr, "FAIL cold build: %s\n", st.error.c_str());
        return 2;
    }
    auto stCold = eng.getStatus();
    std::printf("[COLD] tiles=%d polys=%d verts=%d mem=%.2f MB buildMs=%.1f ms fromCache=%d\n",
                stCold.tileCount, stCold.polyCount, stCold.vertCount,
                static_cast<double>(stCold.memBytes) / (1024.0 * 1024.0),
                stCold.buildMs, stCold.fromCache ? 1 : 0);
    if (keepCache) {
        eng.shutdown();
        return 0;
    }
    if (probeMode) {
        const float px = std::stof(argv[4]);
        const float py = std::stof(argv[5]);
        const float pz = std::stof(argv[6]);
        const float pr = (argc >= 8) ? std::stof(argv[7]) : 220.0f;
        zsnav::BspGeometry geom;
        std::string err;
        zsnav::loadSourceBspGeometry(bspPath, geom, err);
        std::printf("[GEOM] worldFaces=%d dispFaces=%d propsSolid=%d propsLoaded=%d propTris=%d pakPhy=%d vpkPhy=%d missPhy=%d\n",
                    geom.worldFaceCount, geom.dispFaceCount,
                    geom.propSolidCount, geom.propStaticCount, geom.propTriCount,
                    geom.propPakPhyCount, geom.propVpkPhyCount, geom.propMissingPhyCount);
        zsnav::Vec3Point nearest {};
        uint32_t ref = 0;
        bool hasNear = eng.findNearestPoint(px, py, pz, 128.0f, 128.0f, 128.0f, nearest, ref);
        std::printf("[NEAR] ok=%d (%.1f,%.1f,%.1f) ref=%u\n", hasNear ? 1 : 0, nearest.x, nearest.y, nearest.z, ref);
        std::vector<zsnav::DebugTri> tris;
        eng.getDebugTris(px, py, pz, pr, 512, tris);
        std::printf("[TRIS] count=%zu around (%.1f,%.1f,%.1f) r=%.1f\n", tris.size(), px, py, pz, pr);
        // Check whether a direct navmesh raycast crosses the wooden fence line from east (+X) to west (-X)
        zsnav::Vec3Point hitA {}, hitB {};
        float tA = 0.0f;
        bool rayOk = eng.raycast(1500.0f, 1660.0f, 2040.0f, 1380.0f, 1660.0f, 2040.0f, tA, hitA);
        std::printf("[RAY_FENCE] ok=%d t=%.3f hit=(%.1f,%.1f,%.1f)\n", rayOk ? 1 : 0, tA, hitA.x, hitA.y, hitA.z);
        std::vector<zsnav::Vec3Point> path;
        bool partial = false;
        std::string pErr;
        bool pathOk = eng.findPath(1500.0f, 1660.0f, 2040.0f, 1380.0f, 1660.0f, 2040.0f, 32, path, partial, pErr);
        std::printf("[PATH_FENCE] ok=%d partial=%d pts=%zu err=%s\n", pathOk ? 1 : 0, partial ? 1 : 0, path.size(), pErr.c_str());
        for (size_t i = 0; i < path.size(); ++i) {
            std::printf("  pt[%zu]=(%.1f,%.1f,%.1f)\n", i, path[i].x, path[i].y, path[i].z);
        }
        (void)hitB;
        // Also check whether truck wheel/cab footprint at (1550, 1574, 2040) has a walkable poly right inside it
        zsnav::Vec3Point tNear {};
        uint32_t tRef = 0;
        bool tHas = eng.findNearestPoint(1550.0f, 1574.0f, 2040.0f, 16.0f, 16.0f, 96.0f, tNear, tRef);
        std::printf("[TRUCK_CENTER] inside_walkable=%d (%.1f,%.1f,%.1f)\n", tHas ? 1 : 0, tNear.x, tNear.y, tNear.z);
        eng.shutdown();
        std::remove(cachePath.c_str());
        return 0;
    }

    // 2. Warm load from disk cache
    if (!eng.loadMapSync("test_map", bspPath, cachePath, cfg)) {
        auto st = eng.getStatus();
        std::fprintf(stderr, "FAIL warm load: %s\n", st.error.c_str());
        return 3;
    }
    auto stWarm = eng.getStatus();
    std::printf("[WARM] tiles=%d polys=%d verts=%d mem=%.2f MB loadMs=%.1f ms fromCache=%d\n",
                stWarm.tileCount, stWarm.polyCount, stWarm.vertCount,
                static_cast<double>(stWarm.memBytes) / (1024.0 * 1024.0),
                stWarm.buildMs, stWarm.fromCache ? 1 : 0);

    if (!stWarm.fromCache) {
        std::fprintf(stderr, "FAIL expected warm load fromCache=1\n");
        return 4;
    }

    // 3. Find two valid walkable points and benchmark 100 path queries
    zsnav::BspGeometry geom;
    std::string err;
    zsnav::loadSourceBspGeometry(bspPath, geom, err);
    std::printf("[GEOM] worldFaces=%d dispFaces=%d propsSolid=%d propsLoaded=%d propTris=%d pakPhy=%d vpkPhy=%d missPhy=%d\n",
                geom.worldFaceCount, geom.dispFaceCount,
                geom.propSolidCount, geom.propStaticCount, geom.propTriCount,
                geom.propPakPhyCount, geom.propVpkPhyCount, geom.propMissingPhyCount);
    float cx = (geom.bmin[0] + geom.bmax[0]) * 0.5f;
    float cy = -(geom.bmin[2] + geom.bmax[2]) * 0.5f;
    float cz = (geom.bmin[1] + geom.bmax[1]) * 0.5f;

    zsnav::Vec3Point pA {}, pB {};
    uint32_t rA = 0, rB = 0;
    bool foundA = eng.findNearestPoint(cx - 250.0f, cy - 250.0f, cz, 2000.0f, 2000.0f, 2000.0f, pA, rA);
    bool foundB = eng.findNearestPoint(cx + 350.0f, cy + 350.0f, cz, 2000.0f, 2000.0f, 2000.0f, pB, rB);
    std::printf("[POINTS] foundA=%d (%.1f,%.1f,%.1f) foundB=%d (%.1f,%.1f,%.1f)\n",
                foundA ? 1 : 0, pA.x, pA.y, pA.z,
                foundB ? 1 : 0, pB.x, pB.y, pB.z);

    if (foundA && foundB) {
        std::vector<zsnav::Vec3Point> path;
        bool isPartial = false;
        std::string pErr;
        auto t0 = std::chrono::steady_clock::now();
        int okCount = 0;
        for (int i = 0; i < 100; ++i) {
            if (eng.findPath(pA.x, pA.y, pA.z, pB.x, pB.y, pB.z, 64, path, isPartial, pErr)) {
                ++okCount;
            }
        }
        auto t1 = std::chrono::steady_clock::now();
        double avgUs = std::chrono::duration<double, std::micro>(t1 - t0).count() / 100.0;
        std::printf("[PATH] ok=%d/100 waypoints=%zu avg=%.1f us\n", okCount, path.size(), avgUs);

        // 4. Test dynamic DetourTileCache OBB obstacle add + flush + remove
        if (path.size() >= 2) {
            float mx = (path[0].x + path[1].x) * 0.5f;
            float my = (path[0].y + path[1].y) * 0.5f;
            float mz = (path[0].z + path[1].z) * 0.5f + 36.0f;
            auto ob0 = std::chrono::steady_clock::now();
            eng.queueAddObstacle(101, mx, my, mz, 32.0f, 12.0f, 40.0f, 35.0f);
            eng.flushObstaclesSync();
            auto ob1 = std::chrono::steady_clock::now();
            double obMs = std::chrono::duration<double, std::milli>(ob1 - ob0).count();
            std::printf("[OBSTACLE] add+rebuild=%.2f ms active=%d\n", obMs, eng.getStatus().obstacleCount);

            eng.queueRemoveObstacle(101);
            eng.flushObstaclesSync();
            std::printf("[OBSTACLE] removed active=%d\n", eng.getStatus().obstacleCount);
        }
    }

    eng.shutdown();
    std::remove(cachePath.c_str());
    return 0;
}
