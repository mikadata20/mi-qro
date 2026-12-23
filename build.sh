#!/bin/bash
set -e

# -----------------------------------------------------------------------------
# Multi-Flavor Vercel Web & PWA Build Script
#
# Set Vercel Environment Variable `APP_FLAVOR` per project:
#   - full     (default) -> Super-App (Mi-Qro lengkap)
#   - miqro              -> Mi-Qro (Al-Qur'an, Murottal, Iqro, Ngaji Bareng, TV)
#   - mihafiz            -> Mi-Hafiz (Studio Hafalan AI 3 Langkah + Mode Pro)
#   - mipray             -> Mi-Pray (Mode Imam, Sajadah Smart, Panduan Sholat)
#   - mistudio           -> Mi-Studio (Video Murottal 9:16, Pitch Maqam DAW, Tajwid)
# -----------------------------------------------------------------------------

RAW_FLAVOR="${APP_FLAVOR:-full}"
FLAVOR="$(echo "${RAW_FLAVOR}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z')"

case "${FLAVOR}" in
  miqro)
    ENTRY_FILE="lib/main_miqro.dart"
    APP_NAME="Mi-Qro"
    APP_DESC="Mi-Qro — Al-Qur'an Mushaf & Terjemah, Murottal, Iqro 1-6, Ngaji Bareng & TV Mode"
    THEME_COLOR="#059669"
    MANIFEST_ID="mi-qro-app"
    FLAVOR_ICON="assets/icon/flavors/miqro_512.png"
    ;;
  mihafiz)
    ENTRY_FILE="lib/main_mihafiz.dart"
    APP_NAME="Mi-Hafiz"
    APP_DESC="Mi-Hafiz — Studio Hafalan Al-Qur'an AI 3 Langkah, Ziyadah, Murojaah, Kitabah & Tasmi'"
    THEME_COLOR="#4F46E5"
    MANIFEST_ID="mi-hafiz-app"
    FLAVOR_ICON="assets/icon/flavors/mihafiz_512.png"
    ;;
  mipray)
    ENTRY_FILE="lib/main_mipray.dart"
    APP_NAME="Mi-Pray"
    APP_DESC="Mi-Pray — Jadwal Sholat 5 Waktu, Mode Imam AI, Sajadah Smart Kiblat & Panduan Sholat"
    THEME_COLOR="#0F766E"
    MANIFEST_ID="mi-pray-app"
    FLAVOR_ICON="assets/icon/flavors/mipray_512.png"
    ;;
  mistudio)
    ENTRY_FILE="lib/main_mistudio.dart"
    APP_NAME="Mi-Studio"
    APP_DESC="Mi-Studio — Video Murottal Studio 9:16, Practice Studio Pitch Maqam DAW & Tajwid Academy"
    THEME_COLOR="#7C3AED"
    MANIFEST_ID="mi-studio-app"
    FLAVOR_ICON="assets/icon/flavors/mistudio_512.png"
    ;;
  *)
    FLAVOR="full"
    ENTRY_FILE="lib/main.dart"
    APP_NAME="Mi-Qro"
    APP_DESC="Mi-Qro — Quran Digital, Murottal, Hafalan AI, Iqro, Sajadah Smart & Video Studio"
    THEME_COLOR="#059669"
    MANIFEST_ID="mi-qro-app"
    FLAVOR_ICON=""
    ;;
esac

echo "=== Target Flavor: ${FLAVOR} (${APP_NAME}) | Entry: ${ENTRY_FILE} ==="

