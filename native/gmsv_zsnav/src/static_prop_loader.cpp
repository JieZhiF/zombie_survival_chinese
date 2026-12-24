#include "static_prop_loader.h"
#include "bsp_loader.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <limits>
#include <sys/stat.h>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace zsnav {

namespace {

constexpr int HEADER_LUMPS = 64;
constexpr int LUMP_GAME_LUMP = 35;
constexpr int LUMP_PAKFILE   = 40;

constexpr uint32_t GAMELUMP_SPRP = 0x73707270u; // 'sprp' (little-endian int from 's','p','r','p' reversed in VBSP)
constexpr uint32_t VPK_SIGNATURE = 0x55AA1234u;
constexpr uint16_t VPK_INLINE_ARCHIVE = 0x7FFFu;

constexpr uint32_t ZIP_EOCD_SIG = 0x06054B50u;
constexpr uint32_t ZIP_CD_SIG   = 0x02014B50u;
constexpr uint32_t ZIP_LFH_SIG  = 0x04034B50u;

constexpr uint32_t PHY_VPHY_IDENT = 0x59485056u; // "VPHY"
constexpr float IVP_METERS_TO_INCH = 1.0f / 0.0254f; // 39.37007874f
constexpr float DEG_TO_RAD = 3.14159265358979323846f / 180.0f;
constexpr float MIN_PROP_MAX_EXTENT = 16.0f; // Skip tiny debris (cans/bottles)
constexpr int MAX_PROPS_PER_MAP = 16384;
constexpr int MAX_TRIS_PER_MODEL = 4096;

#pragma pack(push, 1)
struct LumpEntryRaw {
    int32_t fileofs;
    int32_t filelen;
    int32_t version;
    char fourCC[4];
};

struct BspHeaderRaw {
    uint32_t ident;
    int32_t version;
    LumpEntryRaw lumps[HEADER_LUMPS];
    int32_t mapRevision;
};

struct GameLumpEntry {
    uint32_t id;
    uint16_t flags;
    uint16_t version;
    int32_t fileofs;
    int32_t filelen;
};
#pragma pack(pop)

static_assert(sizeof(GameLumpEntry) == 16, "GameLumpEntry size mismatch");

inline uint16_t readU16(const uint8_t* p) {
    uint16_t v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

inline uint32_t readU32(const uint8_t* p) {
    uint32_t v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

inline int16_t readI16(const uint8_t* p) {
    int16_t v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

inline int32_t readI32(const uint8_t* p) {
    int32_t v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

inline float readF32(const uint8_t* p) {
    float v;
    std::memcpy(&v, p, sizeof(v));
    return v;
}

bool fileExists(const std::string& path) {
    struct stat st {};
    return ::stat(path.c_str(), &st) == 0;
}

std::string normalizePath(const std::string& in) {
    std::string out;
    out.reserve(in.size());
    for (unsigned char ch : in) {
        if (ch == '\\') {
            out.push_back('/');
        } else {
            out.push_back(static_cast<char>(std::tolower(ch)));
        }
    }
    return out;
}

std::string modelToPhyPath(const std::string& mdlPath) {
    std::string p = normalizePath(mdlPath);
    if (p.size() >= 4 && p.compare(p.size() - 4, 4, ".mdl") == 0) {
        p.replace(p.size() - 4, 4, ".phy");
    } else {
        p += ".phy";
    }
    return p;
}

std::string dirName(const std::string& path) {
    const size_t pos = path.find_last_of("/\\");
    if (pos == std::string::npos) return ".";
    if (pos == 0) return "/";
    return path.substr(0, pos);
}

// ---------- VPK reader (indexes ONLY .phy entries across v1/v2 _dir.vpk archives) ----------

struct VpkPhyEntry {
    std::string dirPath;
    uint16_t archiveIdx = 0;
    uint32_t entryOffset = 0;
    uint32_t entryLength = 0;
    std::vector<uint8_t> preload;
};

struct VpkPhyIndex {
    std::unordered_map<std::string, VpkPhyEntry> entries;

    static std::string readCStr(const uint8_t* data, size_t len, size_t& pos) {
        std::string s;
        while (pos < len) {
            const uint8_t c = data[pos++];
            if (c == 0) break;
            s.push_back(static_cast<char>(c));
        }
        return s;
    }

    void addDirVpk(const std::string& dirPath) {
        if (!fileExists(dirPath)) return;
        std::ifstream ifs(dirPath, std::ios::binary | std::ios::ate);
        if (!ifs) return;
        const std::streamoff fsz = ifs.tellg();
        if (fsz < 12 || fsz > 32 * 1024 * 1024) return;
        ifs.seekg(0, std::ios::beg);
        std::vector<uint8_t> buf(static_cast<size_t>(fsz));
        if (!ifs.read(reinterpret_cast<char*>(buf.data()), fsz)) return;

        const uint32_t sig = readU32(buf.data());
        const uint32_t ver = readU32(buf.data() + 4);
        const uint32_t treeSize = readU32(buf.data() + 8);
        if (sig != VPK_SIGNATURE || (ver != 1 && ver != 2)) return;

        const size_t hdrSize = (ver == 2) ? 28 : 12;
        if (hdrSize + treeSize > buf.size()) return;

        size_t pos = hdrSize;
        const size_t treeEnd = hdrSize + treeSize;

        while (pos < treeEnd) {
            const std::string ext = readCStr(buf.data(), treeEnd, pos);
            if (ext.empty()) break;
            const bool isPhy = (ext.size() == 3 &&
                                std::tolower(static_cast<unsigned char>(ext[0])) == 'p' &&
                                std::tolower(static_cast<unsigned char>(ext[1])) == 'h' &&
                                std::tolower(static_cast<unsigned char>(ext[2])) == 'y');
            while (pos < treeEnd) {
                const std::string dir = readCStr(buf.data(), treeEnd, pos);
                if (dir.empty()) break;
                while (pos < treeEnd) {
                    const std::string name = readCStr(buf.data(), treeEnd, pos);
                    if (name.empty()) break;
                    if (pos + 18 > treeEnd) return;
                    // crc(4), preloadBytes(2), archiveIdx(2), entryOff(4), entryLen(4), terminator(2)
                    const uint16_t preloadBytes = readU16(buf.data() + pos + 4);
                    const uint16_t archiveIdx   = readU16(buf.data() + pos + 6);
                    const uint32_t entryOff     = readU32(buf.data() + pos + 8);
                    const uint32_t entryLen     = readU32(buf.data() + pos + 12);
                    pos += 18;
                    if (pos + preloadBytes > treeEnd) return;
                    if (isPhy) {
                        std::string fullPath;
                        if (dir != " ") {
                            fullPath.reserve(dir.size() + 1 + name.size() + 4);
                            fullPath += dir;
                            fullPath.push_back('/');
                        }
                        fullPath += name;
                        fullPath += ".phy";
                        fullPath = normalizePath(fullPath);

                        if (entries.find(fullPath) == entries.end()) {
                            VpkPhyEntry e;
                            e.dirPath = dirPath;
                            e.archiveIdx = archiveIdx;
                            e.entryOffset = entryOff;
                            e.entryLength = entryLen;
                            if (preloadBytes > 0) {
                                e.preload.assign(buf.data() + pos, buf.data() + pos + preloadBytes);
                            }
                            entries.emplace(std::move(fullPath), std::move(e));
                        }
                    }
                    pos += preloadBytes;
                }
            }
        }
    }

    bool readPhy(const std::string& phyPath, std::vector<uint8_t>& out) const {
        out.clear();
        auto it = entries.find(phyPath);
        if (it == entries.end()) return false;
        const VpkPhyEntry& e = it->second;
        if (e.entryLength > 16u * 1024u * 1024u) return false;
        out.reserve(e.preload.size() + e.entryLength);
        out.insert(out.end(), e.preload.begin(), e.preload.end());
        if (e.entryLength == 0 || e.archiveIdx == VPK_INLINE_ARCHIVE) {
            return !out.empty();
        }
        // Build `<base>_NNN.vpk` path from `<base>_dir.vpk`
        std::string archPath = e.dirPath;
        const size_t suffix = archPath.rfind("_dir.vpk");
        if (suffix == std::string::npos) return false;
        char numBuf[16];
        std::snprintf(numBuf, sizeof(numBuf), "_%03u.vpk", static_cast<unsigned>(e.archiveIdx));
        archPath.replace(suffix, 8, numBuf);

        std::ifstream ifs(archPath, std::ios::binary);
        if (!ifs) return false;
        ifs.seekg(static_cast<std::streamoff>(e.entryOffset), std::ios::beg);
        const size_t oldSz = out.size();
        out.resize(oldSz + e.entryLength);
        if (!ifs.read(reinterpret_cast<char*>(out.data() + oldSz), static_cast<std::streamsize>(e.entryLength))) {
            out.clear();
            return false;
        }
        return true;
    }
};

// Cache VPK directory index globally per serverRoot so multi-map CLI bakes index once.
const VpkPhyIndex& getVpkIndexForRoot(const std::string& root) {
    static std::unordered_map<std::string, VpkPhyIndex> s_cache;
    auto it = s_cache.find(root);
    if (it != s_cache.end()) return it->second;

    VpkPhyIndex idx;
    // Search order mirrors Garry's Mod mount priority (garrysmod -> fallbacks -> hl2 -> cstrike)
    const char* relVpks[] = {
        "/garrysmod/garrysmod_dir.vpk",
        "/garrysmod/fallbacks_dir.vpk",
        "/sourceengine/hl2_misc_dir.vpk",
        "/sourceengine/content_hl2_dir.vpk",
        "/sourceengine/content_cstrike_dir.vpk",
    };
    for (const char* rel : relVpks) {
        idx.addDirVpk(root + rel);
    }
    auto ins = s_cache.emplace(root, std::move(idx));
    return ins.first->second;
}

std::string findServerRoot(const std::string& bspPath) {
    auto looksLikeServerRoot = [](const std::string& dir) -> bool {
        return fileExists(dir + "/sourceengine/hl2_misc_dir.vpk") ||
               fileExists(dir + "/sourceengine/content_hl2_dir.vpk") ||
               fileExists(dir + "/garrysmod/garrysmod_dir.vpk");
    };
    if (looksLikeServerRoot(".")) return ".";

    std::string cur = dirName(bspPath);
    for (int depth = 0; depth < 6; ++depth) {
        if (looksLikeServerRoot(cur)) return cur;
        std::string parent = dirName(cur);
        if (parent == cur) break;
        cur = parent;
    }
    return "";
}

// ---------- BSP LUMP_PAKFILE (40) zero-copy ZIP index (STORE method 0) ----------

struct PakPhySlice {
    size_t offset = 0; // relative to bspBuf start
    size_t length = 0;
};

void indexPakfilePhyEntries(const std::vector<uint8_t>& bspBuf,
                            const LumpEntryRaw& pakLump,
                            std::unordered_map<std::string, PakPhySlice>& out) {
    out.clear();
    if (pakLump.filelen < 22 || pakLump.fileofs < 0) return;
    const size_t base = static_cast<size_t>(pakLump.fileofs);
    const size_t len = static_cast<size_t>(pakLump.filelen);
    if (base + len > bspBuf.size()) return;
    const uint8_t* pak = bspBuf.data() + base;

    // Scan backwards up to 65557 bytes for EOCD signature PK\x05\x06
    const size_t scanBack = std::min(len, static_cast<size_t>(65557));
    size_t eocd = len;
    for (size_t i = len - 22; ; --i) {
        if (readU32(pak + i) == ZIP_EOCD_SIG) {
            eocd = i;
            break;
        }
        if (i == 0 || (len - i) >= scanBack) break;
    }
    if (eocd >= len || eocd + 22 > len) return;

    const uint32_t cdSize = readU32(pak + eocd + 12);
    const uint32_t cdOff  = readU32(pak + eocd + 16);
    if (static_cast<size_t>(cdOff) + static_cast<size_t>(cdSize) > len) return;

    size_t pos = cdOff;
    const size_t cdEnd = static_cast<size_t>(cdOff) + static_cast<size_t>(cdSize);
    while (pos + 46 <= cdEnd) {
        if (readU32(pak + pos) != ZIP_CD_SIG) break;
        const uint16_t method   = readU16(pak + pos + 10);
        const uint32_t compSize = readU32(pak + pos + 20);
        const uint16_t nameLen  = readU16(pak + pos + 28);
        const uint16_t extraLen = readU16(pak + pos + 30);
        const uint16_t cmtLen   = readU16(pak + pos + 32);
        const uint32_t lfhOff   = readU32(pak + pos + 42);
        if (pos + 46 + nameLen > cdEnd) break;

        if (method == 0 && nameLen >= 4 && lfhOff + 30 <= len) {
            std::string name(reinterpret_cast<const char*>(pak + pos + 46), nameLen);
            name = normalizePath(name);
            if (name.size() >= 4 && name.compare(name.size() - 4, 4, ".phy") == 0) {
                if (readU32(pak + lfhOff) == ZIP_LFH_SIG) {
                    const uint16_t lfhNameLen  = readU16(pak + lfhOff + 26);
                    const uint16_t lfhExtraLen = readU16(pak + lfhOff + 28);
                    const size_t dataOff = static_cast<size_t>(lfhOff) + 30 + lfhNameLen + lfhExtraLen;
                    if (dataOff + compSize <= len) {
                        out[name] = {base + dataOff, static_cast<size_t>(compSize)};
                    }
                }
            }
        }
        pos += 46 + nameLen + extraLen + cmtLen;
    }
}

// ---------- IVP .phy convex hull triangle extractor ----------

struct LocalVec3 {
    float x, y, z;
};

struct LocalPhyMesh {
    bool valid = false;
    std::vector<LocalVec3> tris; // 3 * numTris, Source local space
    float maxExtent = 0.0f;
};

inline LocalVec3 ivpToSourceLocal(float x, float y, float z) {
    // Verified bit-for-bit against Source MDL hull_min/hull_max on truck002a_cab & mar_fence4a_static:
    // (x, z, -y) * (1 / 0.0254), det = +1 (preserves outward CCW winding).
    return {x * IVP_METERS_TO_INCH, z * IVP_METERS_TO_INCH, -y * IVP_METERS_TO_INCH};
}

bool parsePhyMesh(const uint8_t* data, size_t len, LocalPhyMesh& out) {
    out = LocalPhyMesh{};
    if (!data || len < 16) return false;
    const int32_t hdrSize    = readI32(data + 0);
    const int32_t solidCount = readI32(data + 8);
    if (hdrSize < 16 || static_cast<size_t>(hdrSize) > len) return false;
    if (solidCount <= 0 || solidCount > 256) return false;

    float bmin[3] = {std::numeric_limits<float>::max(), std::numeric_limits<float>::max(), std::numeric_limits<float>::max()};
    float bmax[3] = {-std::numeric_limits<float>::max(), -std::numeric_limits<float>::max(), -std::numeric_limits<float>::max()};

    size_t pos = static_cast<size_t>(hdrSize);
    std::vector<size_t> stack;
    std::unordered_set<size_t> visited;

    for (int32_t s = 0; s < solidCount; ++s) {
        if (pos + 4 > len) break;
        const int32_t solidSize = readI32(data + pos);
        pos += 4;
        if (solidSize <= 76 || pos + static_cast<size_t>(solidSize) > len) break;
        const size_t solidEnd = pos + static_cast<size_t>(solidSize);

        const uint32_t vphy = readU32(data + pos + 0);
        const int16_t modelType = readI16(data + pos + 6);
        if (vphy != PHY_VPHY_IDENT || modelType != 0) {
            pos = solidEnd;
            continue;
        }

        const size_t surfOff = pos + 28;
        if (surfOff + 48 > solidEnd) {
            pos = solidEnd;
            continue;
        }
        const int32_t offRoot = readI32(data + surfOff + 32);
        const int64_t rootAbs = static_cast<int64_t>(surfOff) + static_cast<int64_t>(offRoot);
        if (rootAbs <= static_cast<int64_t>(surfOff) || static_cast<size_t>(rootAbs) + 28 > solidEnd) {
            pos = solidEnd;
            continue;
        }

        stack.clear();
        visited.clear();
        stack.push_back(static_cast<size_t>(rootAbs));

        while (!stack.empty()) {
            const size_t nodeOff = stack.back();
            stack.pop_back();
            if (nodeOff + 28 > solidEnd || !visited.insert(nodeOff).second) continue;

            const int32_t offRight = readI32(data + nodeOff + 0);
            const int32_t offLedge = readI32(data + nodeOff + 4);
            if (offRight == 0) {
                const int64_t ledgeAbs = static_cast<int64_t>(nodeOff) + static_cast<int64_t>(offLedge);
                if (ledgeAbs < static_cast<int64_t>(surfOff) || static_cast<size_t>(ledgeAbs) + 16 > solidEnd) continue;
                const size_t loff = static_cast<size_t>(ledgeAbs);
                const int32_t cPointOff = readI32(data + loff + 0);
                const int16_t nTris     = readI16(data + loff + 12);
                if (nTris <= 0 || nTris > MAX_TRIS_PER_MODEL) continue;
                if (loff + 16 + static_cast<size_t>(nTris) * 16 > solidEnd) continue;
                const int64_t ptsBase = static_cast<int64_t>(loff) + static_cast<int64_t>(cPointOff);
                if (ptsBase < static_cast<int64_t>(surfOff)) continue;

                for (int16_t ti = 0; ti < nTris; ++ti) {
                    if (out.tris.size() >= static_cast<size_t>(MAX_TRIS_PER_MODEL) * 3) break;
                    const size_t toff = loff + 16 + static_cast<size_t>(ti) * 16;
                    const uint16_t i0 = readU16(data + toff + 4);
                    const uint16_t i1 = readU16(data + toff + 8);
                    const uint16_t i2 = readU16(data + toff + 12);

                    const size_t p0Off = static_cast<size_t>(ptsBase) + static_cast<size_t>(i0) * 16;
                    const size_t p1Off = static_cast<size_t>(ptsBase) + static_cast<size_t>(i1) * 16;
                    const size_t p2Off = static_cast<size_t>(ptsBase) + static_cast<size_t>(i2) * 16;
                    if (p0Off + 12 > solidEnd || p1Off + 12 > solidEnd || p2Off + 12 > solidEnd) continue;

                    const LocalVec3 v0 = ivpToSourceLocal(readF32(data + p0Off), readF32(data + p0Off + 4), readF32(data + p0Off + 8));
                    const LocalVec3 v1 = ivpToSourceLocal(readF32(data + p1Off), readF32(data + p1Off + 4), readF32(data + p1Off + 8));
                    const LocalVec3 v2 = ivpToSourceLocal(readF32(data + p2Off), readF32(data + p2Off + 4), readF32(data + p2Off + 8));

                    if (!std::isfinite(v0.x) || !std::isfinite(v0.y) || !std::isfinite(v0.z) ||
                        !std::isfinite(v1.x) || !std::isfinite(v1.y) || !std::isfinite(v1.z) ||
                        !std::isfinite(v2.x) || !std::isfinite(v2.y) || !std::isfinite(v2.z)) {
                        continue;
                    }

                    out.tris.push_back(v0);
                    out.tris.push_back(v1);
                    out.tris.push_back(v2);

                    for (const LocalVec3& v : {v0, v1, v2}) {
                        bmin[0] = std::min(bmin[0], v.x); bmax[0] = std::max(bmax[0], v.x);
                        bmin[1] = std::min(bmin[1], v.y); bmax[1] = std::max(bmax[1], v.y);
                        bmin[2] = std::min(bmin[2], v.z); bmax[2] = std::max(bmax[2], v.z);
                    }
                }
            } else {
                const size_t leftOff = nodeOff + 28;
                const int64_t rightAbs = static_cast<int64_t>(nodeOff) + static_cast<int64_t>(offRight);
                if (leftOff + 28 <= solidEnd) stack.push_back(leftOff);
                if (rightAbs > static_cast<int64_t>(surfOff) && static_cast<size_t>(rightAbs) + 28 <= solidEnd) {
                    stack.push_back(static_cast<size_t>(rightAbs));
                }
            }
        }
        pos = solidEnd;
    }

    if (out.tris.size() >= 3) {
        out.valid = true;
        out.maxExtent = std::max({bmax[0] - bmin[0], bmax[1] - bmin[1], bmax[2] - bmin[2]});
    }
    return out.valid;
}

// Source AngleMatrix: R = Rz(yaw) * Ry(pitch) * Rx(roll)
inline void makeSourceAngleMatrix(float pitchDeg, float yawDeg, float rollDeg, float m[3][3]) {
    const float sp = std::sin(pitchDeg * DEG_TO_RAD);
    const float cp = std::cos(pitchDeg * DEG_TO_RAD);
    const float sy = std::sin(yawDeg * DEG_TO_RAD);
    const float cy = std::cos(yawDeg * DEG_TO_RAD);
    const float sr = std::sin(rollDeg * DEG_TO_RAD);
    const float cr = std::cos(rollDeg * DEG_TO_RAD);

    m[0][0] = cp * cy;
    m[0][1] = sr * sp * cy - cr * sy;
    m[0][2] = cr * sp * cy + sr * sy;

    m[1][0] = cp * sy;
    m[1][1] = sr * sp * sy + cr * cy;
    m[1][2] = cr * sp * sy - sr * cy;

    m[2][0] = -sp;
    m[2][1] = sr * cp;
    m[2][2] = cr * cp;
}

inline void transformAndToRecast(const LocalVec3& lv, const float m[3][3],
                                 float scale, float ox, float oy, float oz, float out[3]) {
    const float lx = lv.x * scale;
    const float ly = lv.y * scale;
    const float lz = lv.z * scale;
    const float sx = m[0][0] * lx + m[0][1] * ly + m[0][2] * lz + ox;
    const float sy = m[1][0] * lx + m[1][1] * ly + m[1][2] * lz + oy;
    const float sz = m[2][0] * lx + m[2][1] * ly + m[2][2] * lz + oz;
    sourceToRecast(sx, sy, sz, out);
}

} // namespace

bool appendStaticPropGeometry(const std::vector<uint8_t>& bspBuf,
                              const std::string& bspPath,
                              BspGeometry& geom,
                              StaticPropStats* statsOut) {
    StaticPropStats stats;
    if (bspBuf.size() < sizeof(BspHeaderRaw)) return true;

    BspHeaderRaw hdr {};
    std::memcpy(&hdr, bspBuf.data(), sizeof(BspHeaderRaw));

    const LumpEntryRaw& glLump = hdr.lumps[LUMP_GAME_LUMP];
    if (glLump.fileofs < 0 || glLump.filelen < 4) return true;
    const size_t glBase = static_cast<size_t>(glLump.fileofs);
    const size_t glLen  = static_cast<size_t>(glLump.filelen);
    if (glBase + glLen > bspBuf.size()) return true;

    const int32_t glCount = readI32(bspBuf.data() + glBase);
    if (glCount <= 0 || glCount > 64) return true;
    if (4 + static_cast<size_t>(glCount) * sizeof(GameLumpEntry) > glLen) return true;

    bool foundSprp = false;
    GameLumpEntry sprp {};
    for (int32_t i = 0; i < glCount; ++i) {
        GameLumpEntry e {};
        std::memcpy(&e, bspBuf.data() + glBase + 4 + static_cast<size_t>(i) * sizeof(GameLumpEntry), sizeof(e));
        if (e.id == GAMELUMP_SPRP && e.flags == 0 && e.fileofs >= 0 && e.filelen >= 12) {
            sprp = e;
            foundSprp = true;
            break;
        }
    }
    if (!foundSprp) return true;

    const size_t spBase = static_cast<size_t>(sprp.fileofs);
    const size_t spEnd  = spBase + static_cast<size_t>(sprp.filelen);
    if (spEnd > bspBuf.size()) return true;

    size_t pos = spBase;
    const int32_t dictCount = readI32(bspBuf.data() + pos);
    pos += 4;
    if (dictCount <= 0 || dictCount > 8192) return true;
    if (pos + static_cast<size_t>(dictCount) * 128 > spEnd) return true;

    std::vector<std::string> dict(static_cast<size_t>(dictCount));
    for (int32_t i = 0; i < dictCount; ++i) {
        const char* s = reinterpret_cast<const char*>(bspBuf.data() + pos);
        const size_t sLen = ::strnlen(s, 128);
        dict[static_cast<size_t>(i)] = normalizePath(std::string(s, sLen));
        pos += 128;
    }

    if (pos + 4 > spEnd) return true;
    const int32_t leafCount = readI32(bspBuf.data() + pos);
    pos += 4;
    if (leafCount < 0 || pos + static_cast<size_t>(leafCount) * 2 > spEnd) return true;
    pos += static_cast<size_t>(leafCount) * 2;

    if (pos + 4 > spEnd) return true;
    const int32_t propCount = readI32(bspBuf.data() + pos);
    pos += 4;
    if (propCount <= 0 || propCount > MAX_PROPS_PER_MAP) return true;

    const size_t rem = spEnd - pos;
    const size_t stride = rem / static_cast<size_t>(propCount);
    if (stride < 56 || stride > 128 || (rem % static_cast<size_t>(propCount)) != 0) return true;

    // Build pakfile STORE .phy index and locate server VPK root once
    std::unordered_map<std::string, PakPhySlice> pakPhys;
    indexPakfilePhyEntries(bspBuf, hdr.lumps[LUMP_PAKFILE], pakPhys);

    const std::string serverRoot = findServerRoot(bspPath);
    const VpkPhyIndex* vpkIdx = serverRoot.empty() ? nullptr : &getVpkIndexForRoot(serverRoot);

    std::unordered_map<std::string, LocalPhyMesh> phyCache;
    std::vector<uint8_t> vpkBuf;

    // Preserve world bounds from brush/displacement geometry so skybox props never bloat tile grid.
    const float wMinX = geom.bmin[0] - 16.0f, wMaxX = geom.bmax[0] + 16.0f;
    const float wMinY = geom.bmin[1] - 16.0f, wMaxY = geom.bmax[1] + 16.0f;
    const float wMinZ = geom.bmin[2] - 16.0f, wMaxZ = geom.bmax[2] + 16.0f;

    for (int32_t i = 0; i < propCount; ++i) {
        const uint8_t* p = bspBuf.data() + pos + static_cast<size_t>(i) * stride;
        const uint16_t propType = readU16(p + 24);
        const uint8_t solid     = p[30];
        if (solid == 0 || propType >= dict.size()) continue;
        ++stats.solidProps;

        const std::string& mdlPath = dict[propType];
        auto cit = phyCache.find(mdlPath);
        if (cit == phyCache.end()) {
            LocalPhyMesh mesh;
            const std::string phyPath = modelToPhyPath(mdlPath);

            auto pit = pakPhys.find(phyPath);
            if (pit != pakPhys.end()) {
                if (parsePhyMesh(bspBuf.data() + pit->second.offset, pit->second.length, mesh)) {
                    ++stats.fromPakCount;
                }
            } else if (vpkIdx && vpkIdx->readPhy(phyPath, vpkBuf)) {
                if (parsePhyMesh(vpkBuf.data(), vpkBuf.size(), mesh)) {
                    ++stats.fromVpkCount;
                }
            }
            if (!mesh.valid) {
                ++stats.missingPhyModels;
            }
            cit = phyCache.emplace(mdlPath, std::move(mesh)).first;
        }

        const LocalPhyMesh& mesh = cit->second;
        if (!mesh.valid) continue;

        float scale = 1.0f;
        if (sprp.version >= 11 && stride >= 76) {
            const float s = readF32(p + 72);
            if (std::isfinite(s) && s >= 0.05f && s <= 20.0f) {
                scale = s;
            }
        }
        if (mesh.maxExtent * scale < MIN_PROP_MAX_EXTENT) {
            ++stats.skippedTinyCount;
            continue;
        }

        const float ox = readF32(p + 0),  oy = readF32(p + 4),  oz = readF32(p + 8);
        const float ax = readF32(p + 12), ay = readF32(p + 16), az = readF32(p + 20);
        if (!std::isfinite(ox) || !std::isfinite(oy) || !std::isfinite(oz)) continue;

        float rot[3][3];
        makeSourceAngleMatrix(ax, ay, az, rot);

        const size_t nTris = mesh.tris.size() / 3;
        bool anyInside = false;
        const size_t baseVertFloat = geom.verts.size();
        const size_t baseTriIdx = geom.tris.size();

        geom.verts.reserve(baseVertFloat + mesh.tris.size() * 3);
        geom.tris.reserve(baseTriIdx + nTris * 3);

        for (size_t ti = 0; ti < nTris; ++ti) {
            float rv0[3], rv1[3], rv2[3];
            transformAndToRecast(mesh.tris[ti * 3 + 0], rot, scale, ox, oy, oz, rv0);
            transformAndToRecast(mesh.tris[ti * 3 + 1], rot, scale, ox, oy, oz, rv1);
            transformAndToRecast(mesh.tris[ti * 3 + 2], rot, scale, ox, oy, oz, rv2);

            const float minX = std::min({rv0[0], rv1[0], rv2[0]});
            const float maxX = std::max({rv0[0], rv1[0], rv2[0]});
            const float minY = std::min({rv0[1], rv1[1], rv2[1]});
            const float maxY = std::max({rv0[1], rv1[1], rv2[1]});
            const float minZ = std::min({rv0[2], rv1[2], rv2[2]});
            const float maxZ = std::max({rv0[2], rv1[2], rv2[2]});
            if (maxX < wMinX || minX > wMaxX || maxY < wMinY || minY > wMaxY || maxZ < wMinZ || minZ > wMaxZ) {
                continue;
            }
            anyInside = true;
            const int vi = static_cast<int>(geom.verts.size() / 3);
            geom.verts.push_back(rv0[0]); geom.verts.push_back(rv0[1]); geom.verts.push_back(rv0[2]);
            geom.verts.push_back(rv1[0]); geom.verts.push_back(rv1[1]); geom.verts.push_back(rv1[2]);
            geom.verts.push_back(rv2[0]); geom.verts.push_back(rv2[1]); geom.verts.push_back(rv2[2]);
            // Keep outward CCW winding verified by det=+1 transform chain
            geom.tris.push_back(vi + 0);
            geom.tris.push_back(vi + 1);
            geom.tris.push_back(vi + 2);
            ++stats.triCount;
        }

        if (anyInside) {
            ++stats.loadedProps;
        } else {
            ++stats.skippedBoundsCount;
        }
    }

    if (statsOut) *statsOut = stats;
    return true;
}

} // namespace zsnav
