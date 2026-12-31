#!/usr/bin/env bash
set -euo pipefail

# 生成 iOS 企业证书签名 OTA 安装所需的 manifest.plist
# 用法:
#   ./scripts/generate-ota-manifest.sh \
#     --ipa-url "<HTTPS_IPA_URL>" \
#     --version "3.26.9" \
#     [--bundle-id "com.teaspace.app"] \
#     [--title "Tea Space"] \
#     [--out "ios-swiftui/build/manifest.plist"]

IPA_URL=""
APP_VERSION=""
BUNDLE_ID="com.teaspace.app"
TITLE="Tea Space"
OUT_PATH="ios-swiftui/build/manifest.plist"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ipa-url)
      IPA_URL="${2:-}"
      shift 2
      ;;
    --version)
      APP_VERSION="${2:-}"
      shift 2
      ;;
    --bundle-id)
      BUNDLE_ID="${2:-}"
      shift 2
      ;;
    --title)
      TITLE="${2:-}"
      shift 2
      ;;
    --out)
      OUT_PATH="${2:-}"
      shift 2
      ;;
    -h|--help)
      sed -n '3,11p' "$0"
      exit 0
      ;;
    *)
      echo "未知参数: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$IPA_URL" ]]; then
  echo "错误：必须指定 --ipa-url" >&2
  exit 1
fi

if [[ "$IPA_URL" != https://* ]]; then
  echo "错误：iOS OTA 要求 --ipa-url 必须为 https:// 地址" >&2
  exit 1
fi

if [[ -z "$APP_VERSION" ]]; then
  APP_VERSION=$(grep -oE "APP_VERSION\s*=\s*'[^']+'" js/data.js 2>/dev/null | head -n 1 | sed -E "s/.*'([^']+)'.*/\1/" || true)
fi
if [[ -z "$APP_VERSION" ]]; then
  echo "错误：未能从 js/data.js 读取版本号，请通过 --version 指定" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT_PATH")"

python3 - "$IPA_URL" "$BUNDLE_ID" "$APP_VERSION" "$TITLE" "$OUT_PATH" << 'PY'
import plistlib
import sys

ipa_url, bundle_id, version, title, out_path = sys.argv[1:6]

manifest = {
    "items": [
        {
            "assets": [
                {
                    "kind": "software-package",
                    "url": ipa_url,
                }
            ],
            "metadata": {
                "bundle-identifier": bundle_id,
                "bundle-version": version,
                "kind": "software",
                "title": title,
            },
        }
    ]
}

with open(out_path, "wb") as f:
    plistlib.dump(manifest, f, fmt=plistlib.FMT_XML, sort_keys=False)
PY

if command -v plutil >/dev/null 2>&1; then
  plutil -lint "$OUT_PATH"
fi

echo "已生成 OTA manifest: $OUT_PATH"
echo "IPA URL: $IPA_URL"
echo "Bundle ID: $BUNDLE_ID | Version: $APP_VERSION | Title: $TITLE"
