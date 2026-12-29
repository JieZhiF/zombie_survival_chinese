#include "nav_engine.h"
#include "bsp_loader.h"

#include "DetourCommon.h"
#include "DetourNavMesh.h"
#include "DetourNavMeshBuilder.h"
#include "DetourNavMeshQuery.h"
#include "DetourTileCache.h"
#include "DetourTileCacheBuilder.h"
#include "Recast.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <fstream>
#include <memory>

namespace zsnav {

namespace {

constexpr uint16_t POLYFLAGS_WALK = 0x01;
constexpr uint32_t CACHE_MAGIC    = 0x564E535Au; // "ZSNV"
constexpr uint32_t CACHE_VERSION  = 3;
constexpr size_t   MAX_PENDING_JOBS = 1024;

inline bool isFinitePositive(float v) {
    return std::isfinite(v) && v > 0.0f;
}

inline bool isFiniteVec3(const float v[3]) {
    return std::isfinite(v[0]) && std::isfinite(v[1]) && std::isfinite(v[2]);
}

BuildConfig sanitizeBuildConfig(const BuildConfig& raw) {
    BuildConfig cfg = raw;
    cfg.cellSize = isFinitePositive(cfg.cellSize) ? std::clamp(cfg.cellSize, 1.0f, 64.0f) : 8.0f;
    cfg.cellHeight = isFinitePositive(cfg.cellHeight) ? std::clamp(cfg.cellHeight, 0.5f, 32.0f) : 6.0f;
    cfg.agentHeight = isFinitePositive(cfg.agentHeight) ? std::clamp(cfg.agentHeight, 8.0f, 256.0f) : 68.0f;
    cfg.agentRadius = (std::isfinite(cfg.agentRadius) && cfg.agentRadius >= 0.0f) ? std::clamp(cfg.agentRadius, 0.0f, 64.0f) : 12.0f;
    cfg.agentMaxClimb = (std::isfinite(cfg.agentMaxClimb) && cfg.agentMaxClimb >= 0.0f) ? std::clamp(cfg.agentMaxClimb, 0.0f, 128.0f) : 20.0f;
    cfg.agentMaxSlope = isFinitePositive(cfg.agentMaxSlope) ? std::clamp(cfg.agentMaxSlope, 1.0f, 89.0f) : 46.0f;
    cfg.maxObstacles = std::clamp(cfg.maxObstacles, 16, 4096);
    cfg.maxLayersPerTile = std::clamp(cfg.maxLayersPerTile, 2, 32);

    const int walkableRadius = static_cast<int>(std::ceil(cfg.agentRadius / cfg.cellSize));
    const int borderSize = walkableRadius + 3;
    // dtTileCacheLayerHeader stores width/height as unsigned char (max 255).
    const int maxSafeTileSize = std::max(16, 255 - borderSize * 2);
    cfg.tileSize = std::clamp(cfg.tileSize > 0 ? cfg.tileSize : 64, 16, maxSafeTileSize);
    return cfg;
}

// Simple zero-dependency PackBits-style RLE compressor for DetourTileCache layers.
// Keeps memory & disk cache compact without pulling external fastlz/zlib dependencies.
struct RleCompressor final : public dtTileCacheCompressor {
    int maxCompressedSize(const int bufferSize) override {
        return bufferSize + (bufferSize / 127) + 16;
    }

    dtStatus compress(const unsigned char* buffer, const int bufferSize,
                      unsigned char* compressed, const int maxCompressedSize, int* compressedSize) override {
        int inPos = 0;
        int outPos = 0;
        while (inPos < bufferSize) {
            // Check for run of >= 3 identical bytes
            int run = 1;
            while (inPos + run < bufferSize && run < 128 && buffer[inPos + run] == buffer[inPos]) {
                ++run;
            }
            if (run >= 3) {
                if (outPos + 2 > maxCompressedSize) return DT_FAILURE | DT_BUFFER_TOO_SMALL;
                compressed[outPos++] = static_cast<unsigned char>(0x80 | (run - 1));
                compressed[outPos++] = buffer[inPos];
                inPos += run;
            } else {
                int litStart = inPos;
                int litLen = 0;
                while (inPos < bufferSize && litLen < 128) {
                    if (inPos + 2 < bufferSize &&
                        buffer[inPos] == buffer[inPos + 1] &&
                        buffer[inPos] == buffer[inPos + 2]) {
                        break;
                    }
                    ++inPos;
                    ++litLen;
                }
                if (outPos + 1 + litLen > maxCompressedSize) return DT_FAILURE | DT_BUFFER_TOO_SMALL;
                compressed[outPos++] = static_cast<unsigned char>(litLen - 1);
                std::memcpy(compressed + outPos, buffer + litStart, static_cast<size_t>(litLen));
                outPos += litLen;
            }
        }
        *compressedSize = outPos;
        return DT_SUCCESS;
    }

    dtStatus decompress(const unsigned char* compressed, const int compressedSize,
                        unsigned char* buffer, const int maxBufferSize, int* bufferSize) override {
        int inPos = 0;
        int outPos = 0;
        while (inPos < compressedSize) {
            unsigned char hdr = compressed[inPos++];
            if ((hdr & 0x80) != 0) {
                int run = (hdr & 0x7F) + 1;
                if (inPos >= compressedSize || outPos + run > maxBufferSize) return DT_FAILURE;
                unsigned char val = compressed[inPos++];
                std::memset(buffer + outPos, val, static_cast<size_t>(run));
                outPos += run;
            } else {
                int lit = (hdr & 0x7F) + 1;
                if (inPos + lit > compressedSize || outPos + lit > maxBufferSize) return DT_FAILURE;
                std::memcpy(buffer + outPos, compressed + inPos, static_cast<size_t>(lit));
                inPos += lit;
                outPos += lit;
            }
        }
        *bufferSize = outPos;
        return DT_SUCCESS;
    }
};

struct LinearAlloc final : public dtTileCacheAlloc {
    unsigned char* buffer = nullptr;
    size_t capacity = 0;
    size_t top = 0;

