SHELL := /bin/bash
TOOLS := $(CURDIR)/.tools
export HOME := $(TOOLS)/home
export TMPDIR := $(TOOLS)/tmp
export UV_CACHE_DIR := $(TOOLS)/uv-cache
export UV_PYTHON_INSTALL_DIR := $(TOOLS)/python
export IDF_PATH := $(TOOLS)/esp-idf
export IDF_TOOLS_PATH := $(TOOLS)
export IDF_PYTHON_ENV_PATH := $(TOOLS)/venv
export ESP_ROM_ELF_DIR := $(TOOLS)
export IDF_SKIP_CHECK_SUBMODULES := 1
export IDF_COMPONENT_MANAGER := 0
export PATH := $(TOOLS)/venv/bin:$(TOOLS)/xtensa-esp-elf/bin:$(TOOLS)/qemu/bin:$(TOOLS):$(PATH)
ESP_CLANG := $(TOOLS)/esp-clang/bin/clang
unexport BLOOD_CACHE_DIR XDG_CACHE_HOME
export BLOOD_OFFLINE := 1

.NOTPARALLEL:
.PHONY: verify setup host library firmware profiles formal compiler-test
verify: firmware profiles formal
	(cd build/idf && python -m esptool --chip esp32s3 merge_bin -o ../qemu.bin --fill-flash-size 2MB @flash_args)
	"$(IDF_PYTHON_ENV_PATH)/bin/python" -B scripts/verify.py

formal:
	mkdir -p .tools/home .tools/tmp
	sh formal/verify.sh

compiler-test:
	mkdir -p .tools/home .tools/tmp build
	bash scripts/setup.sh blood
	bash scripts/compiler-suite.sh $(TARGETS)

profiles: setup
	cd .tools/src && ../blood test compiler/codegen/target_profile_tests.blood \
		compiler/drive_core/target_tests.blood compiler/llvm/target_profile_tests.blood \
		compiler/llvm/crash_trace_tests.blood compiler/llvm/llvm_rt_sigs_tests.blood

setup: .tools/blood-s3
	mkdir -p build

.tools/ready: scripts/setup.sh requirements.txt patches/esp32s3.patch patches/abi-test.patch patches/host.patch patches/darwin-callback.patch
	mkdir -p .tools/home .tools/tmp
	bash scripts/setup.sh
	touch $@

.tools/blood-s3: .tools/ready
	cd .tools/src && ../blood build --dev blood.drive.main -o ../blood-s3

host: setup
	cd kernel && blood check && blood lint
	cd kernel && blood build --emit staticlib pixel --emit-header ../build/pixel.h -o ../build/host.a
	cc -Wall -Wextra -Werror -Ibuild firmware/main/main.c build/host.a -o build/host
	build/host >build/host.txt

library: setup
	rm -rf build/ir
	cd kernel && BLOOD_STD_STORE=0 BLOOD_CC="$(ESP_CLANG)" blood-s3 build --target esp32s3 --emit staticlib --emit-ir pixel -o ../build/ir
	"$(ESP_CLANG)" --target=xtensa-esp-unknown-elf -mcpu=esp32s3 -Os -ffreestanding -fno-pic -ffunction-sections -Werror -c build/ir/*-shard_*.ll -o build/pixel.o
	xtensa-esp-elf-nm -u build/pixel.o >build/undefined.txt
	test ! -s build/undefined.txt || { cat build/undefined.txt; exit 1; }
	rm -f build/pixel.a
	"$(TOOLS)/xtensa-esp-elf/bin/xtensa-esp-elf-ar" rcs build/pixel.a build/pixel.o

firmware: host library
	"$(IDF_PYTHON_ENV_PATH)/bin/cmake" -S firmware -B build/idf -G Ninja -DIDF_TARGET=esp32s3 -DSDKCONFIG="$(CURDIR)/build/sdkconfig" -DPYTHON="$(IDF_PYTHON_ENV_PATH)/bin/python"
	"$(IDF_PYTHON_ENV_PATH)/bin/cmake" --build build/idf --parallel 6
