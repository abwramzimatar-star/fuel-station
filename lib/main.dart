name: Build APK
on: [push, workflow_dispatch]
jobs:
  build:
    runs-on: ubuntu-latest
    timeout-minutes: 20
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@v5
      - uses: actions/setup-java@v5
        with:
          distribution: temurin
          java-version: 17
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true
      - name: Build release APK
        run: |
          flutter config --no-analytics
          flutter create --platforms=android --org com.fuelstation --project-name fuel_station app
          cp -f lib/main.dart app/lib/main.dart
          cd app
          rm -f test/widget_test.dart
          flutter pub add sqflite path pdf excel_plus share_plus
          mkdir -p assets
          curl -fL -o assets/font.ttf https://raw.githubusercontent.com/google/fonts/main/ofl/amiri/Amiri-Regular.ttf
          sed -i 's/^flutter:$/flutter:\n  assets:\n    - assets\/font.ttf/' pubspec.yaml
          flutter analyze --no-fatal-warnings --no-fatal-infos
          flutter build apk --release
      - uses: actions/upload-artifact@v4
        with:
          name: fuel-station-apk
          path: app/build/app/outputs/flutter-apk/app-release.apk
          if-no-files-found: error
          retention-days: 30
