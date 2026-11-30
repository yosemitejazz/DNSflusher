<img width="124" height="124" alt="AppIcon-iOS-Default-1024@1x" src="https://github.com/user-attachments/assets/6be8ce0f-3ce7-4620-90e2-f05ac458dba3" />

# DNSflusher

A tiny macOS app that flushes your DNS cache with one click.

Made by [Claude](https://www.anthropic.com) with the help of Yosemite Arriaga, made for the Monochrome project.

<img width="472" height="564" alt="Screenshot 2026-11-29 at 9 08 09 PM" src="https://github.com/user-attachments/assets/54813f86-47a6-4525-81ea-851f0c156739" />

Press **Flush**, approve the administrator prompt, and DNSflusher runs:

```
dscacheutil -flushcache && killall -HUP mDNSResponder
```

- Works on **Intel and Apple Silicon** Macs (universal app)
- Requires **macOS 13 (Ventura) or later**
- One small window, no background processes, no network access
- Keeps a log at `~/Library/Logs/DNSflusher/DNSflusher.log`

**Website:** https://yosemitejazz.github.io/DNSflusher/

## Install

### Option 1: Download

1. Download `DNSflusher.zip` from the [latest release](https://github.com/yosemitejazz/DNSflusher/releases/latest) and unzip it.
2. Drag `DNSflusher.app` to your Applications folder.
3. Open it. Because the app is not notarized by Apple, macOS will block it the first time. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.

If macOS still refuses to open it, run this in Terminal and try again:

```
xattr -cr /Applications/DNSflusher.app
```

### Option 2: Build it yourself

You need the Xcode Command Line Tools (`xcode-select --install`).

```
git clone https://github.com/yosemitejazz/DNSflusher.git
cd DNSflusher
./build.sh
```

This creates a universal `DNSflusher.app` in the same folder. To use your own icon, replace `icon.png` (1024x1024), or add an `AppIcon.icns`, or an Icon Composer `AppIcon.icon` file next to `build.sh` before building.

## Privacy and safety

- The administrator prompt comes from macOS. DNSflusher never sees your password.
- The app only runs the two commands shown above. The full source is in `DNSflusher.swift`.
- The log stays on your Mac and contains no personal data beyond your macOS version and the app location.

## Troubleshooting

If a flush fails, click **Show Log** in the app (or open `~/Library/Logs/DNSflusher/DNSflusher.log`) and include the last lines when you open an issue.

## Notes for maintainers

To publish a release, build the app and zip it:

```
ditto -c -k --keepParent DNSflusher.app DNSflusher.zip
```

Then attach `DNSflusher.zip` to a new GitHub release.
