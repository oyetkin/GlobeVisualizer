# Running the globe in VR

The page `docs/izmir.html` (and any globe built with `package_globe_v2.sh`) has an **Enter VR** button in
Meta Quest Browser and in Safari on Apple Vision Pro. On the web it is
[oyetkin.github.io/GlobeVisualizer/docs/izmir.html](https://oyetkin.github.io/GlobeVisualizer/docs/izmir.html):
open that in the headset, no setup needed. In a desktop browser the button is greyed out ("VR: use a headset"). Browsers only allow VR on secure pages: **https**, or
**localhost**. `start_vr.sh` serves the pages either way. It needs only `python3` and `openssl` (both come
with macOS), installs nothing, and the only files it writes are a self-signed certificate in `.vr/`.

## A. Over Wi-Fi (default; no developer mode, no cable)

```bash
cd GlobeVisualizer
./start_vr.sh
```

1. The first time, macOS asks whether Python may accept incoming network connections: **Allow**.
2. Put the headset on the same Wi-Fi as the Mac and open the address the script prints, e.g.
   `https://192.168.1.27:8443/izmir.html`
3. Accept the certificate warning once (Quest Browser: *Advanced → Proceed*; Safari on Vision Pro:
   *Show Details → visit this website*). It appears because the certificate is self-signed.
4. Wait for the globe (8.7 MB), then press **Enter VR**.

Stop the server with Ctrl-C. If the Mac's address changes, the script makes a new certificate and the
headset asks once more.

If the headset can't reach the page (no request lines appear in the Terminal), the network is probably
isolating devices from each other (common on guest and office Wi-Fi): use B. If you clicked *Deny* on
the firewall prompt: System Settings → Network → Firewall → Options → Python → Allow incoming connections.

## B. Quest over USB (needs developer mode)

One-time setup:

1. Android Platform Tools (`adb`): unzip Google's
   `https://dl.google.com/android/repository/platform-tools-latest-darwin.zip` somewhere and put that
   `platform-tools` folder on your PATH.
2. Developer mode: verify your account and join or create a team on the Meta Horizon Developer Dashboard,
   then turn on Developer mode for the headset in the Meta Horizon phone app and restart the headset.
3. Connect with a USB-C **data** cable and accept *Allow USB debugging* in the headset.

Then:

```bash
./start_vr.sh --usb
```

and open `http://localhost:8000/izmir.html` in Quest Browser.

Debugging (either route): Chrome on the Mac → `chrome://inspect/#devices` lists Quest Browser tabs when the
Quest is connected by USB. In the page's console, `globe` gives access to the VR state.

## In VR

| Action | Quest (controllers) | Quest (hands) | Vision Pro |
|---|---|---|---|
| Turn the globe | Hold trigger and move the controller | Point at the globe, pinch and move | Pinch and move your hand |
| Resize | Both triggers and pull apart / together, or thumbstick up/down | Pinch with both hands and pull apart / together | Pinch with both hands and pull apart / together |
| Name a star | Point and click the trigger | Point and pinch quickly | Look at it and pinch quickly |
| Height × slider (clouds and terrain) | Point at the slider, hold the trigger and drag | Point at the slider, pinch and drag | Look at the slider, pinch and move your hand |
| Layers, spin, size, face the city, exit | Point at the panel and click | Point at the panel and pinch | Look at a button and pinch |

Your tracked hands are drawn as dots and lines, and a ring between thumb and index finger closes as you pinch
and turns gold while the pinch is held (the headset asks once for hand-tracking permission; add `?hands=0` to the
address to turn this off). On Quest a pointing ray comes from each hand, with a dot where it meets the panel or
the globe; on Vision Pro there is no hand ray, because a pinch acts on what you look at.

The panel's top two rows toggle Clouds, 3D tops, Soft, Depth, Shadows, Terrain, Stars, Constellations, Lat/lon grid
and City pin; the bottom row has Spin, Size −/+, Face *city*, FPS and Benchmark. Depth (see-through layers that make
clouds look solid from the side) draws up to 2 layers in VR with a lighter shader.

The stylized page (`--stylized`, `docs/izmir_stylized.html`) has a simpler top row: Clouds, High clouds, Low clouds, Shadows. Its
clouds are two smooth spheres with no relief and no 3D-texture reads, the lightest option for a Quest 2.

Satellites (button on the panel): point at a satellite and pinch or pull the trigger twice to go there. The Earth is then
120 m in radius around you, with the satellite 2 m ahead; a red **Leave satellite** button appears on the panel (the Face *city* button also reads Leave), and two pinches on the satellite itself or in empty space also
bring you back. While you ride, pinch (or hold the trigger) and move to go round the satellite, and pull two hands together
or apart (or use Size − / +, or the thumbstick) to move away from it or back. A satellite your ray is on shows a faint halo;
pinch while you see it.

Performance in VR:
- The page asks the headset for 72 Hz (a Quest 2 may otherwise run the browser at 90 Hz). Add `?hz=90` to keep 90.
- Automatic quality: while the headset misses its frame rate it steps down every 2 s: 2 depth layers → 1 → depth paused →
  top clouds without billow noise; it steps back up when the frame rate holds. In VR the top surface reads its billows from one
  pre-summed noise texture (the page on a screen uses three reads), and depth layers carry no billow noise: on a Quest 2
  each 3D-texture read per pixel costs several milliseconds a frame.
- Render resolution is chosen when you enter VR: 100%, 85% or 70%. If a session needed the lightest step, the next one
  starts one step lower; after a session (20 s or more) that never had to step down, one step higher. Add `?vrres=0.8`
  (any value) to fix it. The page remembers this in the browser.
- FPS shows a readout above the panel: frames per second and frame time (green at the target, amber, then red below it),
  GPU time where the browser allows it, the quality step, target rate and resolution.
- Benchmark keeps your view, switches features off one at a time for about 3.5 s each (~30 s), and shows frame rate,
  frame time and GPU time for each beside the panel; hold still while it runs. Your settings are restored afterwards.
