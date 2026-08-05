<div align="center">

# 🖥️ MacMonitor

**Turn an old iMac into a second display for your MacBook — over a cable, with sound.**

A tiny native macOS app. No browser, no Node, no dependencies. ~480 KB.

### [⬇️ Download the app](https://github.com/r9430504-stack/MacMonitor/releases/latest)

</div>

---

## What it does

Old 5K iMacs (2014+) never supported Target Display Mode, so you can't feed video into them over a cable. **MacMonitor** streams your MacBook's screen (and system audio) to the iMac over a **wired network link**, turning the iMac into a working external monitor.

One app, two roles:
- On the **MacBook** you pick **“This MacBook”** — it captures and sends the screen.
- On the **iMac** you pick **“This iMac”** — it receives and shows it full-screen.

Your mouse and keyboard stay on the MacBook. The iMac is just a screen.

## Features

- 🎥 Hardware-accelerated **H.264** streaming (ScreenCaptureKit → VideoToolbox)
- 🔊 **System audio** streamed alongside the picture
- 🎚️ Four quality presets — **Smooth / Balance / Sharp / Max** — switchable on the fly
- 🔌 **Wired only** — uses Ethernet / Thunderbolt, never Wi-Fi (low, stable latency)
- 🔎 **Zero config** — finds the other Mac automatically over Bonjour
- 🖼️ Auto full-screen on the receiver
- 🍎 Universal binary — runs on both Apple Silicon (MacBook) and Intel (iMac)
- 🪟 Liquid-Glass-style interface, app icon, and a built-in guide

## Requirements

- macOS 13 or newer on both Macs
- The two Macs connected by a **network cable**: Ethernet, Thunderbolt, or a USB-C → Ethernet adapter (a charge-only cable will **not** work)

## Build

No Xcode required — just the Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

This compiles a signed, universal `MacMonitor.app` into `build/`.

## Use

1. **MacBook:** open MacMonitor → **This MacBook** → allow *Screen Recording* → reopen → **This MacBook**.
2. **iMac:** copy the app over (AirDrop), open it (right-click → Open the first time), → **This iMac**.
3. The iMac finds the MacBook over the cable and shows the picture full-screen. Play anything with sound on the MacBook — you'll hear it from the iMac.

A friendly step-by-step guide (with diagrams) is included in [`instruction.html`](instruction.html) and inside the app under **“How to use”**.

## How it works

```
MacBook (sender)                          iMac (receiver)
────────────────                          ───────────────
ScreenCaptureKit  ── screen + audio ──►   Bonjour discovery (wired only)
VideoToolbox H.264                        AVSampleBufferDisplayLayer (video)
Network.framework  ── TCP over cable ──►  AVAudioEngine (sound)
```

Quality presets:

| Preset  | Resolution | FPS | Bitrate |
|---------|-----------|-----|---------|
| Smooth  | 1280      | 30  | 8 Mbps  |
| Balance | 1920      | 30  | 16 Mbps |
| Sharp   | 2560      | 60  | 40 Mbps |
| Max     | 2560      | 60  | 80 Mbps |

## Notes & limitations

- Video only goes **one way** (MacBook → iMac). No reverse input from the iMac.
- Wired only by design — if there's no cable, it won't connect.
- Not notarized (built and signed locally), so macOS asks to approve it on first launch. See the guide.

## License

[MIT](LICENSE) — do whatever you want. Made for fun.