    explicit LinearAlloc(size_t cap) : capacity(cap) {
        buffer = static_cast<unsigned char*>(dtAlloc(cap, DT_ALLOC_PERM));
    }
    ~LinearAlloc() override {
        dtFree(buffer);
    }
    void reset() override { top = 0; }
    void* alloc(const size_t size) override {
        if (!buffer) return nullptr;
        const size_t aligned = (size + 7u) & ~7u;
        if (top + aligned > capacity) return nullptr;
        unsigned char* ptr = buffer + top;
        top += aligned;
        return ptr;
    }
    void free(void*) override {}
};

struct MeshProcess final : public dtTileCacheMeshProcess {
    void process(dtNavMeshCreateParams* params, unsigned char* polyAreas, unsigned short* polyFlags) override {
        for (int i = 0; i < params->polyCount; ++i) {
            if (polyAreas[i] == DT_TILECACHE_WALKABLE_AREA) {
                polyAreas[i] = 0;
            }
            polyFlags[i] = POLYFLAGS_WALK;
        }
    }
};

struct DiskCacheHeader {
    uint32_t magic;
    uint32_t version;
    uint64_t bspSize;
    int64_t bspMtime;
    BuildConfig cfg;
    dtNavMeshParams navParams;
    dtTileCacheParams tcParams;
    int32_t numTiles;
};

bool validateDiskCacheParams(const DiskCacheHeader& hdr) {
    const auto& np = hdr.navParams;
    const auto& tp = hdr.tcParams;
    if (!isFiniteVec3(np.orig) || !isFinitePositive(np.tileWidth) || !isFinitePositive(np.tileHeight)) {
        return false;
    }
    if (np.maxTiles <= 0 || np.maxTiles > 32768 || np.maxPolys <= 0 || np.maxPolys > (1 << 20)) {
        return false;
    }
    if (!isFiniteVec3(tp.orig) || !isFinitePositive(tp.cs) || !isFinitePositive(tp.ch)) {
        return false;
    }
    if (!isFinitePositive(tp.walkableHeight) || !std::isfinite(tp.walkableRadius) || tp.walkableRadius < 0.0f ||
        !std::isfinite(tp.walkableClimb) || tp.walkableClimb < 0.0f ||
        !std::isfinite(tp.maxSimplificationError) || tp.maxSimplificationError < 0.0f) {
        return false;
    }
    if (tp.width < 16 || tp.width > 255 || tp.height < 16 || tp.height > 255) {
        return false;
    }
    if (tp.maxTiles <= 0 || tp.maxTiles > 32768 || tp.maxObstacles <= 0 || tp.maxObstacles > 4096) {
        return false;
    }
    return true;
}

struct TileCacheData {
    unsigned char* data = nullptr;
    int dataSize = 0;
};

int nextPow2Bits(int v) {
    int bits = 0;
    int cur = 1;
    while (cur < v && bits < 22) {
        cur <<= 1;
        ++bits;
    }
    return std::max(1, bits);
}

void computeRuntimeStats(const dtNavMesh* nav, const dtTileCache* tc,
                         int& tileCount, int& polyCount, int& vertCount, size_t& memBytes) {
    tileCount = 0;
    polyCount = 0;
    vertCount = 0;
    memBytes = 0;
    if (nav) {
        const int maxTiles = nav->getMaxTiles();
        for (int i = 0; i < maxTiles; ++i) {
            const dtMeshTile* tile = nav->getTile(i);
            if (!tile || !tile->header) continue;
            ++tileCount;
            polyCount += tile->header->polyCount;
            vertCount += tile->header->vertCount;
            memBytes += static_cast<size_t>(tile->dataSize);
        }
    }
    if (tc) {
        const int maxTc = tc->getTileCount();
        for (int i = 0; i < maxTc; ++i) {
            const dtCompressedTile* t = tc->getTile(i);
            if (t && t->header) {
                memBytes += static_cast<size_t>(t->dataSize);
            }
        }
    }
}

bool rasterizeTileLayers(const BspGeometry& geom,
                         const BuildConfig& cfg,
                         int tx, int ty,
                         int maxTilesPerCell,
                         dtTileCacheCompressor* comp,
                         std::vector<TileCacheData>& outLayers) {
    outLayers.clear();
    const float tcs = cfg.tileSize * cfg.cellSize;
    rcConfig rcfg {};
    rcfg.cs = cfg.cellSize;
    rcfg.ch = cfg.cellHeight;
    rcfg.walkableSlopeAngle = cfg.agentMaxSlope;
    rcfg.walkableHeight = static_cast<int>(std::ceil(cfg.agentHeight / cfg.cellHeight));
    rcfg.walkableClimb = static_cast<int>(std::floor(cfg.agentMaxClimb / cfg.cellHeight));
    rcfg.walkableRadius = static_cast<int>(std::ceil(cfg.agentRadius / cfg.cellSize));
    rcfg.maxEdgeLen = static_cast<int>(12.0f / cfg.cellSize * 16.0f);
    rcfg.maxSimplificationError = 1.3f;
    rcfg.minRegionArea = 8 * 8;
    rcfg.mergeRegionArea = 20 * 20;
    rcfg.maxVertsPerPoly = 6;
    rcfg.tileSize = cfg.tileSize;
    rcfg.borderSize = rcfg.walkableRadius + 3;
    rcfg.width = rcfg.tileSize + rcfg.borderSize * 2;
    rcfg.height = rcfg.tileSize + rcfg.borderSize * 2;
    rcfg.detailSampleDist = cfg.cellSize * 6.0f;
    rcfg.detailSampleMaxError = cfg.cellHeight * 1.0f;

    rcfg.bmin[0] = geom.bmin[0] + tx * tcs - rcfg.borderSize * rcfg.cs;
    rcfg.bmin[1] = geom.bmin[1];
    rcfg.bmin[2] = geom.bmin[2] + ty * tcs - rcfg.borderSize * rcfg.cs;
    rcfg.bmax[0] = geom.bmin[0] + (tx + 1) * tcs + rcfg.borderSize * rcfg.cs;
    rcfg.bmax[1] = geom.bmax[1];
    rcfg.bmax[2] = geom.bmin[2] + (ty + 1) * tcs + rcfg.borderSize * rcfg.cs;

    rcContext ctx(false);

    // Filter triangles overlapping this tile's XZ bounds before rasterizing
    const int totalTris = static_cast<int>(geom.tris.size() / 3);
    std::vector<int> localTris;
    localTris.reserve(256 * 3);
    const float* verts = geom.verts.data();
    const int* tris = geom.tris.data();
    for (int i = 0; i < totalTris; ++i) {
        const int i0 = tris[i * 3 + 0] * 3;
        const int i1 = tris[i * 3 + 1] * 3;
        const int i2 = tris[i * 3 + 2] * 3;
        const float minX = std::min({verts[i0], verts[i1], verts[i2]});
        const float maxX = std::max({verts[i0], verts[i1], verts[i2]});
        if (maxX < rcfg.bmin[0] || minX > rcfg.bmax[0]) continue;
        const float minZ = std::min({verts[i0 + 2], verts[i1 + 2], verts[i2 + 2]});
        const float maxZ = std::max({verts[i0 + 2], verts[i1 + 2], verts[i2 + 2]});
        if (maxZ < rcfg.bmin[2] || minZ > rcfg.bmax[2]) continue;
        localTris.push_back(tris[i * 3 + 0]);
        localTris.push_back(tris[i * 3 + 1]);
        localTris.push_back(tris[i * 3 + 2]);
    }
    if (localTris.empty()) return true;

    rcHeightfield* solid = rcAllocHeightfield();
    if (!solid || !rcCreateHeightfield(&ctx, *solid, rcfg.width, rcfg.height, rcfg.bmin, rcfg.bmax, rcfg.cs, rcfg.ch)) {
        rcFreeHeightField(solid);
        return false;
    }

    const int nLocalTris = static_cast<int>(localTris.size() / 3);
    std::vector<unsigned char> triAreas(static_cast<size_t>(nLocalTris), 0);
    rcMarkWalkableTriangles(&ctx, rcfg.walkableSlopeAngle,
                            verts, static_cast<int>(geom.verts.size() / 3),
                            localTris.data(), nLocalTris, triAreas.data());
    bool ok = rcRasterizeTriangles(&ctx, verts, static_cast<int>(geom.verts.size() / 3),
                                   localTris.data(), triAreas.data(), nLocalTris, *solid, rcfg.walkableClimb);
    if (!ok) {
        rcFreeHeightField(solid);
        return false;
    }

    rcFilterLowHangingWalkableObstacles(&ctx, rcfg.walkableClimb, *solid);
    rcFilterLedgeSpans(&ctx, rcfg.walkableHeight, rcfg.walkableClimb, *solid);
    rcFilterWalkableLowHeightSpans(&ctx, rcfg.walkableHeight, *solid);

    rcCompactHeightfield* chf = rcAllocCompactHeightfield();
    if (!chf || !rcBuildCompactHeightfield(&ctx, rcfg.walkableHeight, rcfg.walkableClimb, *solid, *chf)) {
        rcFreeHeightField(solid);
        rcFreeCompactHeightfield(chf);
        return false;
    }
    rcFreeHeightField(solid);
    solid = nullptr;

    if (!rcErodeWalkableArea(&ctx, rcfg.walkableRadius, *chf)) {
        rcFreeCompactHeightfield(chf);
        return false;
    }

    rcHeightfieldLayerSet* lset = rcAllocHeightfieldLayerSet();
    if (!lset || !rcBuildHeightfieldLayers(&ctx, *chf, rcfg.borderSize, rcfg.walkableHeight, *lset)) {
        rcFreeCompactHeightfield(chf);
        rcFreeHeightfieldLayerSet(lset);
        return false;
    }
    rcFreeCompactHeightfield(chf);
    chf = nullptr;

    const int layerLimit = std::min(lset->nlayers, maxTilesPerCell);
    for (int i = 0; i < layerLimit; ++i) {
        const rcHeightfieldLayer* layer = &lset->layers[i];
        dtTileCacheLayerHeader header {};
        header.magic = DT_TILECACHE_MAGIC;
        header.version = DT_TILECACHE_VERSION;
        header.tx = tx;
        header.ty = ty;
        header.tlayer = i;
        dtVcopy(header.bmin, layer->bmin);
        dtVcopy(header.bmax, layer->bmax);
        header.width = static_cast<unsigned char>(layer->width);
        header.height = static_cast<unsigned char>(layer->height);
        header.minx = static_cast<unsigned char>(layer->minx);
        header.maxx = static_cast<unsigned char>(layer->maxx);
        header.miny = static_cast<unsigned char>(layer->miny);
        header.maxy = static_cast<unsigned char>(layer->maxy);
        header.hmin = static_cast<unsigned short>(layer->hmin);
        header.hmax = static_cast<unsigned short>(layer->hmax);

        TileCacheData tile {};
        dtStatus st = dtBuildTileCacheLayer(comp, &header, layer->heights, layer->areas, layer->cons,
                                            &tile.data, &tile.dataSize);
        if (dtStatusSucceed(st)) {
            outLayers.push_back(tile);
        }
    }

    rcFreeHeightfieldLayerSet(lset);
    return true;
}

} // namespace

NavEngine::NavRuntime::~NavRuntime() {
    if (query) dtFreeNavMeshQuery(query);
    if (tileCache) dtFreeTileCache(tileCache);
    if (navMesh) dtFreeNavMesh(navMesh);
    delete proc;
    delete comp;
    delete alloc;
}

NavEngine::NavEngine() = default;

NavEngine::~NavEngine() {
    shutdown();
}

void NavEngine::startWorker() {
    if (worker_.joinable()) return;
    stopRequested_.store(false);
    worker_ = std::thread(&NavEngine::workerLoop, this);
}

void NavEngine::shutdown() {
    {
        std::lock_guard<std::mutex> lk(jobMutex_);
        stopRequested_.store(true);
        jobs_.clear();
    }
    jobCv_.notify_all();
    if (worker_.joinable()) {
        worker_.join();
    }
    std::unique_lock<std::shared_mutex> navLk(navMutex_);
    runtime_.reset();
}

bool NavEngine::loadMapAsync(const std::string& mapName,
                             const std::string& bspPath,
                             const std::string& cachePath,
                             const BuildConfig& cfg) {
    const BuildConfig safeCfg = sanitizeBuildConfig(cfg);
    startWorker();
    {
        std::lock_guard<std::mutex> lk(stateMutex_);
        status_.status = "loading";
        status_.mapName = mapName;
        status_.error.clear();
    }
    {
        std::lock_guard<std::mutex> lk(jobMutex_);
        if (jobs_.size() >= MAX_PENDING_JOBS) {
            return false;
        }
        WorkerJob job;
        job.kind = WorkerJob::Kind::LoadMap;
        job.mapName = mapName;
        job.bspPath = bspPath;
        job.cachePath = cachePath;
        job.cfg = safeCfg;
        jobs_.push_back(std::move(job));
    }
    jobCv_.notify_one();
    return true;
}

bool NavEngine::loadMapSync(const std::string& mapName,
                            const std::string& bspPath,
                            const std::string& cachePath,
                            const BuildConfig& cfg) {
    WorkerJob job;
    job.kind = WorkerJob::Kind::LoadMap;
    job.mapName = mapName;
    job.bspPath = bspPath;
    job.cachePath = cachePath;
    job.cfg = sanitizeBuildConfig(cfg);
    PollEvent ev;
    return executeLoadMap(job, ev);
}

bool NavEngine::pollEvent(PollEvent& out) {
    std::lock_guard<std::mutex> lk(stateMutex_);
    if (events_.empty()) return false;
    out = std::move(events_.front());
    events_.pop_front();
    return true;
}

NavStatusSnapshot NavEngine::getStatus() const {
    std::lock_guard<std::mutex> lk(stateMutex_);
    return status_;
}

bool NavEngine::isReady() const {
    std::shared_lock<std::shared_mutex> lk(navMutex_);
    return runtime_ != nullptr && runtime_->navMesh != nullptr && runtime_->query != nullptr;
}

void NavEngine::workerLoop() {
    while (true) {
        WorkerJob job;
        {
            std::unique_lock<std::mutex> lk(jobMutex_);
            jobCv_.wait(lk, [&]() { return stopRequested_.load() || !jobs_.empty(); });
            if (stopRequested_.load()) break;
            job = std::move(jobs_.front());
            jobs_.pop_front();
        }

        if (job.kind == WorkerJob::Kind::LoadMap) {
            PollEvent ev;
            executeLoadMap(job, ev);
            std::lock_guard<std::mutex> lk(stateMutex_);
            events_.push_back(std::move(ev));
        } else {
            executeObstacleJob(job);
            // Batch any queued obstacle jobs before flushing tile updates
            while (true) {
                WorkerJob nextJob;
                {
                    std::lock_guard<std::mutex> lk(jobMutex_);
                    if (jobs_.empty() || jobs_.front().kind == WorkerJob::Kind::LoadMap) break;
                    nextJob = std::move(jobs_.front());
                    jobs_.pop_front();
                }
                executeObstacleJob(nextJob);
            }
            applyTileCacheUpdates();
        }
    }
}

bool NavEngine::executeLoadMap(const WorkerJob& job, PollEvent& evOut) {
    const auto t0 = std::chrono::steady_clock::now();
    std::unique_ptr<NavRuntime> nextRt;
    bool fromCache = false;
    std::string err;

    uint64_t bspSize = 0;
    int64_t bspMtime = 0;
    const bool hasBspStat = getFileFingerprint(job.bspPath, bspSize, bspMtime);

    if (!job.cachePath.empty()) {
        if (hasBspStat) {
            if (tryLoadDiskCache(job.cachePath, bspSize, bspMtime, job.cfg, nextRt)) {
                fromCache = true;
            }
        } else {
            // Allow warm cache-only loading when temporary extracted Workshop BSPs were cleaned up
            if (tryLoadDiskCache(job.cachePath, 0, 0, job.cfg, nextRt)) {
                fromCache = true;
            }
        }
    }

    if (!nextRt) {
        if (!buildFromBsp(job.bspPath, job.cachePath, job.cfg, nextRt, err)) {
            const auto t1 = std::chrono::steady_clock::now();
            const double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
            evOut.type = "error";
            evOut.mapName = job.mapName;
            evOut.error = err;
            evOut.buildMs = ms;
            std::lock_guard<std::mutex> lk(stateMutex_);
            status_.status = "error";
            status_.mapName = job.mapName;
            status_.error = err;
            status_.buildMs = ms;
            return false;
        }
    }

    const auto t1 = std::chrono::steady_clock::now();
    const double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    const int tiles = nextRt->tileCount;
    const int polys = nextRt->polyCount;
    const int verts = nextRt->vertCount;
    const size_t mem = nextRt->memBytes;

    {
        std::unique_lock<std::shared_mutex> navLk(navMutex_);
        runtime_ = std::move(nextRt);
    }

    {
        std::lock_guard<std::mutex> lk(stateMutex_);
        status_.status = "ready";
        status_.mapName = job.mapName;
        status_.error.clear();
        status_.tileCount = tiles;
        status_.polyCount = polys;
        status_.vertCount = verts;
        status_.buildMs = ms;
        status_.fromCache = fromCache;
        status_.memBytes = mem;
        status_.obstacleCount = 0;
    }

    evOut.type = "ready";
    evOut.mapName = job.mapName;
    evOut.buildMs = ms;
    evOut.tileCount = tiles;
    evOut.polyCount = polys;
    evOut.fromCache = fromCache;
    return true;
}

bool NavEngine::buildFromBsp(const std::string& bspPath,
                             const std::string& cachePath,
                             const BuildConfig& cfg,
                             std::unique_ptr<NavRuntime>& rtOut,
                             std::string& errOut) {
    BspGeometry geom;
    if (!loadSourceBspGeometry(bspPath, geom, errOut)) {
        return false;
    }

    int gw = 0, gh = 0;
    rcCalcGridSize(geom.bmin, geom.bmax, cfg.cellSize, &gw, &gh);
    const int ts = std::max(16, cfg.tileSize);
    const int tw = (gw + ts - 1) / ts;
    const int th = (gh + ts - 1) / ts;
    const int maxLayers = std::max(2, cfg.maxLayersPerTile);
    const int maxTiles = std::min(16384, std::max(64, tw * th * maxLayers));

    auto rt = std::make_unique<NavRuntime>();
    rt->alloc = new LinearAlloc(512 * 1024);
    rt->comp = new RleCompressor();
    rt->proc = new MeshProcess();
    rt->navMesh = dtAllocNavMesh();
    rt->tileCache = dtAllocTileCache();
    rt->query = dtAllocNavMeshQuery();

    if (!rt->navMesh || !rt->tileCache || !rt->query) {
        errOut = "failed to allocate Detour structures";
        return false;
    }

    const int tileBits = std::min(14, nextPow2Bits(maxTiles));
    const int polyBits = 22 - tileBits;
    const int maxPolysPerTile = 1 << polyBits;

    dtNavMeshParams navParams {};
    dtVcopy(navParams.orig, geom.bmin);
    navParams.tileWidth = ts * cfg.cellSize;
    navParams.tileHeight = ts * cfg.cellSize;
    navParams.maxTiles = maxTiles;
    navParams.maxPolys = maxPolysPerTile;

    if (dtStatusFailed(rt->navMesh->init(&navParams))) {
        errOut = "dtNavMesh::init failed";
        return false;
    }

    dtTileCacheParams tcParams {};
    dtVcopy(tcParams.orig, geom.bmin);
    tcParams.cs = cfg.cellSize;
    tcParams.ch = cfg.cellHeight;
    tcParams.width = ts;
    tcParams.height = ts;
    tcParams.walkableHeight = cfg.agentHeight;
    tcParams.walkableRadius = cfg.agentRadius;
    tcParams.walkableClimb = cfg.agentMaxClimb;
    tcParams.maxSimplificationError = 1.3f;
    tcParams.maxTiles = maxTiles;
    tcParams.maxObstacles = std::max(16, cfg.maxObstacles);

    if (dtStatusFailed(rt->tileCache->init(&tcParams, rt->alloc, rt->comp, rt->proc))) {
        errOut = "dtTileCache::init failed";
        return false;
    }

    std::vector<TileCacheData> layers;
    for (int y = 0; y < th; ++y) {
        for (int x = 0; x < tw; ++x) {
            if (stopRequested_.load()) {
                errOut = "build aborted on shutdown";
                return false;
            }
            if (!rasterizeTileLayers(geom, cfg, x, y, maxLayers, rt->comp, layers)) {
                continue;
            }
            for (auto& td : layers) {
                dtStatus st = rt->tileCache->addTile(td.data, td.dataSize, DT_COMPRESSEDTILE_FREE_DATA, nullptr);
                if (dtStatusFailed(st)) {
                    dtFree(td.data);
                }
            }
        }
    }

    for (int y = 0; y < th; ++y) {
        for (int x = 0; x < tw; ++x) {
            rt->tileCache->buildNavMeshTilesAt(x, y, rt->navMesh);
        }
    }

    if (dtStatusFailed(rt->query->init(rt->navMesh, 2048))) {
        errOut = "dtNavMeshQuery::init failed";
        return false;
    }

    computeRuntimeStats(rt->navMesh, rt->tileCache, rt->tileCount, rt->polyCount, rt->vertCount, rt->memBytes);
    if (rt->polyCount == 0) {
        errOut = "Recast produced 0 walkable polygons";
        return false;
    }

    if (!cachePath.empty()) {
        saveDiskCache(cachePath, geom.fileSize, geom.fileMtime, cfg, *rt);
    }

    rtOut = std::move(rt);
    return true;
}

bool NavEngine::saveDiskCache(const std::string& cachePath,
                              uint64_t bspSize,
                              int64_t bspMtime,
                              const BuildConfig& cfg,
                              const NavRuntime& rt) {
    if (!rt.tileCache || !rt.navMesh) return false;
    std::ofstream ofs(cachePath, std::ios::binary | std::ios::trunc);
    if (!ofs) return false;

    int numValid = 0;
    for (int i = 0; i < rt.tileCache->getTileCount(); ++i) {
        const dtCompressedTile* t = rt.tileCache->getTile(i);
        if (t && t->header && t->data && t->dataSize > 0) ++numValid;
    }

    DiskCacheHeader hdr {};
    hdr.magic = CACHE_MAGIC;
    hdr.version = CACHE_VERSION;
    hdr.bspSize = bspSize;
    hdr.bspMtime = bspMtime;
    hdr.cfg = cfg;
    hdr.navParams = *rt.navMesh->getParams();
    hdr.tcParams = *rt.tileCache->getParams();
    hdr.numTiles = numValid;

    ofs.write(reinterpret_cast<const char*>(&hdr), sizeof(hdr));
    for (int i = 0; i < rt.tileCache->getTileCount(); ++i) {
        const dtCompressedTile* t = rt.tileCache->getTile(i);
        if (!t || !t->header || !t->data || t->dataSize <= 0) continue;
        int32_t sz = t->dataSize;
        ofs.write(reinterpret_cast<const char*>(&sz), sizeof(sz));
        ofs.write(reinterpret_cast<const char*>(t->data), sz);
    }
    return ofs.good();
}

bool NavEngine::tryLoadDiskCache(const std::string& cachePath,
                                 uint64_t expectedBspSize,
                                 int64_t expectedBspMtime,
                                 const BuildConfig& cfg,
                                 std::unique_ptr<NavRuntime>& rtOut) {
    std::ifstream ifs(cachePath, std::ios::binary);
    if (!ifs) return false;

    DiskCacheHeader hdr {};
    if (!ifs.read(reinterpret_cast<char*>(&hdr), sizeof(hdr))) return false;
    if (hdr.magic != CACHE_MAGIC || hdr.version != CACHE_VERSION) return false;
    if ((expectedBspSize != 0 || expectedBspMtime != 0) &&
        (hdr.bspSize != expectedBspSize || hdr.bspMtime != expectedBspMtime)) {
        return false;
    }
    if (hdr.cfg.cellSize != cfg.cellSize || hdr.cfg.cellHeight != cfg.cellHeight ||
        hdr.cfg.tileSize != cfg.tileSize || hdr.cfg.agentHeight != cfg.agentHeight ||
        hdr.cfg.agentRadius != cfg.agentRadius || hdr.cfg.agentMaxClimb != cfg.agentMaxClimb) {
        return false;
    }
    if (hdr.numTiles <= 0 || hdr.numTiles > 32768) return false;
    if (!validateDiskCacheParams(hdr)) return false;

    auto rt = std::make_unique<NavRuntime>();
    rt->alloc = new LinearAlloc(512 * 1024);
    rt->comp = new RleCompressor();
    rt->proc = new MeshProcess();
    rt->navMesh = dtAllocNavMesh();
    rt->tileCache = dtAllocTileCache();
    rt->query = dtAllocNavMeshQuery();
    if (!rt->navMesh || !rt->tileCache || !rt->query) return false;

    if (dtStatusFailed(rt->navMesh->init(&hdr.navParams))) return false;
    if (dtStatusFailed(rt->tileCache->init(&hdr.tcParams, rt->alloc, rt->comp, rt->proc))) return false;

    for (int i = 0; i < hdr.numTiles; ++i) {
        int32_t sz = 0;
        if (!ifs.read(reinterpret_cast<char*>(&sz), sizeof(sz)) || sz <= 0 || sz > 4 * 1024 * 1024) {
            return false;
        }
        unsigned char* data = static_cast<unsigned char*>(dtAlloc(static_cast<size_t>(sz), DT_ALLOC_PERM));
        if (!data) return false;
        if (!ifs.read(reinterpret_cast<char*>(data), sz)) {
            dtFree(data);
            return false;
        }
        dtCompressedTileRef ref = 0;
        if (dtStatusFailed(rt->tileCache->addTile(data, sz, DT_COMPRESSEDTILE_FREE_DATA, &ref))) {
            dtFree(data);
            return false;
        }
        if (ref) {
            rt->tileCache->buildNavMeshTile(ref, rt->navMesh);
        }
    }

    if (dtStatusFailed(rt->query->init(rt->navMesh, 2048))) return false;
    computeRuntimeStats(rt->navMesh, rt->tileCache, rt->tileCount, rt->polyCount, rt->vertCount, rt->memBytes);
    if (rt->polyCount == 0) return false;

    rtOut = std::move(rt);
    return true;
}

bool NavEngine::findNearestPoint(float sx, float sy, float sz,
                                 float extX, float extY, float extZ,
                                 Vec3Point& outPt, uint32_t& outPolyRef) const {
    std::shared_lock<std::shared_mutex> lk(navMutex_);
    if (!runtime_ || !runtime_->query) return false;

    float center[3];
    sourceToRecast(sx, sy, sz, center);
    // Source extents (X, Y, Z) -> Recast extents (X, Z, Y)
    const float halfExt[3] = {extX, extZ, extY};

    dtQueryFilter filter;
    filter.setIncludeFlags(POLYFLAGS_WALK);
    filter.setExcludeFlags(0);

    dtPolyRef ref = 0;
    float nearest[3] = {0, 0, 0};
    dtStatus st = runtime_->query->findNearestPoly(center, halfExt, &filter, &ref, nearest);
    if (dtStatusFailed(st) || ref == 0) return false;

    recastToSource(nearest, outPt.x, outPt.y, outPt.z);
    outPolyRef = static_cast<uint32_t>(ref);
    return true;
}

bool NavEngine::findPath(float sx, float sy, float sz,
                         float ex, float ey, float ez,
                         int maxPoints,
                         std::vector<Vec3Point>& outPath,
                         bool& outPartial,
                         std::string& errOut) const {
    outPath.clear();
    outPartial = false;
    std::shared_lock<std::shared_mutex> lk(navMutex_);
    if (!runtime_ || !runtime_->query) {
        errOut = "navmesh not ready";
        return false;
    }

    float rStart[3], rEnd[3];
    sourceToRecast(sx, sy, sz, rStart);
    sourceToRecast(ex, ey, ez, rEnd);
    const float ext[3] = {128.0f, 192.0f, 128.0f};

    dtQueryFilter filter;
    filter.setIncludeFlags(POLYFLAGS_WALK);
    filter.setExcludeFlags(0);

    dtPolyRef startRef = 0, endRef = 0;
    float nearestStart[3] {}, nearestEnd[3] {};
    if (dtStatusFailed(runtime_->query->findNearestPoly(rStart, ext, &filter, &startRef, nearestStart)) || !startRef) {
        errOut = "start off navmesh";
        return false;
    }
    if (dtStatusFailed(runtime_->query->findNearestPoly(rEnd, ext, &filter, &endRef, nearestEnd)) || !endRef) {
        errOut = "end off navmesh";
        return false;
    }

    constexpr int MAX_POLYS = 256;
    dtPolyRef polys[MAX_POLYS];
    int npolys = 0;
    dtStatus st = runtime_->query->findPath(startRef, endRef, nearestStart, nearestEnd, &filter, polys, &npolys, MAX_POLYS);
    if (dtStatusFailed(st) || npolys == 0) {
        errOut = "no polygon path";
        return false;
    }

    float actualEnd[3];
    dtVcopy(actualEnd, nearestEnd);
    if (polys[npolys - 1] != endRef) {
        outPartial = true;
        runtime_->query->closestPointOnPoly(polys[npolys - 1], nearestEnd, actualEnd, nullptr);
    }

    const int cap = std::clamp(maxPoints > 0 ? maxPoints : 64, 2, 256);
    std::vector<float> straight(static_cast<size_t>(cap) * 3);
    int nStraight = 0;
    st = runtime_->query->findStraightPath(nearestStart, actualEnd, polys, npolys,
                                           straight.data(), nullptr, nullptr, &nStraight, cap, 0);
    if (dtStatusFailed(st) || nStraight == 0) {
        errOut = "straight path failed";
        return false;
    }

    outPath.resize(static_cast<size_t>(nStraight));
    for (int i = 0; i < nStraight; ++i) {
        recastToSource(&straight[static_cast<size_t>(i) * 3], outPath[i].x, outPath[i].y, outPath[i].z);
    }
    return true;
}

bool NavEngine::raycast(float sx, float sy, float sz,
                        float ex, float ey, float ez,
                        float& outT, Vec3Point& outHit) const {
    std::shared_lock<std::shared_mutex> lk(navMutex_);
    if (!runtime_ || !runtime_->query) return false;

    float rStart[3], rEnd[3];
    sourceToRecast(sx, sy, sz, rStart);
    sourceToRecast(ex, ey, ez, rEnd);
    const float ext[3] = {64.0f, 128.0f, 64.0f};

    dtQueryFilter filter;
    filter.setIncludeFlags(POLYFLAGS_WALK);
    filter.setExcludeFlags(0);

    dtPolyRef startRef = 0;
    float nearestStart[3] {};
    if (dtStatusFailed(runtime_->query->findNearestPoly(rStart, ext, &filter, &startRef, nearestStart)) || !startRef) {
        return false;
    }

    dtRaycastHit hit {};
    dtStatus st = runtime_->query->raycast(startRef, nearestStart, rEnd, &filter, 0, &hit);
    if (dtStatusFailed(st)) return false;

    outT = std::clamp(hit.t, 0.0f, 1.0f);
    float rHit[3];
    dtVlerp(rHit, nearestStart, rEnd, outT);
    recastToSource(rHit, outHit.x, outHit.y, outHit.z);
    return true;
}

int NavEngine::getDebugTris(float cx, float cy, float cz,
                            float radius, int maxTris,
                            std::vector<DebugTri>& outTris) const {
    outTris.clear();
    std::shared_lock<std::shared_mutex> lk(navMutex_);
    if (!runtime_ || !runtime_->navMesh) return 0;

    const float r = std::clamp(radius > 0.0f ? radius : 900.0f, 64.0f, 4096.0f);
    const int cap = std::clamp(maxTris > 0 ? maxTris : 320, 1, 1024);
    const float rSqr = (r + 128.0f) * (r + 128.0f);
    const float zRange = std::max(320.0f, r * 0.75f);

    float rCenter[3];
    sourceToRecast(cx, cy, cz, rCenter);

    outTris.reserve(static_cast<size_t>(std::min(cap, 256)));

    const dtNavMesh* nav = runtime_->navMesh;
    const int maxTiles = nav->getMaxTiles();
    for (int ti = 0; ti < maxTiles && static_cast<int>(outTris.size()) < cap; ++ti) {
        const dtMeshTile* tile = nav->getTile(ti);
        if (!tile || !tile->header) continue;
        const dtMeshHeader* hdr = tile->header;

        // Fast tile AABB cull in Recast XZ plane
        if (hdr->bmax[0] < rCenter[0] - r || hdr->bmin[0] > rCenter[0] + r ||
            hdr->bmax[2] < rCenter[2] - r || hdr->bmin[2] > rCenter[2] + r) {
            continue;
        }

        for (int pi = 0; pi < hdr->polyCount && static_cast<int>(outTris.size()) < cap; ++pi) {
            const dtPoly* poly = &tile->polys[pi];
            if (poly->getType() == DT_POLYTYPE_OFFMESH_CONNECTION) continue;
            if ((poly->flags & POLYFLAGS_WALK) == 0) continue;
            if (poly->vertCount < 3) continue;

            // Compute Source-space centroid for radius + vertical filter
            float sxSum = 0.0f, sySum = 0.0f, szSum = 0.0f;
            float sv[DT_VERTS_PER_POLYGON][3];
            for (int k = 0; k < poly->vertCount; ++k) {
                const float* rv = &tile->verts[poly->verts[k] * 3];
                recastToSource(rv, sv[k][0], sv[k][1], sv[k][2]);
                sxSum += sv[k][0];
                sySum += sv[k][1];
                szSum += sv[k][2];
            }
            const float invN = 1.0f / static_cast<float>(poly->vertCount);
            const float dx = sxSum * invN - cx;
            const float dy = sySum * invN - cy;
            const float dz = szSum * invN - cz;
            if ((dx * dx + dy * dy) > rSqr || std::fabs(dz) > zRange) continue;

            const uint8_t area = poly->getArea();
            for (int k = 1; k + 1 < poly->vertCount && static_cast<int>(outTris.size()) < cap; ++k) {
                DebugTri tri {};
                tri.x1 = sv[0][0];     tri.y1 = sv[0][1];     tri.z1 = sv[0][2] + 2.0f;
                tri.x2 = sv[k][0];     tri.y2 = sv[k][1];     tri.z2 = sv[k][2] + 2.0f;
                tri.x3 = sv[k + 1][0]; tri.y3 = sv[k + 1][1]; tri.z3 = sv[k + 1][2] + 2.0f;
                tri.area = area;
                outTris.push_back(tri);
            }
        }
    }

    return static_cast<int>(outTris.size());
}

bool NavEngine::queueAddObstacle(int id, float cx, float cy, float cz,
                                 float hx, float hy, float hz, float yawDeg) {
    startWorker();
    {
        std::lock_guard<std::mutex> lk(jobMutex_);
        for (auto it = jobs_.begin(); it != jobs_.end(); ) {
            if ((it->kind == WorkerJob::Kind::AddObstacle || it->kind == WorkerJob::Kind::RemoveObstacle) &&
                it->obsId == id) {
                it = jobs_.erase(it);
            } else {
                ++it;
            }
        }
        if (jobs_.size() >= MAX_PENDING_JOBS) {
            return false;
        }
        WorkerJob job;
        job.kind = WorkerJob::Kind::AddObstacle;
        job.obsId = id;
        job.cx = cx; job.cy = cy; job.cz = cz;
        job.hx = hx; job.hy = hy; job.hz = hz;
        job.yawDeg = yawDeg;
        jobs_.push_back(std::move(job));
    }
    jobCv_.notify_one();
    return true;
}

bool NavEngine::queueRemoveObstacle(int id) {
    startWorker();
    {
        std::lock_guard<std::mutex> lk(jobMutex_);
        for (auto it = jobs_.begin(); it != jobs_.end(); ) {
            if ((it->kind == WorkerJob::Kind::AddObstacle || it->kind == WorkerJob::Kind::RemoveObstacle) &&
                it->obsId == id) {
                it = jobs_.erase(it);
            } else {
                ++it;
            }
        }
        if (jobs_.size() >= MAX_PENDING_JOBS) {
            return false;
        }
        WorkerJob job;
        job.kind = WorkerJob::Kind::RemoveObstacle;
        job.obsId = id;
        jobs_.push_back(std::move(job));
    }
    jobCv_.notify_one();
    return true;
}

bool NavEngine::queueClearObstacles() {
    startWorker();
    {
        std::lock_guard<std::mutex> lk(jobMutex_);
        for (auto it = jobs_.begin(); it != jobs_.end(); ) {
            if (it->kind != WorkerJob::Kind::LoadMap) {
                it = jobs_.erase(it);
            } else {
                ++it;
            }
        }
        if (jobs_.size() >= MAX_PENDING_JOBS) {
            return false;
        }
        WorkerJob job;
        job.kind = WorkerJob::Kind::ClearObstacles;
        jobs_.push_back(std::move(job));
    }
    jobCv_.notify_one();
    return true;
}

void NavEngine::executeObstacleJob(const WorkerJob& job) {
    std::unique_lock<std::shared_mutex> navLk(navMutex_);
    if (!runtime_ || !runtime_->tileCache) return;

    if (job.kind == WorkerJob::Kind::ClearObstacles) {
        for (const auto& kv : runtime_->obstacleRefs) {
            runtime_->tileCache->removeObstacle(kv.second);
        }
        runtime_->obstacleRefs.clear();
        return;
    }
    if (job.kind == WorkerJob::Kind::RemoveObstacle) {
        auto it = runtime_->obstacleRefs.find(job.obsId);
        if (it != runtime_->obstacleRefs.end()) {
            runtime_->tileCache->removeObstacle(it->second);
            runtime_->obstacleRefs.erase(it);
        }
        return;
    }
    if (job.kind == WorkerJob::Kind::AddObstacle) {
        auto it = runtime_->obstacleRefs.find(job.obsId);
        if (it != runtime_->obstacleRefs.end()) {
            runtime_->tileCache->removeObstacle(it->second);
            runtime_->obstacleRefs.erase(it);
        }
        float center[3];
        sourceToRecast(job.cx, job.cy, job.cz, center);
        // Source extents (hx, hy, hz) -> Recast (hx, hz, hy)
        const float halfExt[3] = {
            std::max(4.0f, job.hx),
            std::max(4.0f, job.hz),
            std::max(4.0f, job.hy)
        };
        // Source CCW +yaw in XY (rx=sx, rz=-sy) maps directly to +yRadians in DetourTileCache::addBoxObstacle.
        const float yRad = job.yawDeg * (3.14159265358979323846f / 180.0f);
        dtObstacleRef ref = 0;
        if (dtStatusSucceed(runtime_->tileCache->addBoxObstacle(center, halfExt, yRad, &ref)) && ref != 0) {
            runtime_->obstacleRefs[job.obsId] = static_cast<uint32_t>(ref);
        }
    }
}

void NavEngine::applyTileCacheUpdates() {
    std::unique_lock<std::shared_mutex> navLk(navMutex_);
    if (!runtime_ || !runtime_->tileCache || !runtime_->navMesh) return;
    bool upToDate = false;
    int guard = 0;
    while (!upToDate && guard < 32) {
        runtime_->tileCache->update(0.0f, runtime_->navMesh, &upToDate);
        ++guard;
    }
    const int obsCount = static_cast<int>(runtime_->obstacleRefs.size());
    navLk.unlock();

    std::lock_guard<std::mutex> stLk(stateMutex_);
    status_.obstacleCount = obsCount;
}

void NavEngine::flushObstaclesSync() {
    while (true) {
        WorkerJob job;
        {
            std::lock_guard<std::mutex> lk(jobMutex_);
            if (jobs_.empty()) break;
            job = std::move(jobs_.front());
            jobs_.pop_front();
        }
        if (job.kind != WorkerJob::Kind::LoadMap) {
            executeObstacleJob(job);
        }
    }
    applyTileCacheUpdates();
}

} // namespace zsnav
