#!/bin/bash
set -e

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

echo "=== Building Flutter Web Release ==="
flutter build web --release --no-tree-shake-icons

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

echo "=== Build Completed Successfully ==="
