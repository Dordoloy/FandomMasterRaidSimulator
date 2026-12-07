#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_APK="$PROJECT_DIR/FandomasterRaidSimulator.apk"
BUILD_APK="$PROJECT_DIR/build/app/outputs/flutter-apk/app-release.apk"

cd "$PROJECT_DIR"

echo "→ Installation des dépendances Flutter…"
flutter pub get

echo "→ Génération de l’APK release…"
flutter build apk --release

if [[ ! -f "$BUILD_APK" ]]; then
  echo "APK introuvable après la compilation ($BUILD_APK)." >&2
  exit 1
fi

cp "$BUILD_APK" "$OUTPUT_APK"
echo "✓ APK généré : $OUTPUT_APK"
