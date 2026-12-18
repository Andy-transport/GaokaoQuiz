#!/bin/bash
# 高考刷题 GaokaoQuiz: bare swiftc build (no Xcode project), unsigned IPA.
# 题库约定：data/questions.json 复制入包为 questions.json（app/questions.json 存在时优先用它）。
set -e
cd "$(dirname "$0")"
echo "Xcode:"; xcodebuild -version
echo "SDK:"; xcrun -sdk iphoneos --show-sdk-version
APP_DIR="build/Payload/GaokaoQuiz.app"
rm -rf build artifacts
mkdir -p "$APP_DIR" artifacts

# 所有 .swift 文件必须列在这里（新增文件记得同步）
SWIFT_FILES="app/GaokaoQuizApp.swift app/Models.swift app/Store.swift app/Formula.swift app/FormulasData.swift app/Gemini.swift app/ScratchPad.swift app/Glass.swift app/Paper.swift app/AIGrade.swift app/FormulaPractice.swift app/Knowledge.swift app/QuizView.swift app/Views.swift app/Usage.swift"
for f in $SWIFT_FILES; do
  test -f "$f" || { echo "ERROR missing $f" >&2; exit 1; }
done
# 自检：app/ 下若有未列入的 .swift 直接报错，避免漏编
for f in app/*.swift; do
  case " $SWIFT_FILES " in
    *" $f "*) ;;
    *) echo "ERROR $f not listed in build.sh SWIFT_FILES" >&2; exit 1 ;;
  esac
done

xcrun -sdk iphoneos swiftc -target arm64-apple-ios16.0 -O -parse-as-library \
  -module-name GaokaoQuiz \
  -framework SwiftUI -framework UIKit -framework Foundation \
  -framework PencilKit -framework Security -framework PDFKit -framework PhotosUI \
  $SWIFT_FILES \
  -o "$APP_DIR/GaokaoQuiz"

cp app/Info.plist "$APP_DIR/Info.plist"

# 题库入包
if [ -f app/questions.json ]; then
  cp app/questions.json "$APP_DIR/questions.json"
  echo "questions.json from app/"
elif [ -f data/questions.json.gz.b64 ]; then
  python3 -c "import base64,gzip;open('$APP_DIR/questions.json','wb').write(gzip.decompress(base64.b64decode(open('data/questions.json.gz.b64','rb').read())) )"
  echo "questions.json from data/questions.json.gz.b64"
elif [ -f data/questions.json ]; then
  cp data/questions.json "$APP_DIR/questions.json"
  echo "questions.json from data/"
else
  echo "ERROR questions.json not found (expected data/questions.json or app/questions.json)" >&2
  exit 1
fi
python3 - << 'PY'
import json
with open("build/Payload/GaokaoQuiz.app/questions.json", encoding="utf-8") as f:
    bank = json.load(f)
print("questions:", len(bank.get("questions", [])),
      "knowledge groups:", len(bank.get("knowledge", [])),
      "papers:", len(bank.get("papers", [])))
PY

# 知识点详情入包
if [ -f data/knowledge-detail.json ]; then
  cp data/knowledge-detail.json "$APP_DIR/knowledge-detail.json"
  echo "knowledge-detail.json in bundle"
else
  echo "WARN knowledge-detail.json missing"
fi
# 原卷真实图入包
mkdir -p "$APP_DIR/figures"
if [ -d data/figures ]; then
  cp data/figures/*.jpg "$APP_DIR/figures/" 2>/dev/null || true
  cp data/figures/*.png "$APP_DIR/figures/" 2>/dev/null || true
  python3 - << 'PYEOF'
import base64, glob, os
for src in glob.glob("data/figures/*.b64"):
    dst = os.path.join("build/Payload/GaokaoQuiz.app/figures", os.path.basename(src)[:-4])
    if not os.path.exists(dst):
        open(dst, "wb").write(base64.b64decode(open(src).read()))
PYEOF
fi
echo "figures in bundle: $(ls "$APP_DIR/figures" 2>/dev/null | wc -l)"
# 图标：优先解码 .b64（推送二进制受限时），否则直接用 PNG
python3 - << 'PY'
import base64, os, shutil
pairs = [
    ("icon/icon-120.png", "build/Payload/GaokaoQuiz.app/AppIcon60x60@2x.png"),
    ("icon/icon-180.png", "build/Payload/GaokaoQuiz.app/AppIcon60x60@3x.png"),
    ("icon/icon-152.png", "build/Payload/GaokaoQuiz.app/AppIcon76x76@2x.png"),
    ("icon/icon-167.png", "build/Payload/GaokaoQuiz.app/AppIcon83.5x83.5@2x.png"),
    ("icon/icon-1024.png", "build/Payload/GaokaoQuiz.app/AppIcon1024.png"),
]
for src, dst in pairs:
    if os.path.exists(src + ".b64"):
        open(dst, "wb").write(base64.b64decode(open(src + ".b64").read()))
    elif os.path.exists(src):
        shutil.copyfile(src, dst)
    else:
        raise SystemExit(f"ERROR icon missing: {src} (run icon/make_icon.py)")
print("icons ok")
PY

# 包内自检
test -f "$APP_DIR/GaokaoQuiz" || { echo "ERROR binary missing" >&2; exit 1; }
test -f "$APP_DIR/questions.json" || { echo "ERROR questions.json missing in bundle" >&2; exit 1; }
file "$APP_DIR/GaokaoQuiz"
echo "BundleID:"; plutil -extract CFBundleIdentifier raw "$APP_DIR/Info.plist"
echo "DisplayName:"; plutil -extract CFBundleDisplayName raw "$APP_DIR/Info.plist"
echo "Version:"; plutil -extract CFBundleShortVersionString raw "$APP_DIR/Info.plist"
plutil -extract CFBundleVersion raw "$APP_DIR/Info.plist"
echo "Bundle files:"
find "$APP_DIR" -type f | sort
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP_DIR/Info.plist")
cd build
zip -qr "../artifacts/GaokaoQuiz-$VERSION-unsigned.ipa" Payload
cd ..
ls -lh artifacts/GaokaoQuiz-$VERSION-unsigned.ipa
unzip -l artifacts/GaokaoQuiz-$VERSION-unsigned.ipa
echo "OK GaokaoQuiz IPA built"
