#!/usr/bin/env bash
#
# Usage: ./build.sh [-c|--clean]
SECONDS=0
if [ "$#" -gt 1 ] || [[ ! "${1:-}" =~ ^(|-c|--clean)$ ]]; then
echo "Usage: $0 [-c|--clean]" >&2
exit 1
fi
cd "$(dirname "$(readlink -f "$0")")" || exit 1
export TZ=Asia/Jakarta
BUILD_DATE="$(date +"%Y%m%d-%H%M")"
ZIPNAME="Kurogane-Q-Ginkgo-${BUILD_DATE}.zip"
LOG_FILE="log-${BUILD_DATE}.txt"
TC_DIR="$(pwd)/../tc/"
# AOSP Clang from the official AOSP prebuilts repo, pinned to Clang 17.0.4
# (clang-r498229b, the last 17.x). "main" only carries the newest revisions,
# so the old ones must be fetched from a release branch.
# Override examples:  CLANG_REV=clang-r487747c ./build.sh
#                     CLANG_URL=file:///path/to/clang.tar.gz ./build.sh
CLANG_REV="${CLANG_REV:-clang-r498229b}"
CLANG_BRANCH="${CLANG_BRANCH:-android15-release}"
CLANG_URL="${CLANG_URL:-https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/${CLANG_BRANCH}/${CLANG_REV}.tar.gz}"
CLANG_DIR="${TC_DIR}${CLANG_REV}"
GCC_64_DIR="${TC_DIR}aarch64-linux-android-4.9"
GCC_32_DIR="${TC_DIR}arm-linux-androideabi-4.9"
AK3_REPO="${AK3_REPO:-https://github.com/rayrzy-labs/AnyKernel3}"
AK3_BRANCH="${AK3_BRANCH:-master}"
DEFCONFIG="vendor/ginkgo_defconfig"

# ===== TELEGRAM CONFIG =====
# Optional: export TG_BOT_TOKEN and TG_CHAT_ID to get Telegram notifications.
# When unset, every tg_* call is a no-op (nothing is sent anywhere).
BOT_TOKEN="${TG_BOT_TOKEN:-}"
CHAT_ID="${TG_CHAT_ID:-}"
API_URL="https://api.telegram.org/bot${BOT_TOKEN}"

tg_msg() {
[ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] || return 0
curl -fsS -X POST "${API_URL}/sendMessage" \
-d chat_id="${CHAT_ID}" \
--data-urlencode text="$1" \
-d parse_mode=HTML > /dev/null
}

tg_file() {
[ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] || return 0
curl -fsS -X POST "${API_URL}/sendDocument" \
-F chat_id="${CHAT_ID}" \
-F document=@"$1" \
--form-string caption="$2" > /dev/null
}

for cmd in curl git make tar zip; do
command -v "$cmd" > /dev/null || {
echo "Missing dependency: $cmd" >&2
tg_msg "❌ <b>Missing dependency: $cmd</b>"
exit 1
}
done

# ===== ENV =====
export PATH="$CLANG_DIR/bin:$GCC_64_DIR/bin:$GCC_32_DIR/bin:$PATH"
export LD_LIBRARY_PATH="$CLANG_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export KBUILD_BUILD_VERSION="1"
export KBUILD_BUILD_USER="rzy"
export KBUILD_BUILD_HOST="capyz"

# ===== START NOTIF =====
tg_msg "🚀 <b>Kernel Build Started</b>
Device: <b>Redmi Note 8 (Ginkgo)</b>
Time: <code>$(date)</code>"

# ===== CLANG =====
if ! [ -x "${CLANG_DIR}/bin/clang" ]; then
tg_msg "⚙️ Downloading AOSP Clang (${CLANG_REV})..."
rm -rf "${CLANG_DIR}"
mkdir -p "${CLANG_DIR}"
CLANG_TGZ="$(mktemp)"
if ! curl -fL --retry 3 -o "${CLANG_TGZ}" "${CLANG_URL}" \
|| ! tar -xzf "${CLANG_TGZ}" -C "${CLANG_DIR}" \
|| ! [ -x "${CLANG_DIR}/bin/clang" ]; then
tg_msg "❌ <b>Failed downloading Clang</b> (${CLANG_REV})"
echo "Failed to download/extract ${CLANG_URL}" >&2
echo "Is ${CLANG_REV} present on branch ${CLANG_BRANCH}? Try CLANG_BRANCH=<android-release-branch>" >&2
rm -rf "${CLANG_DIR}" "${CLANG_TGZ}"
exit 1
fi
rm -f "${CLANG_TGZ}"
fi