echo "=== Installing Flutter SDK ==="
if [ ! -d "flutter" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 flutter
fi

export PATH="$PATH:`pwd`/flutter/bin"

echo "=== Flutter Environment ==="
flutter --version
flutter config --no-analytics

# Ensure dummy ONNX model asset exists so flutter build web passes asset validation
mkdir -p assets/model
if [ ! -f "assets/model/zipformer_p_arabic_v3.int8.onnx" ]; then
  echo "Creating placeholder for ONNX model asset..."
  touch assets/model/zipformer_p_arabic_v3.int8.onnx
fi

echo "=== Building Flutter Web Release (${FLAVOR}) ==="
flutter build web --release --no-tree-shake-icons \
  -t "${ENTRY_FILE}" \
  --dart-define="APP_FLAVOR=${FLAVOR}"

# Customize PWA manifest, HTML metadata, service worker cache, & icons for standalone flavors
if [ "${FLAVOR}" != "full" ]; then
  echo "=== Applying PWA Branding for ${APP_NAME} (${FLAVOR}) ==="

  if [ -n "${FLAVOR_ICON}" ] && [ -f "${FLAVOR_ICON}" ]; then
    mkdir -p build/web/icons
    cp -f "${FLAVOR_ICON}" build/web/icons/Icon-512.png
    cp -f "${FLAVOR_ICON}" build/web/icons/Icon-maskable-512.png
    cp -f "${FLAVOR_ICON}" build/web/icons/Icon-192.png
    cp -f "${FLAVOR_ICON}" build/web/icons/Icon-maskable-192.png
    cp -f "${FLAVOR_ICON}" build/web/icons/apple-touch-icon.png
    cp -f "${FLAVOR_ICON}" build/web/icons/favicon.png
  fi

  if command -v node >/dev/null 2>&1; then
    FLAVOR="${FLAVOR}" \
    APP_NAME="${APP_NAME}" \
    APP_DESC="${APP_DESC}" \
    THEME_COLOR="${THEME_COLOR}" \
    MANIFEST_ID="${MANIFEST_ID}" \
    node -e '
      const fs = require("fs");
      const flavor = process.env.FLAVOR;
      const appName = process.env.APP_NAME;
      const appDesc = process.env.APP_DESC;
      const themeColor = process.env.THEME_COLOR;
      const manifestId = process.env.MANIFEST_ID;

      // 1. Update manifest.json
      const manifestPath = "build/web/manifest.json";
      if (fs.existsSync(manifestPath)) {
        const m = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
        m.id = manifestId;
        m.name = appName;
        m.short_name = appName;
        m.description = appDesc;
        m.theme_color = themeColor;
        fs.writeFileSync(manifestPath, JSON.stringify(m, null, 2) + "\n");
      }

      // 2. Update index.html title, theme-color, og tags, and icon cache-busters
      const indexPath = "build/web/index.html";
      if (fs.existsSync(indexPath)) {
        let html = fs.readFileSync(indexPath, "utf8");
        html = html.replace(/<title>.*?<\/title>/i, `<title>${appName}</title>`);
        html = html.replace(/<meta name="theme-color" content="[^"]*">/i, `<meta name="theme-color" content="${themeColor}">`);
        html = html.replace(/<meta name="apple-mobile-web-app-title" content="[^"]*">/i, `<meta name="apple-mobile-web-app-title" content="${appName}">`);
        html = html.replace(/<meta name="description" content="[^"]*">/i, `<meta name="description" content="${appDesc}">`);
        html = html.replace(/<meta property="og:site_name" content="[^"]*">/i, `<meta property="og:site_name" content="${appName}">`);
        html = html.replace(/<meta property="og:title" content="[^"]*">/i, `<meta property="og:title" content="${appName}">`);
        html = html.replace(/<meta property="og:description"[\s\S]*?content="[^"]*">/i, `<meta property="og:description" content="${appDesc}">`);
        html = html.replace(/<meta name="twitter:title" content="[^"]*">/i, `<meta name="twitter:title" content="${appName}">`);
        html = html.replace(/\?v=quran/g, `?v=${flavor}`);
        fs.writeFileSync(indexPath, html);
      }

      // 3. Scope Service Worker cache name per flavor
      const swPath = "build/web/sw.js";
      if (fs.existsSync(swPath)) {
        let sw = fs.readFileSync(swPath, "utf8");
        sw = sw.replace(/const CACHE_NAME = '\''([^'\'']+)'\'';/, `const CACHE_NAME = '\''$1-${flavor}'\'';`);
        fs.writeFileSync(swPath, sw);
      }
    '
  fi
fi

echo "=== Preparing Web AI Model Static Asset ==="
MODEL_NAME="zipformer_p_arabic_v3.int8.onnx"
MODEL_DEST="build/web/model/${MODEL_NAME}"
mkdir -p "build/web/model"

LOCAL_SIZE=0
if [ -f "assets/model/${MODEL_NAME}" ]; then
  LOCAL_SIZE=$(wc -c < "assets/model/${MODEL_NAME}" | tr -d '[:space:]')
fi

if [ "${LOCAL_SIZE:-0}" -ge 50000000 ]; then
  echo "Copying local ${MODEL_NAME} (${LOCAL_SIZE} bytes) to build/web/model/..."
  cp "assets/model/${MODEL_NAME}" "${MODEL_DEST}"
else
  for MIRROR_URL in \
    "https://github.com/Recite-Quran/Natlu/releases/download/models-latest/${MODEL_NAME}" \
    "https://github.com/Iam-Muslim/Natlu/releases/download/models-latest/${MODEL_NAME}"
  do
    echo "Downloading ${MODEL_NAME} from ${MIRROR_URL}..."
    if curl -fsSL --retry 2 --connect-timeout 10 --max-time 60 "${MIRROR_URL}" -o "${MODEL_DEST}.tmp"; then
      DL_SIZE=$(wc -c < "${MODEL_DEST}.tmp" | tr -d '[:space:]')
      if [ "${DL_SIZE:-0}" -ge 50000000 ]; then
        mv "${MODEL_DEST}.tmp" "${MODEL_DEST}"
        echo "Downloaded ${MODEL_NAME} (${DL_SIZE} bytes) to build/web/model/."
        break
      fi
    fi
    rm -f "${MODEL_DEST}.tmp"
  done
fi

if [ ! -f "${MODEL_DEST}" ]; then
  echo "Static model asset not bundled; runtime will stream via /download-model."
fi

echo "=== Build Completed Successfully (${FLAVOR} -> ${APP_NAME}) ==="
