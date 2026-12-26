# PocketDash

A native iPhone app for a home server, in SwiftUI. iOS 26 or newer.

- Server: running apps, load, sites, restart and shut down
- Storage: drives and what fills them
- Galleries: PicPeak client galleries, with links, QR codes and closing dates
- Health: steps, sleep and heart rate
- Notifications, plus Home and Lock Screen widgets

## Run it

1. Put your server's address in `Sources/Config.swift`.
2. Open `PocketDash.xcodeproj`, choose your own team under Signing, and change the `com.example` bundle IDs (also in `Sources/Info.plist` and `Sources/Reminders.swift`).
3. Run.

After changing `project.yml`, run `xcodegen`.

## The server side

The app reads one JSON feed, `GET /mstate`, from a small dashboard service on the server. That service is not in this repo, so the app shows no data until you write your own. The fields it reads are in the page files under `Sources`.

Commands (`/power`, `/restart`, `/stop`, `/pihole`, `/extend`, `/g/...`) carry a key each phone makes for itself. The server has to accept that phone first (`/pair`) and should refuse everyone else.

Plain HTTP is allowed because the traffic is meant to run inside a VPN such as Tailscale. Don't put the server side on the open internet.
