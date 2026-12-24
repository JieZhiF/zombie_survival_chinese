CXX ?= g++
CXXFLAGS := -O2 -std=c++17 -fPIC -Wall -Wextra -Wno-unused-parameter -pthread
LDFLAGS_SHARED := -shared -static-libstdc++ -static-libgcc -pthread -ldl -Wl,--exclude-libs,ALL

RECAST_DIR := third_party/recastnavigation
INCLUDES := \
	-Isrc \
	-I$(RECAST_DIR)/Recast/Include \
	-I$(RECAST_DIR)/Detour/Include \
	-I$(RECAST_DIR)/DetourTileCache/Include

RECAST_SRCS := $(wildcard $(RECAST_DIR)/Recast/Source/*.cpp)
DETOUR_SRCS := $(wildcard $(RECAST_DIR)/Detour/Source/*.cpp)
TC_SRCS     := $(wildcard $(RECAST_DIR)/DetourTileCache/Source/*.cpp)

CORE_SRCS := src/bsp_loader.cpp src/static_prop_loader.cpp src/nav_engine.cpp
MOD_SRCS  := src/module_main.cpp
CLI_SRCS  := src/cli_test.cpp

BUILD_DIR := build
OBJ_DIR   := $(BUILD_DIR)/obj

VENDOR_OBJS := $(patsubst %.cpp,$(OBJ_DIR)/%.o,$(RECAST_SRCS) $(DETOUR_SRCS) $(TC_SRCS))
CORE_OBJS   := $(patsubst %.cpp,$(OBJ_DIR)/%.o,$(CORE_SRCS))
MOD_OBJS    := $(patsubst %.cpp,$(OBJ_DIR)/%.o,$(MOD_SRCS))
CLI_OBJS    := $(patsubst %.cpp,$(OBJ_DIR)/%.o,$(CLI_SRCS))

TARGET_DLL := $(BUILD_DIR)/gmsv_zsnav_linux64.dll
TARGET_CLI := $(BUILD_DIR)/zsnav_cli_test

.PHONY: all clean

all: $(TARGET_DLL) $(TARGET_CLI)

$(OBJ_DIR)/%.o: %.cpp
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) $(INCLUDES) -c $< -o $@

$(TARGET_DLL): $(VENDOR_OBJS) $(CORE_OBJS) $(MOD_OBJS)
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(LDFLAGS_SHARED) $^ -o $@

$(TARGET_CLI): $(VENDOR_OBJS) $(CORE_OBJS) $(CLI_OBJS)
	@mkdir -p $(BUILD_DIR)
	$(CXX) -pthread -static-libstdc++ -static-libgcc $^ -o $@

clean:
	rm -rf $(BUILD_DIR)
