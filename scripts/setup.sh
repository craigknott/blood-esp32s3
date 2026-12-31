set -euo pipefail
cd .tools
if [[ $(uname -sm) != 'Darwin arm64' ]]; then
    echo 'This bootstrap is pinned for Apple Silicon macOS.' >&2
    exit 1
fi

checkout() {
    if [[ ! -d $1/.git ]]; then
        git clone --depth 1 --branch "$3" "https://github.com/$2.git" "$1"
    fi
    test "$(git -C "$1" rev-parse HEAD)" = "$4"
}

unpack() {
    if [[ ! -f "$1.ready" ]]; then
        curl --retry 3 -fsSL "$2" -o "$1.tar"
        echo "$3  $1.tar" | shasum -a 256 -c -
        tar -xf "$1.tar"
        rm "$1.tar"
        touch "$1.ready"
    fi
}

checkout src anomalyco/blood v0.0.28 c3b7430d145ebedb7248e0b92a86780d14c8c211
unpack blood https://github.com/anomalyco/blood/releases/download/v0.0.28/blood-0.0.28-macos-arm64.tar.gz \
    67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1
for patch in ../../patches/esp32s3.patch ../../patches/abi-test.patch ../../patches/host.patch ../../patches/darwin-callback.patch; do
    git -C src apply --reverse --check -q "$patch" || git -C src apply "$patch"
done
if [[ ${1:-} == blood ]]; then
    exit 0
fi

checkout esp-idf espressif/esp-idf v5.5.2 30aaf64524299d3bde422ca9a2848090d1bc5d0f
git -C esp-idf submodule update --init --depth 1 --jobs 4 \
    components/bootloader/subproject/components/micro-ecc/micro-ecc \
    components/heap/tlsf components/mbedtls/mbedtls components/mqtt/esp-mqtt

for tool in esp-clang xtensa-esp-elf esp-rom-elfs qemu-xtensa; do
    read -r url sha < <(jq -er --arg tool "$tool" '
        .tools[] | select(.name == $tool) | .versions[] | select(.status == "recommended") |
        (."macos-arm64" // .any) | [.url, .sha256] | @tsv' esp-idf/tools/tools.json)
    unpack "$tool" "$url" "$sha"
done

curl --retry 3 -fsSL https://dl.espressif.com/dl/esp-idf/espidf.constraints.v5.5.txt -o espidf.constraints.v5.5.txt
uv venv --allow-existing --managed-python --python 3.12.16 venv
uv pip sync --python venv/bin/python --constraints espidf.constraints.v5.5.txt ../requirements.txt