# ===== GCC 64 =====
if ! [ -x "${GCC_64_DIR}/bin/aarch64-linux-android-ld" ]; then
tg_msg "⚙️ Cloning GCC 64..."
rm -rf "${GCC_64_DIR}"
git clone --depth=1 -b lineage-19.1 \
https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_aarch64_aarch64-linux-android-4.9.git \
"${GCC_64_DIR}" || {
tg_msg "❌ <b>Failed cloning GCC 64</b>"
rm -rf "${GCC_64_DIR}"
exit 1
}
fi

# ===== GCC 32 =====
if ! [ -x "${GCC_32_DIR}/bin/arm-linux-androideabi-ld" ]; then
tg_msg "⚙️ Cloning GCC 32..."
rm -rf "${GCC_32_DIR}"
git clone --depth=1 -b lineage-19.1 \
https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_arm_arm-linux-androideabi-4.9.git \
"${GCC_32_DIR}" || {
tg_msg "❌ <b>Failed cloning GCC 32</b>"
rm -rf "${GCC_32_DIR}"
exit 1
}
fi

[ -n "${1:-}" ] && rm -rf out
mkdir -p out

MAKE_ARGS=(
O=out ARCH=arm64 CC=clang LD=ld.lld
AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy
OBJDUMP=llvm-objdump STRIP=llvm-strip
CROSS_COMPILE=aarch64-linux-android-
CROSS_COMPILE_ARM32=arm-linux-androideabi-
CLANG_TRIPLE=aarch64-linux-gnu-
)

make "${MAKE_ARGS[@]}" "$DEFCONFIG" 2>&1 | tee "$LOG_FILE"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
tg_msg "❌ <b>Defconfig failed</b> (${DEFCONFIG})"
tg_file "$LOG_FILE" "❌ Defconfig Failed - ${BUILD_DATE} WIB"
exit 1
fi

# ===== BUILD =====
tg_msg "🔨 <b>Compilation Started</b>"
make -j"$(nproc --all)" "${MAKE_ARGS[@]}" Image.gz-dtb dtbo.img 2>&1 | tee -a "$LOG_FILE"
BUILD_RC=${PIPESTATUS[0]}

# ===== CHECK RESULT =====
if [ "${BUILD_RC}" -eq 0 ] && [ -f "out/arch/arm64/boot/Image.gz-dtb" ] && [ -f "out/arch/arm64/boot/dtbo.img" ]; then
tg_msg "✅ <b>Build Success</b>
Zipping kernel..."

AK3_DIR="$(mktemp -d)"
trap 'rm -rf "$AK3_DIR"' EXIT
git clone -q --depth=1 -b "$AK3_BRANCH" "$AK3_REPO" "$AK3_DIR" || {
tg_msg "❌ Failed cloning AnyKernel3"
exit 1
}

cp out/arch/arm64/boot/{Image.gz-dtb,dtbo.img} "$AK3_DIR/" || {
tg_msg "❌ <b>Copying kernel images failed</b>"
exit 1
}

# Auto changelog: commit subjects since the last successful build (max 10)
LAST_FILE="$(git rev-parse --git-dir)/last_build_commit"
LAST="$(cat "$LAST_FILE" 2>/dev/null)"
RANGE="HEAD"
if [ -n "$LAST" ] && git merge-base --is-ancestor "$LAST" HEAD 2>/dev/null; then
RANGE="$LAST..HEAD"
fi
CHANGELOG="$(git log --no-merges -n 10 --pretty='- %s' "$RANGE")"
[ -n "$CHANGELOG" ] || CHANGELOG="- Rebuild with no changes"
printf '%s\n' "$CHANGELOG" > "$AK3_DIR/changelog.txt"

OUT_ZIP="$(pwd)/$ZIPNAME"
(cd "$AK3_DIR" && zip -r9 "$OUT_ZIP" * -x '*.git*' README.md '*placeholder') || {
tg_msg "❌ <b>Zipping failed</b>"
exit 1
}

# ===== SEND ZIP =====
CAPTION="📦 Kurogane 黒鉄
⏱ Time: $((SECONDS / 60))m $((SECONDS % 60))s"
[ -n "$CHANGELOG" ] && CAPTION+="

Changelog:
$CHANGELOG"
# Telegram limits captions to 1024 characters
tg_file "$ZIPNAME" "${CAPTION:0:1024}"

if [ -n "$CHANGELOG" ]; then
printf '\nChangelog:\n%s\n' "$CHANGELOG"
fi

# ===== SEND LOG =====
tg_file "$LOG_FILE" "✅ Build Success - ${BUILD_DATE} WIB"

git rev-parse HEAD > "$LAST_FILE"
rm -rf out/arch/arm64/boot
else
tg_msg "❌ <b>Build Failed</b>"
tg_file "$LOG_FILE" "❌ Build Failed - ${BUILD_DATE} WIB (make exit code ${BUILD_RC})"
exit 1
fi

tg_msg "🎉 <b>Done!</b>"
exit 0
