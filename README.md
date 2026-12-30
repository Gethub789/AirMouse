# AirMouse

**AirMouse** is a native macOS menu bar app that merges two MIT-licensed open-source projects into one app with two mutually exclusive modes:

- **HEAD Mode** (from [AirCursor](https://github.com/m-afham/AirCursor)): wear your AirPods in your ears — turn your head to move the cursor, hover/nod to click, shake to pause/resume, press the stem 1×/2×/3× (left click / right click / scroll mode), and remap tilt gestures.
- **CASE Mode** (from [AirPointer](https://github.com/oscarcreatess/airpointer)): keep both AirPods inside the closed case in your hand — move the case to point, tap front to click, twice to double-click, back to right-click, three times to drag (tap once to drop), twist to scroll, and control Keynote/PowerPoint slideshows.

> Only one mode runs at a time. Switching fully stops the old mode first, releases any held mouse button, restores audio devices and cursor size, and then starts the new mode. If a switch fails, both modes stop and everything is restored.

---

## Build & Run (NOT NEEDED CHECK RELEASES)

Requires macOS 15 or later (works with Xcode or Apple Command Line Tools — Swift 6+).

```sh
zsh ./build.sh
open AirMouse.app
```

`zsh ./build.sh` builds:
- Original procedural icons, case lid illustrations, and sounds (`scripts/make-assets.swift`)
- `ClosedCaseMotion.bin` (with opt-in `--experimental-airpods5` flag)
- `ClosedCaseRestore.bin`
- `AirCursorCore` module
- `AirMouse.app` (signed and registered with LaunchServices)

And runs all offline tests and checks automatically:
- `ClosedCaseMotion.bin --self-test`
- `AirMouse --self-test`
- `AirMouse --check-closed-case-native`
- `AirMouse --check-audio-output-policy`
- `AirMouse --check-closed-case-tap Tests/Fixtures/TapFixtures.csv`
- `AirCursorCoreTests` (pointer, differentiator, smoother, cursor history, gesture, dwell, settings migration, action map)
- `ModeSwitchTests` (mutual exclusion, teardown order, 10× mode switching, rollback on failure, emergency stop, AirPods 5 experimental gate)

---

## Required Permissions

1. **Accessibility** — required to move the cursor, click, drag, scroll, and send slideshow keys.
   - `System Settings → Privacy & Security → Accessibility → AirMouse`
   - *(Note: with ad-hoc signing `-`, macOS treats each rebuild as a new app, so re-enable Accessibility after rebuilding or run `tccutil reset Accessibility local.airmouse`.)*
2. **Motion & Fitness** — required to read `CMHeadphoneMotionManager` in HEAD mode (and on AirPods Pro 1 in CASE mode).
   - `System Settings → Privacy & Security → Motion & Fitness → AirMouse`
3. **Bluetooth** — required to discover, pair, connect, and open the AirPods case motion channel.
   - `System Settings → Privacy & Security → Bluetooth → AirMouse`

---

## Shortcuts (No Clashes)

| Shortcut | Action | Scope |
|---|---|---|
| `⌃⌥M` | Switch between HEAD and CASE mode | Global |
| `⌃⌥T` | Pause / resume active mode | Global |
| `⌃⌥S` | Toggle scroll mode | HEAD mode |
| `⌃⌥C` | Recenter pointer | Global |
| `⌃⌥D` | Start / drop drag | HEAD mode |
| `⌃⌥⌘X` | **Emergency Stop** — halt both modes, release mouse buttons, restore audio & cursor size | Global |

Your real mouse and trackpad always keep working.

---

## AirPods 5 Support (Not great)

AirPods 5 (standard and Wireless Charging Case models, H2 chip, released 2026) are supported without guessing any product ID:

1. **HEAD mode:** Never blocks AirPods 5 — uses `CMHeadphoneMotionManager` and checks for live motion samples and stem presses.
2. **CASE mode:** Starts from AirPointer's **AirPods 4 with ANC (H2)** path behind the **“Experimental: AirPods 5”** switch in **Settings → Modes** (**OFF by default**).
3. **Model detection:** Open **Settings → Diagnostics → Scan Paired AirPods** to read the real `device_productID`, `device_firmwareVersion`, and UARP `ModelName` from your Mac's `system_profiler SPBluetoothDataType -json`. No product ID is guessed or hardcoded.
4. **Safety confirmation:** Before sending any session commands (`0x4d`/`0x0f` flags, sensor start/stop, `MTIC` solicit/ACK/Abandon) to an unverified AirPods 5 pair, AirMouse shows what each command does and what could persist, and waits for your explicit confirmation. AirMouse **never** writes firmware.
5. **Diagnostic Mode:** Logs every connection step, live motion sample rate (Hz), firmware version, UARP `ModelName`, measured closed-case session duration (never assuming 30 minutes), and exact helper exit code to `~/Library/Application Support/AirMouse/Diagnostics/`.
6. **If closed-case motion does not work on AirPods 5:** HEAD mode stays working, AirMouse displays the exact failing step/exit code, and never fakes motion data.

---

## Safety Warnings (Before Using Case Mode)

Shown automatically before your first Case Mode session:

- **Case data (Pro 2/3):** Ending a session uses up diagnostic data stored on the case.
- **AirPods settings (Pro 2/3):** Some write-only connection flags (`0x4d`/`0x0f`) stay as the session set them; it is unknown whether they persist after a Bluetooth link reset.
- **Audio & Microphone:** HEAD mode routes Mac sound **ON** AirPods; CASE mode moves playback, system sounds, and microphone **OFF** all AirPods and restores them on exit (or at next launch after a force quit). Pro 2/3 connections briefly drop Bluetooth — do not connect during a call.
- **Silent audio:** Keeps the AirPods link active with silent zeros.
- **Cursor size:** Grows cursors smaller than 2× to 2× while pointing in CASE mode and restores them afterward (uses a private macOS call).
- **Session limit:** On tested models, closed-case sessions end about 30 minutes after the lid closes. AirMouse prompts you to open and close the lid to reconnect.
- **Privacy:** Zero network requests. Zero analytics. Never touches AirPods firmware.

---

## Manual Test Checklist (On Real Mac + AirPods)

- [ ] **HEAD mode:** Wear AirPods, start HEAD mode, verify pointer moves smoothly, hover clicks on a button (not plain text), nod clicks at the pre-nod spot, shake pauses/resumes, stem press 1×/2×/3× works, tilt gestures work.
- [ ] **CASE mode:** Complete first-use warnings, connect (open lid → close lid → flat surface → upright), complete 3-dot calibration, verify move, front tap click, double-tap, back tap right-click, 3-tap drag + 1-tap drop, twist-to-scroll, Keynote/PowerPoint slideshow next/prev.
- [ ] **AirPods 5:** Open **Settings → Diagnostics → Scan Paired AirPods** and verify real `productID` and `firmwareVersion`; test HEAD mode + stem presses; enable **Experimental: AirPods 5**, confirm consent prompt, test CASE mode, record sample rate (Hz), UARP `ModelName`, and **actual closed-case session duration** (do not assume 30 minutes).
- [ ] **Mode switching (10×):** Toggle `⌃⌥M` between HEAD and CASE 10 times. Confirm audio output switches cleanly, cursor size returns to normal on exit, and no mouse button is ever stuck down.
- [ ] **Emergency stop:** Start a drag, press `⌃⌥⌘X`, verify mouse button releases, both modes stop, and audio/cursor restore.
- [ ] **Force quit:** Force-quit AirMouse during CASE mode (while cursor is enlarged / audio moved), relaunch AirMouse, confirm cursor size and audio restore.
- [ ] **Sleep / wake:** Sleep the Mac during HEAD and CASE mode; verify buttons release and active mode pauses cleanly.
- [ ] **Bluetooth drop:** Move out of range or toggle Bluetooth off mid-session; verify no stuck mouse button, clean error message, and reconnect prompt.

---

## What Could Not Be Tested Here (Honesty Statement)

This build was created and tested on a **virtualized Apple M4 Mac (`APPLE_VIRTUAL`, Bluetooth Off, no Xcode GUI, no paired AirPods)**. The following **were NOT tested** against real hardware and must be verified on a physical Mac with real AirPods:

- Live `CMHeadphoneMotionManager` head-tracking samples and stem presses (HEAD mode)
- Real AirPods 5 `productID`, `firmwareVersion`, UARP `ModelName`, and closed-case session duration
- Real `ClosedCaseRestore` / `ClosedCaseMotion` Bluetooth reconnect and L2CAP `0x1001` channel (CASE mode)
- Real macOS audio/mic switching, `CGSSetCursorScale` resizing, Keynote/PowerPoint slideshow keys, sleep/wake, force-quit recovery, Bluetooth drop, and 10× physical mode switching

---

## Licensing & Attribution

- **AirCursor** — MIT License, © 2026 m-afham and AirCursor contributors
- **AirPointer** — MIT License, © 2026 Oscar Nicholas
- **AirMouse** — MIT License, © 2026 AirMouse contributors (see [LICENSE](LICENSE))
- AirPointer's `Assets/` folder is **not** covered by its MIT license and is **excluded** from AirMouse. All icons, case lid illustrations, and WAV sounds are original procedural assets generated by [scripts/make-assets.swift](scripts/make-assets.swift).
