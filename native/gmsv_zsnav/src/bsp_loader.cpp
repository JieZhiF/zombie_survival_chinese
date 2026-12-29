#include "bsp_loader.h"
#include "static_prop_loader.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <sys/stat.h>

namespace zsnav {

namespace {

constexpr uint32_t VBSP_IDENT = 0x50534256u; // "VBSP"
constexpr int HEADER_LUMPS = 64;

constexpr int LUMP_VERTEXES   = 3;
constexpr int LUMP_TEXINFO    = 6;
constexpr int LUMP_FACES      = 7;
constexpr int LUMP_EDGES      = 12;
constexpr int LUMP_SURFEDGES  = 13;
constexpr int LUMP_MODELS     = 14;
constexpr int LUMP_DISPINFO   = 26;
constexpr int LUMP_DISP_VERTS = 33;

constexpr int32_t SURF_SKY2D   = 0x0002;
constexpr int32_t SURF_SKY     = 0x0004;
constexpr int32_t SURF_HINT    = 0x0100;
constexpr int32_t SURF_SKIP    = 0x0200;
constexpr int32_t SURF_TRIGGER = 0x0400;
constexpr int32_t SURF_NODRAW  = 0x0080;

#pragma pack(push, 1)
struct LumpEntry {
    int32_t fileofs;
    int32_t filelen;
    int32_t version;
    char fourCC[4];
};

struct BspHeader {
    uint32_t ident;
    int32_t version;
    LumpEntry lumps[HEADER_LUMPS];
    int32_t mapRevision;
};

struct Vec3f {
    float x, y, z;
};

struct TexInfo {
    float textureVecs[2][4];
    float lightmapVecs[2][4];
    int32_t flags;
    int32_t texdata;
};

struct DFace {
    uint16_t planenum;
    uint8_t side;
    uint8_t onNode;
    int32_t firstedge;
    int16_t numedges;
    int16_t texinfo;
    int16_t dispinfo;
    int16_t surfaceFogVolumeID;
    uint8_t styles[4];
    int32_t lightofs;
    float area;
    int32_t lightmapTextureMinsInLuxels[2];
    int32_t lightmapTextureSizeInLuxels[2];
    int32_t origFace;
    uint16_t numPrims;
    uint16_t firstPrimID;
    uint32_t smoothingGroups;
};

struct DEdge {
    uint16_t v[2];
};

struct DModel {
    float mins[3];
    float maxs[3];
    float origin[3];
    int32_t headnode;
    int32_t firstface;
    int32_t numfaces;
};

struct DDispInfo {
    float startPosition[3];
    int32_t dispVertStart;
    int32_t dispTriStart;
    int32_t power;
    int32_t minTess;
    float smoothingAngle;
    int32_t contents;
    uint16_t mapFace;
    int32_t lightmapAlphaStart;
    int32_t lightmapSamplePositionStart;
    uint8_t neighborData[130]; // Remaining Source ddispinfo_t fields up to 176 bytes
};

struct DDispVert {
    float vec[3];
    float dist;
    float alpha;
};
#pragma pack(pop)

static_assert(sizeof(TexInfo) == 72, "TexInfo size mismatch");
static_assert(sizeof(DFace) == 56, "DFace size mismatch");
static_assert(sizeof(DEdge) == 4, "DEdge size mismatch");
static_assert(sizeof(DModel) == 48, "DModel size mismatch");
static_assert(sizeof(DDispInfo) == 176, "DDispInfo size mismatch");
static_assert(sizeof(DDispVert) == 20, "DDispVert size mismatch");

template <typename T>
bool readLump(const std::vector<uint8_t>& buf, const LumpEntry& lump, std::vector<T>& out) {
    out.clear();
    if (lump.filelen <= 0) return true;
    if (lump.fileofs < 0 || static_cast<size_t>(lump.fileofs) + static_cast<size_t>(lump.filelen) > buf.size()) {
        return false;
    }
    const size_t count = static_cast<size_t>(lump.filelen) / sizeof(T);
    out.resize(count);
    if (count > 0) {
        std::memcpy(out.data(), buf.data() + lump.fileofs, count * sizeof(T));
    }
    return true;
}

inline Vec3f lerp3(const Vec3f& a, const Vec3f& b, float t) {
    return {a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t};
}

inline float distSqr3(const Vec3f& a, const float b[3]) {
    const float dx = a.x - b[0];
    const float dy = a.y - b[1];
    const float dz = a.z - b[2];
    return dx * dx + dy * dy + dz * dz;
}

inline int appendRecastVert(BspGeometry& geom, const Vec3f& sv) {
    float rv[3];
    sourceToRecast(sv.x, sv.y, sv.z, rv);
    const int idx = static_cast<int>(geom.verts.size() / 3);
    geom.verts.push_back(rv[0]);
    geom.verts.push_back(rv[1]);
    geom.verts.push_back(rv[2]);
    for (int k = 0; k < 3; ++k) {
        if (rv[k] < geom.bmin[k]) geom.bmin[k] = rv[k];
        if (rv[k] > geom.bmax[k]) geom.bmax[k] = rv[k];
    }
    return idx;
}

} // namespace

bool getFileFingerprint(const std::string& path, uint64_t& sizeOut, int64_t& mtimeOut) {
    struct stat st {};
    if (::stat(path.c_str(), &st) != 0) {
        return false;
    }
    sizeOut = static_cast<uint64_t>(st.st_size);
    mtimeOut = static_cast<int64_t>(st.st_mtime);
    return true;
}

bool loadSourceBspGeometry(const std::string& bspPath, BspGeometry& out, std::string& errOut) {
    out = BspGeometry{};
    if (!getFileFingerprint(bspPath, out.fileSize, out.fileMtime)) {
        errOut = "cannot stat BSP file: " + bspPath;
        return false;
    }
    if (out.fileSize < sizeof(BspHeader) || out.fileSize > 512ULL * 1024ULL * 1024ULL) {
        errOut = "invalid BSP file size";
        return false;
    }

    std::ifstream ifs(bspPath, std::ios::binary);
    if (!ifs) {
        errOut = "cannot open BSP file: " + bspPath;
        return false;
    }
    std::vector<uint8_t> buf(static_cast<size_t>(out.fileSize));
    if (!ifs.read(reinterpret_cast<char*>(buf.data()), static_cast<std::streamsize>(buf.size()))) {
        errOut = "failed reading BSP file";
        return false;
    }

    BspHeader hdr {};
    std::memcpy(&hdr, buf.data(), sizeof(BspHeader));
    if (hdr.ident != VBSP_IDENT) {
        errOut = "not a Source VBSP file";
        return false;
    }
    if (hdr.version < 19 || hdr.version > 21) {
        errOut = "unsupported VBSP version: " + std::to_string(hdr.version);
        return false;
    }

    std::vector<Vec3f> bspVerts;
    std::vector<TexInfo> texInfos;
    std::vector<DFace> faces;
    std::vector<DEdge> edges;
    std::vector<int32_t> surfEdges;
    std::vector<DModel> models;
    std::vector<DDispInfo> dispInfos;
    std::vector<DDispVert> dispVerts;

    if (!readLump(buf, hdr.lumps[LUMP_VERTEXES], bspVerts) ||
        !readLump(buf, hdr.lumps[LUMP_TEXINFO], texInfos) ||
        !readLump(buf, hdr.lumps[LUMP_FACES], faces) ||
        !readLump(buf, hdr.lumps[LUMP_EDGES], edges) ||
        !readLump(buf, hdr.lumps[LUMP_SURFEDGES], surfEdges) ||
        !readLump(buf, hdr.lumps[LUMP_MODELS], models)) {
        errOut = "corrupt core BSP lumps";
        return false;
    }
    // Displacements are optional
    readLump(buf, hdr.lumps[LUMP_DISPINFO], dispInfos);
    readLump(buf, hdr.lumps[LUMP_DISP_VERTS], dispVerts);

    if (models.empty() || bspVerts.empty() || faces.empty()) {
        errOut = "BSP contains no world geometry";
        return false;
    }

    const float big = std::numeric_limits<float>::max();
    out.bmin[0] = out.bmin[1] = out.bmin[2] = big;
    out.bmax[0] = out.bmax[1] = out.bmax[2] = -big;

    // Map BSP vertices directly into out.verts first so brush faces share indices cleanly
    out.verts.reserve(bspVerts.size() * 3 + dispVerts.size() * 3);
    out.tris.reserve(faces.size() * 6 + dispVerts.size() * 6);

    std::vector<int> bspVertToOut(bspVerts.size(), -1);
    auto getWorldVertIdx = [&](uint16_t bspIdx) -> int {
        if (bspIdx >= bspVerts.size()) return -1;
        int mapped = bspVertToOut[bspIdx];
        if (mapped < 0) {
            mapped = appendRecastVert(out, bspVerts[bspIdx]);
            bspVertToOut[bspIdx] = mapped;
        }
        return mapped;
    };

    const DModel& world = models[0];
    const int firstFace = std::max(0, world.firstface);
    const int endFace = std::min(static_cast<int>(faces.size()), firstFace + world.numfaces);
    const int32_t skipFlags = SURF_SKY | SURF_SKY2D | SURF_HINT | SURF_SKIP | SURF_TRIGGER | SURF_NODRAW;

    std::vector<uint16_t> faceVerts;
    faceVerts.reserve(32);

    for (int fi = firstFace; fi < endFace; ++fi) {
        const DFace& f = faces[fi];
        if (f.numedges < 3 || f.firstedge < 0) continue;
        if (static_cast<size_t>(f.firstedge) > surfEdges.size() ||
            static_cast<size_t>(f.numedges) > surfEdges.size() - static_cast<size_t>(f.firstedge)) {
            continue;
        }

        // Skip non-walkable utility/sky faces on static brushes
        if (f.dispinfo < 0 && f.texinfo >= 0 && static_cast<size_t>(f.texinfo) < texInfos.size()) {
            if ((texInfos[f.texinfo].flags & skipFlags) != 0) {
                continue;
            }
        }

        faceVerts.clear();
        for (int e = 0; e < f.numedges; ++e) {
            const int32_t se = surfEdges[static_cast<size_t>(f.firstedge) + static_cast<size_t>(e)];
            const size_t eIdx = (se >= 0)
                ? static_cast<size_t>(se)
                : static_cast<size_t>(-static_cast<int64_t>(se));
            if (eIdx >= edges.size()) {
                faceVerts.clear();
                break;
            }
            const uint16_t vIdx = (se >= 0) ? edges[eIdx].v[0] : edges[eIdx].v[1];
            faceVerts.push_back(vIdx);
        }
        if (faceVerts.size() < 3) continue;

        if (f.dispinfo >= 0 && static_cast<size_t>(f.dispinfo) < dispInfos.size()) {
            // Displacement surface (must be a 4-vertex quad)
            if (faceVerts.size() != 4) continue;
            const DDispInfo& di = dispInfos[f.dispinfo];
            if (di.power < 2 || di.power > 4) continue;
            const int dim = (1 << di.power) + 1;
            const int gridCount = dim * dim;
            if (di.dispVertStart < 0 ||
                static_cast<size_t>(di.dispVertStart) > dispVerts.size() ||
                static_cast<size_t>(gridCount) > dispVerts.size() - static_cast<size_t>(di.dispVertStart)) {
                continue;
            }

            Vec3f corners[4];
            bool badCorner = false;
            for (int c = 0; c < 4; ++c) {
                if (faceVerts[c] >= bspVerts.size()) {
                    badCorner = true;
                    break;
                }
                corners[c] = bspVerts[faceVerts[c]];
            }
            if (badCorner) continue;
            // Rotate quad corners so corners[0] matches di.startPosition
            int bestCorner = 0;
            float bestD2 = distSqr3(corners[0], di.startPosition);
            for (int c = 1; c < 4; ++c) {
                const float d2 = distSqr3(corners[c], di.startPosition);
                if (d2 < bestD2) {
                    bestD2 = d2;
                    bestCorner = c;
                }
            }
            Vec3f c0 = corners[(bestCorner + 0) & 3];
            Vec3f c1 = corners[(bestCorner + 1) & 3];
            Vec3f c2 = corners[(bestCorner + 2) & 3];
            Vec3f c3 = corners[(bestCorner + 3) & 3];

            std::vector<int> gridIndices(static_cast<size_t>(gridCount));
            const float inv = 1.0f / static_cast<float>(dim - 1);
            for (int y = 0; y < dim; ++y) {
                const float ty = static_cast<float>(y) * inv;
                const Vec3f edgeL = lerp3(c0, c1, ty);
                const Vec3f edgeR = lerp3(c3, c2, ty);
                for (int x = 0; x < dim; ++x) {
                    const float tx = static_cast<float>(x) * inv;
                    Vec3f p = lerp3(edgeL, edgeR, tx);
                    const DDispVert& dv = dispVerts[di.dispVertStart + y * dim + x];
                    p.x += dv.vec[0] * dv.dist;
                    p.y += dv.vec[1] * dv.dist;
                    p.z += dv.vec[2] * dv.dist;
                    gridIndices[static_cast<size_t>(y * dim + x)] = appendRecastVert(out, p);
                }
            }

            // Source quad corners wind CW from front: reverse to CCW for Recast upward normals
            for (int y = 0; y < dim - 1; ++y) {
                for (int x = 0; x < dim - 1; ++x) {
                    const int i00 = gridIndices[static_cast<size_t>(y * dim + x)];
                    const int i10 = gridIndices[static_cast<size_t>(y * dim + (x + 1))];
                    const int i01 = gridIndices[static_cast<size_t>((y + 1) * dim + x)];
                    const int i11 = gridIndices[static_cast<size_t>((y + 1) * dim + (x + 1))];
                    // Note: c0->c1 is +y (CW step), c0->c3 is +x (CCW step), so (i00, i10, i11) is CCW!
                    out.tris.push_back(i00);
                    out.tris.push_back(i10);
                    out.tris.push_back(i11);

                    out.tris.push_back(i00);
                    out.tris.push_back(i11);
                    out.tris.push_back(i01);
                }
            }
            ++out.dispFaceCount;
            continue;
        }

        // Static world brush face: fan-triangulate reversed (CW -> CCW for Recast)
        const int v0 = getWorldVertIdx(faceVerts[0]);
        if (v0 < 0) continue;
        for (size_t k = 1; k + 1 < faceVerts.size(); ++k) {
            const int v1 = getWorldVertIdx(faceVerts[k]);
            const int v2 = getWorldVertIdx(faceVerts[k + 1]);
            if (v1 < 0 || v2 < 0) continue;
            out.tris.push_back(v0);
            out.tris.push_back(v2);
            out.tris.push_back(v1);
        }
        ++out.worldFaceCount;
    }

    // Include solid prop_static (.phy) collision geometry without expanding world bounds.
    StaticPropStats propStats;
    appendStaticPropGeometry(buf, bspPath, out, &propStats);
    out.propStaticCount = propStats.loadedProps;
    out.propSolidCount = propStats.solidProps;
    out.propMissingPhyCount = propStats.missingPhyModels;
    out.propPakPhyCount = propStats.fromPakCount;
    out.propVpkPhyCount = propStats.fromVpkCount;
    out.propTriCount = propStats.triCount;

    if (out.tris.empty() || out.verts.empty()) {
        errOut = "extracted zero walkable triangles from BSP";
        return false;
    }
    return true;
}

} // namespace zsnav
