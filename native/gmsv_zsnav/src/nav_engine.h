#pragma once
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <shared_mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

class dtNavMesh;
class dtNavMeshQuery;
class dtTileCache;
struct dtTileCacheAlloc;
struct dtTileCacheCompressor;
struct dtTileCacheMeshProcess;

namespace zsnav {

struct BuildConfig {
    float cellSize = 8.0f;        // Source units per voxel XZ (preserves 44-48u Source doorways cleanly)
    float cellHeight = 6.0f;      // Source units per voxel Y (accurate stairs & step height)
    int tileSize = 64;            // Voxels per tile side (64 * 8 = 512u tiles)
    float agentHeight = 68.0f;    // Standing player headroom (slight margin for Source door frames)
    float agentRadius = 12.0f;    // Erosion radius (leaves >=16u clearance through 48u doorways)
    float agentMaxClimb = 20.0f;  // Source Engine step height (+2u margin for steep brush stairs)
    float agentMaxSlope = 46.0f;  // Source walkable slope angle (degrees)
    int maxObstacles = 256;       // Dynamic ZS barricade OBB budget
    int maxLayersPerTile = 8;     // Vertical floors per tile (compact RAM)
};

struct NavStatusSnapshot {
    std::string status = "idle"; // "idle" | "loading" | "ready" | "error"
    std::string mapName;
    std::string error;
    int tileCount = 0;
    int polyCount = 0;
    int vertCount = 0;
    double buildMs = 0.0;
    bool fromCache = false;
    size_t memBytes = 0;
    int obstacleCount = 0;
};

struct PollEvent {
    std::string type; // "ready" | "error"
    std::string mapName;
    std::string error;
    double buildMs = 0.0;
    int tileCount = 0;
    int polyCount = 0;
    bool fromCache = false;
};

struct Vec3Point {
    float x, y, z;
};

struct DebugTri {
    float x1, y1, z1;
    float x2, y2, z2;
    float x3, y3, z3;
    uint8_t area = 0;
};

class NavEngine {
public:
    NavEngine();
    ~NavEngine();

    NavEngine(const NavEngine&) = delete;
    NavEngine& operator=(const NavEngine&) = delete;

    // Lifecycle: starts/stops the SINGLE dedicated background nav worker thread.
    void startWorker();
    void shutdown();

    // Asynchronous map load/bake (runs exclusively on the worker thread).
    bool loadMapAsync(const std::string& mapName,
                      const std::string& bspPath,
                      const std::string& cachePath,
                      const BuildConfig& cfg);

    // Synchronous build helper for standalone CLI testing/benchmarking.
    bool loadMapSync(const std::string& mapName,
                     const std::string& bspPath,
                     const std::string& cachePath,
                     const BuildConfig& cfg);

    // Main-thread non-blocking poll of worker completion events.
    bool pollEvent(PollEvent& out);

    // Thread-safe status snapshot.
    NavStatusSnapshot getStatus() const;
    bool isReady() const;

    // Fast read queries (safe on main thread via shared_lock, ~15-50us).
    bool findNearestPoint(float sx, float sy, float sz,
                          float extX, float extY, float extZ,
                          Vec3Point& outPt, uint32_t& outPolyRef) const;

    bool findPath(float sx, float sy, float sz,
                  float ex, float ey, float ez,
                  int maxPoints,
                  std::vector<Vec3Point>& outPath,
                  bool& outPartial,
                  std::string& errOut) const;

    bool raycast(float sx, float sy, float sz,
                 float ex, float ey, float ez,
                 float& outT, Vec3Point& outHit) const;

    // Extract walkable Recast triangles near a Source world position for in-game 3D debug visualization.
    int getDebugTris(float cx, float cy, float cz,
                     float radius, int maxTris,
                     std::vector<DebugTri>& outTris) const;

    // Dynamic barricade OBB obstacles (queued to worker thread for DetourTileCache::update).
    bool queueAddObstacle(int id, float cx, float cy, float cz,
                          float hx, float hy, float hz, float yawDeg);
    bool queueRemoveObstacle(int id);
    bool queueClearObstacles();

    // Synchronous obstacle flush for CLI tests.
    void flushObstaclesSync();

private:
    struct WorkerJob {
        enum class Kind { LoadMap, AddObstacle, RemoveObstacle, ClearObstacles };
        Kind kind;
        std::string mapName;
        std::string bspPath;
        std::string cachePath;
        BuildConfig cfg;
        int obsId = 0;
        float cx = 0, cy = 0, cz = 0;
        float hx = 0, hy = 0, hz = 0;
        float yawDeg = 0;
    };

    struct NavRuntime {
        dtNavMesh* navMesh = nullptr;
        dtNavMeshQuery* query = nullptr;
        dtTileCache* tileCache = nullptr;
        dtTileCacheAlloc* alloc = nullptr;
        dtTileCacheCompressor* comp = nullptr;
        dtTileCacheMeshProcess* proc = nullptr;
        std::unordered_map<int, uint32_t> obstacleRefs;
        int tileCount = 0;
        int polyCount = 0;
        int vertCount = 0;
        size_t memBytes = 0;

        ~NavRuntime();
    };

    void workerLoop();
    bool executeLoadMap(const WorkerJob& job, PollEvent& evOut);
    void executeObstacleJob(const WorkerJob& job);
    void applyTileCacheUpdates();

    bool buildFromBsp(const std::string& bspPath,
                      const std::string& cachePath,
                      const BuildConfig& cfg,
                      std::unique_ptr<NavRuntime>& rtOut,
                      std::string& errOut);

    bool tryLoadDiskCache(const std::string& cachePath,
                          uint64_t expectedBspSize,
                          int64_t expectedBspMtime,
                          const BuildConfig& cfg,
                          std::unique_ptr<NavRuntime>& rtOut);

    bool saveDiskCache(const std::string& cachePath,
                       uint64_t bspSize,
                       int64_t bspMtime,
                       const BuildConfig& cfg,
                       const NavRuntime& rt);

    mutable std::shared_mutex navMutex_;
    std::unique_ptr<NavRuntime> runtime_;

    mutable std::mutex stateMutex_;
    NavStatusSnapshot status_;
    std::deque<PollEvent> events_;

    std::mutex jobMutex_;
    std::condition_variable jobCv_;
    std::deque<WorkerJob> jobs_;
    std::atomic<bool> stopRequested_{false};
    std::thread worker_;
};

} // namespace zsnav
