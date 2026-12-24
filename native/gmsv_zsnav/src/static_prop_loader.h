#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace zsnav {

struct BspGeometry;

struct StaticPropStats {
    int solidProps = 0;
    int loadedProps = 0;
    int missingPhyModels = 0;
    int fromPakCount = 0;
    int fromVpkCount = 0;
    int skippedTinyCount = 0;
    int skippedBoundsCount = 0;
    int triCount = 0;
};

// Parse BSP LUMP_GAME_LUMP (35) `sprp` (prop_static) instances with solid > 0,
// resolve their `.phy` collision geometry from BSP LUMP_PAKFILE (40, STORE) and
// mounted Source VPK archives (sourceengine/ + garrysmod/), and append the
// transformed triangles directly into `geom` without expanding world bounds.
// Safe on missing VPKs/PHYs: returns true with stats even if some models lack .phy.
bool appendStaticPropGeometry(const std::vector<uint8_t>& bspBuf,
                              const std::string& bspPath,
                              BspGeometry& geom,
                              StaticPropStats* statsOut = nullptr);

} // namespace zsnav
