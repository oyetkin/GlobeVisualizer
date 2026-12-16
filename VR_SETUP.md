# Running the globe in VR

The page `docs/izmir_vr.html` (and any globe built with `package_globe_v2.sh`) has an **Enter VR** button in
Meta Quest Browser and in Safari on Apple Vision Pro. Browsers only allow VR on secure pages: **https**, or
**localhost**. There are two ways to get the page onto a headset.

## A. Quest 2 over USB from your Mac (for development)

### One-time setup on the Mac (Intel or Apple silicon)

1. **python3 and git**: `python3 --version`. If macOS offers to install the Command Line Tools, accept, or run
   `xcode-select --install`.
2. **Android Platform Tools (`adb`)**: download Google's
   [platform-tools for Mac](https://dl.google.com/android/repository/platform-tools-latest-darwin.zip), then
   ```bash
   unzip ~/Downloads/platform-tools-latest-darwin.zip -d ~
   echo 'export PATH="$HOME/platform-tools:$PATH"' >> ~/.zshrc && source ~/.zshrc
   adb version
   ```
   (If macOS blocks `adb` the first time: System Settings → Privacy & Security → Allow Anyway.)
3. **Google Chrome** (optional): `chrome://inspect/#devices` gives you DevTools for the page in the headset.
4. **Meta Quest Developer Hub** (optional): casting the headset view to the Mac, adb over Wi-Fi.

Not needed for VR: Xcode, Unity, Node, or the Python packages in `requirements.txt` (those only build new
globes from satellite data).

### One-time setup of the Quest 2

1. Update the headset: Settings → System → Software update (Quest Browser updates with it).
2. Meta developer account: on the Meta Horizon Developer Dashboard, verify your account (SMS two-factor or a
   payment method) and create or join a team (organisation).
3. On your phone, in the **Meta Horizon** app: tap the headset icon → your Quest 2 → Developer mode → on.
   Restart the headset.
4. Connect the Quest to the Mac with a **USB-C data cable** (charge-only cables don't work). In the headset,
   accept **Allow USB debugging** and tick *Always allow from this computer*.
5. Check on the Mac: `adb devices` lists the headset as `device`.

Nothing has to be installed on the Quest itself.

### Every time

```bash
cd GlobeVisualizer
./serve_vr.sh                      # serves this folder on port 8000 and maps the port onto the Quest
```

In the headset, open Quest Browser at `http://localhost:8000/docs/izmir_vr.html`, wait for the globe
(8.7 MB), press **Enter VR** and allow it. Exit with the panel's *Exit VR* button or the Meta button.

Debugging: Chrome on the Mac → `chrome://inspect/#devices` → *inspect* under the Quest Browser tab.
In its console, `globe` gives access to the VR state.

## B. Any headset over https (Vision Pro, or a Quest without the cable)

Put the page on an https site. The repository's GitHub Pages site already serves `docs/`; once
`docs/izmir_vr.html` is on the branch Pages publishes (usually `main`), open

    https://oyetkin.github.io/GlobeVisualizer/docs/izmir_vr.html

in Quest Browser or in Safari on Vision Pro (visionOS 2 or later), and press **Enter VR**. On Vision Pro,
look at a button and pinch; pinch and move to turn the globe; pinch with both hands to resize; a quick pinch
on a star names it.
