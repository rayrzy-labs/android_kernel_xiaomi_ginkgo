#!/usr/bin/env bash
#
SECONDS=0
ZIPNAME="Neophyte-Silent-Q-Ginkgo-$(TZ=Asia/Jakarta date +"%Y%m%d-%H%M").zip"
TC_DIR="$(pwd)/../tc/"
# AOSP Clang from the official AOSP prebuilts repo (rolling release).
# Override examples:  CLANG_REV=clang-r547379 ./build.sh
#                     CLANG_URL=file:///path/to/clang.tar.gz ./build.sh
CLANG_REV="${CLANG_REV:-clang-r614150}"
CLANG_BRANCH="${CLANG_BRANCH:-main}"
CLANG_URL="${CLANG_URL:-https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/${CLANG_BRANCH}/${CLANG_REV}.tar.gz}"
CLANG_DIR="${TC_DIR}${CLANG_REV}"
GCC_64_DIR="${TC_DIR}aarch64-linux-android-4.9"
GCC_32_DIR="${TC_DIR}arm-linux-androideabi-4.9"
AK3_DIR="$(pwd)/AnyKernel3"
DEFCONFIG="vendor/ginkgo_defconfig"

# ===== Set timezone =====
export TZ=Asia/Jakarta

# ===== TELEGRAM CONFIG =====
# Optional: export TG_BOT_TOKEN and TG_CHAT_ID to get Telegram notifications.
# When unset, every tg_* call is a no-op (nothing is sent anywhere).
BOT_TOKEN="${TG_BOT_TOKEN:-}"
CHAT_ID="${TG_CHAT_ID:-}"
API_URL="https://api.telegram.org/bot${BOT_TOKEN}"

tg_msg() {
[ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] || return 0
curl -s -X POST "${API_URL}/sendMessage" \
-d chat_id="${CHAT_ID}" \
-d text="$1" \
-d parse_mode=HTML > /dev/null
}

tg_file() {
[ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] || return 0
curl -s -X POST "${API_URL}/sendDocument" \
-F chat_id="${CHAT_ID}" \
-F document=@"$1" \
-F caption="$2" > /dev/null
}

# ===== ENV =====
export PATH="$CLANG_DIR/bin:$GCC_64_DIR/bin:$GCC_32_DIR/bin:$PATH"
export LD_LIBRARY_PATH="$CLANG_DIR/lib:$LD_LIBRARY_PATH"
export KBUILD_BUILD_VERSION="1"
export LOCALVERSION

# ===== START NOTIF =====
tg_msg "🚀 <b>Kernel Build Started</b>
Device: <b>Redmi Note 8 (Ginkgo)</b>
Time: <code>$(date)</code>"

# ===== CLANG =====
if ! [ -x "${CLANG_DIR}/bin/clang" ]; then
tg_msg "⚙️ Downloading AOSP Clang (${CLANG_REV})..."
rm -rf "${CLANG_DIR}"
mkdir -p "${CLANG_DIR}"
if ! curl -fL --retry 3 "${CLANG_URL}" | tar -xz -C "${CLANG_DIR}" || ! [ -x "${CLANG_DIR}/bin/clang" ]; then
tg_msg "❌ <b>Failed downloading Clang</b> (${CLANG_REV})"
echo "Failed to download/extract ${CLANG_URL}" >&2
rm -rf "${CLANG_DIR}"
exit 1
fi
fi

# ===== GCC 64 =====
if ! [ -d "${GCC_64_DIR}" ]; then
tg_msg "⚙️ Cloning GCC 64..."
git clone --depth=1 -b lineage-19.1 \
https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_aarch64_aarch64-linux-android-4.9.git \
${GCC_64_DIR} || {
tg_msg "❌ <b>Failed cloning GCC 64</b>"
}
fi

# ===== GCC 32 =====
if ! [ -d "${GCC_32_DIR}" ]; then
tg_msg "⚙️ Cloning GCC 32..."
git clone --depth=1 -b lineage-19.1 \
https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_arm_arm-linux-androideabi-4.9.git \
${GCC_32_DIR} || {
tg_msg "❌ <b>Failed cloning GCC 32</b>"
}
fi

mkdir -p out
make O=out ARCH=arm64 $DEFCONFIG

# ===== BUILD =====
tg_msg "🔨 <b>Compilation Started</b>"
make -j$(nproc --all) O=out \
ARCH=arm64 \
CC=clang \
LD=ld.lld \
AR=llvm-ar \
AS=llvm-as \
NM=llvm-nm \
OBJCOPY=llvm-objcopy \
OBJDUMP=llvm-objdump \
STRIP=llvm-strip \
CROSS_COMPILE=aarch64-linux-android- \
CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
CLANG_TRIPLE=aarch64-linux-gnu- \
Image.gz-dtb \
dtbo.img 2>&1 | tee log.txt

# ===== CHECK RESULT =====
if [ -f "out/arch/arm64/boot/Image.gz-dtb" ] && [ -f "out/arch/arm64/boot/dtbo.img" ]; then
tg_msg "✅ <b>Build Success</b>
Zipping kernel..."

if [ -d "$AK3_DIR" ]; then
cp -r $AK3_DIR AnyKernel3
else
git clone -q https://github.com/neophyteprjkt/AnyKernel3 || {
tg_msg "❌ Failed cloning AnyKernel3"
}
fi

cp out/arch/arm64/boot/Image.gz-dtb AnyKernel3
cp out/arch/arm64/boot/dtbo.img AnyKernel3

rm -rf *zip
cd AnyKernel3
git checkout main &> /dev/null
zip -r9 "../$ZIPNAME" * -x '*.git*' README.md *placeholder
cd ..

# ===== SEND ZIP =====
tg_file "$ZIPNAME" "📦 Kernel Build Finished
⏱ Time: $((SECONDS / 60))m $((SECONDS % 60))s"

rm -rf AnyKernel3
rm -rf out/arch/arm64/boot
else
tg_msg "❌ <b>Build Failed</b>
Check <code>log.txt</code>"
fi

tg_msg "🎉 <b>Done!</b>"
