#!/bin/bash
set -e
export ANDROID_HOME=/opt/android-sdk
export ANDROID_SDK_ROOT=/opt/android-sdk
BT=/opt/android-sdk/build-tools/34.0.0
AJAR=/opt/android-sdk/platforms/android-34/android.jar
cd /workspace/apk_build_uni
rm -rf build out && mkdir -p build out

echo "[1/7] 编译资源 aapt2 compile..."
mkdir -p build/res
$BT/aapt2 compile --dir res -o build/res.zip

echo "[2/7] 链接资源 aapt2 link (含生成 R.java)..."
mkdir -p build/gen
$BT/aapt2 link -o build/base.apk \
  -I "$AJAR" \
  --manifest AndroidManifest.xml \
  --java build/gen \
  --min-sdk-version 21 \
  --target-sdk-version 34 \
  build/res.zip

echo "[3/7] 编译 Java javac..."
mkdir -p build/classes
javac -source 8 -target 8 -encoding UTF-8 \
  -cp "$AJAR" \
  -d build/classes \
  $(find src build/gen -name '*.java')

echo "[4/7] 转 dex d8..."
mkdir -p build/dex
$BT/d8 --lib "$AJAR" --min-api 21 \
  --output build/dex \
  $(find build/classes -name '*.class')

echo "[5/7] 合并 dex 进 apk..."
cp build/base.apk build/unsigned.apk
cd build/dex && zip -q -j ../unsigned.apk classes.dex && cd ..

echo "[6/7] 对齐 zipalign..."
$BT/zipalign -p -f 4 unsigned.apk aligned.apk

echo "[7/7] 签名 apksigner（无签名文件时自动生成）..."
KS="$(cd "$(dirname "$0")" && pwd)/signing.jks"
ALIAS=guxiangjun
PASS=guxiangjun
if [ ! -f "$KS" ]; then
  echo "未找到 $KS，生成临时签名（仅用于构建，请勿用于正式分发）..."
  keytool -genkeypair -keystore "$KS" -alias "$ALIAS" \
    -storepass "$PASS" -keypass "$PASS" \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=UniServer, OU=OpenSource, O=UniServer, L=NA, ST=NA, C=CN" >/dev/null 2>&1
fi
$BT/apksigner sign --ks "$KS" \
  --ks-key-alias "$ALIAS" \
  --ks-pass pass:$PASS --key-pass pass:$PASS \
  --out "$(cd "$(dirname "$0")" && pwd)/uni_panel.apk" aligned.apk

echo "=== 验证 ==="
$BT/apksigner verify --verbose "$(cd "$(dirname "$0")" && pwd)/uni_panel.apk" | head -20
ls -lh "$(cd "$(dirname "$0")" && pwd)/uni_panel.apk"
