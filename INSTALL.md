# Installing Herdr Menu Bar

Follow these steps to build, install, and launch **Herdr Menu Bar** for `herdr-app`.

## 1. Check requirements

- macOS 14 or later
- Swift 5.10+ (`swift --version`)
- `herdr-app` installed (`herdr-app --version` or `/Applications/Herdr.app` / `~/Applications/Herdr.app`)

## 2. Clone and build in a temporary folder

```bash
TMP_DIR="$(mktemp -d)"
git clone https://github.com/kalebhenrique/herdr-menubar.git "$TMP_DIR/herdr-menubar"
cd "$TMP_DIR/herdr-menubar"
./build.sh
```

## 3. Install to `/Applications` and clean up

```bash
rm -rf "/Applications/Herdr Menu Bar.app"
cp -R "build/Herdr Menu Bar.app" /Applications/
cd /
rm -rf "$TMP_DIR"
```

## 4. (Optional) Clickable notifications on unsigned local builds

If `terminal-notifier` is not installed and the user wants clickable notifications on an ad-hoc signed build:

```bash
brew install terminal-notifier
```

## 5. Launch the app and enable auto-open with Herdr

```bash
"/Applications/Herdr Menu Bar.app/Contents/MacOS/HerdrMenuBar" --install
open "/Applications/Herdr Menu Bar.app"
```
