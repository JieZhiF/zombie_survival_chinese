#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace zsnav {

struct BspGeometry {
    // Vertices in Recast coordinate system: (rx = sx, ry = sz, rz = -sy)
    std::vector<float> verts;   // 3 * numVerts
    std::vector<int> tris;      // 3 * numTris (CCW front-facing for Recast)
    float bmin[3] = {0, 0, 0};
    float bmax[3] = {0, 0, 0};
    uint64_t fileSize = 0;
    int64_t fileMtime = 0;
    int worldFaceCount = 0;
    int dispFaceCount = 0;
    int propStaticCount = 0;
    int propSolidCount = 0;
    int propMissingPhyCount = 0;
    int propPakPhyCount = 0;
    int propVpkPhyCount = 0;
    int propTriCount = 0;
};

// Coordinate conversion between Source Engine (Z-up) and Recast (Y-up, right-handed)
inline void sourceToRecast(float sx, float sy, float sz, float out[3]) {
    out[0] = sx;
    out[1] = sz;
    out[2] = -sy;
}

inline void recastToSource(const float in[3], float& sx, float& sy, float& sz) {
    sx = in[0];
    sy = -in[2];
    sz = in[1];
}

// Extract walkable/solid world geometry (Model 0 brush faces + displacements) from a Source VBSP v19-21 file.
bool loadSourceBspGeometry(const std::string& bspPath, BspGeometry& out, std::string& errOut);

// Lightweight file fingerprint (size + mtime) used for disk cache validation.
bool getFileFingerprint(const std::string& path, uint64_t& sizeOut, int64_t& mtimeOut);

} // namespace zsnav
