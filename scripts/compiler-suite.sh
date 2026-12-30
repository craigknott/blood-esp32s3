set -euo pipefail
root=$PWD
tools="$root/.tools"
if [[ ! -x $tools/llvm23/bin/llvm-objdump-23 || ! -s $tools/llvm23/lib/libLTO.dylib ]]; then
    archive="$tools/llvm23.tar.zst"
    curl -fsSL --retry 3 https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.1/LLVM-23.1.1-macOS-ARM64.tar.zst -o "$archive"
    echo "2c4a0fdd1ec6a32d4fd57ff32aa714ec8b3c71bf02a24ec38608a4f23f8aca89  $archive" | shasum -a 256 -c -
    mkdir -p "$tools/llvm23"
    zstd -dc "$archive" | tar -xf - -C "$tools/llvm23" --strip-components 1 \
        '*/bin/llvm-objdump' '*/bin/clang-23' '*/bin/lld' '*/lib/clang/23/include/*' '*/lib/libLTO.dylib'
    rm "$archive"
fi

ln -sf lld "$tools/llvm23/bin/wasm-ld"
ln -sf lld "$tools/llvm23/bin/wasm-ld-23"
ln -sf llvm-objdump "$tools/llvm23/bin/llvm-objdump-23"
export PATH="$tools/llvm23/bin:$PATH"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export BLOOD_STD_STORE=0 BLOOD_TEST_TIMEOUT_MS=120000
export BLOOD_JOBS=${BLOOD_JOBS:-2}
unset BLOOD_CC BLOOD_WASM_LD BLOOD_DEV_BACKEND TMPDIR BLOOD_OFFLINE
export GIT_ALLOW_PROTOCOL=file
for tool in clang-23 llvm-objdump-23 wasm-ld-23 wasm-ld; do
    test "$(command -v "$tool")" = "$tools/llvm23/bin/$tool"
    "$tool" --version | grep -F '23.1.1'
done
otool -L "$tools/llvm23/lib/libLTO.dylib" | grep -F 'current version 23.1.1)'
node --version
versions=$(shasum -a 256 patches/*.patch && "$tools/blood" --version && node --version &&
    clang-23 --version && llvm-objdump-23 --version | sed -n "1,2p" && wasm-ld-23 --version)
cd "$tools/src"
mkdir -p "$root/build/suite"
targets=("$@")
if [[ $# -eq 0 ]]; then
    targets=(compiler/*/ compiler/bind_spec.blood)
fi

run_group() {
    if [[ $1 == compiler/drive/ ]]; then
        python3 "$root/scripts/driver-tests.py"
    elif [[ $1 == compiler/emit/ ]]; then
        env -u SDKROOT TMPDIR="$(cd /tmp && pwd -P)" BLOOD_CC="$(xcrun --find clang)" \
            ../blood test --all-reaching --slowest 10 "$1"
    else
        ../blood test --all-reaching --slowest 10 "$1"
    fi
}

result=0
for target in "${targets[@]}"; do
    echo "Testing $target"
    log="$root/build/suite/$(basename "$target").log"
    printf '%s\n' "$versions" >"$log"
    if ! run_group "$target" >>"$log" 2>&1; then
        result=1
        echo "Test command failed, see $log" >&2
    fi
    grep 'picked=' "$log" || { tail -12 "$log" >&2; result=1; }
done
exit "$result"
