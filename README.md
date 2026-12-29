<p align="center">
  <img src="docs/banner.png" alt="Nightdial: live TV guide" width="100%">
</p>

<p align="center">
  <b>Nightdial</b> is an IPTV player with a full TV guide for <b>Fire TV</b>, <b>Apple TV</b>, <b>iPhone</b>, <b>iPad</b> and the <b>web</b>.<br>
  Sign in with Xtream Codes, an M3U playlist or your own Emby server, browse the guide, watch movies and series, and pause or rewind live TV.
</p>

<p align="center">
  <a href="https://s515bx.github.io/Nightdial/"><b>Website</b></a> ·
  <a href="https://github.com/S515BX/Nightdial/releases/download/firetv/Nightdial-FireTV.apk"><b>Fire TV app</b></a> ·
  <a href="https://github.com/S515BX/Nightdial/releases/download/appletv/Nightdial-AppleTV.ipa"><b>Apple TV app</b></a> ·
  <a href="https://github.com/S515BX/Nightdial/releases/download/ios/Nightdial.ipa"><b>iPhone &amp; iPad app</b></a> ·
  <a href="https://s515bx.github.io/Nightdial/app/"><b>Web player</b></a>
</p>

## Features

- **Three ways to sign in**: Xtream Codes (server, username, password), an M3U playlist link with an optional XMLTV guide link, or your own Emby server. Compressed `.xml.gz` guides work, and a `get.php` M3U link signs in with Xtream Codes automatically. The app starts empty, with no demo.
- **Full TV guide (EPG)**: a smooth-scrolling grid of what's on now and next. ← goes back through shows that already aired (up to 12 hours), with catch-up where your provider keeps recordings. Search channels and programs, or jump to a channel by number.
- **Emby (and Jellyfin)**: sign in to your own media server and Nightdial becomes your library: movies and TV shows with covers, descriptions, cast, ratings, seasons and episodes, Continue watching, Next up, Recently added, your libraries and genres. What you watch, and what you mark as watched, syncs back to Emby. Fire TV plays the original files (4K, HEVC, Dolby…); iPhone and the web get a version Emby converts when a file needs it. Only an access token is kept, never your Emby password, and removing the playlist signs the device out.
- **Movies & Series**: shows up when your subscription includes them. Browse by category, search, see details, seasons and episodes, and pick up where you left off.
- **Pause, rewind and scrub live TV**: press OK while watching for the player panel, like TiviMate: program info, a timeline to scrub with ◀ ▶ (faster the longer you hold), and buttons for pause, ±30 s, back to live, picture shape, audio track and favorites.
- **Playlist options**, kept for each playlist: name, login, guide source (provider or XMLTV), guide time shift, channel numbers (provider's or 1, 2, 3…), sorting, the group it opens on, stream format, User-Agent, Movies & Series on or off, and hiding adult groups.
- **Other video players**: full screen, catch-up and movies can open in VLC or MX Player on Fire TV (or anything installed), and VLC, Infuse or nPlayer on iPhone and iPad.
- **VPN**: on Fire TV, a built-in WireGuard VPN. Send the config from your phone: open the address the TV shows and paste it, with no typing on the remote. Optionally connect when Nightdial starts, or only play when a VPN is on. iPhone and iPad show when your VPN app is on and can hold playback until it is.
- **Picture shape and best picture**: 16:9 (default), Fit, Zoom, Stretch or 4:3. Streams open at their highest quality, and on Fire TV Xtream channels play the provider's original MPEG-TS stream when the account allows it.
- **Your channels, your way**: hold OK on a channel (touch and hold on iPhone, right-click on the web) for its options, like TiviMate: favorites, program details, other airings, another player, rename it, give it your own number, hide it or its group. Favorites in your own order and hidden groups are in Settings → Edit channels. Put your groups in your own order too: hold OK on a group in the groups list on Fire TV, or Groups → Arrange on iPhone.
- **Stream details**: the channel banner and player panel show the resolution (4K, 1080p…), frame rate, video codec and audio (Dolby Digital 5.1, AAC stereo…).
- **Themes**: everyday themes plus holiday themes with their own scenery and particles (bats, snow, leaves, fireworks…) that can switch on in season. Pick highlight and menu colors, fonts and interface size.
- **Every channel shows its picture on iPhone**: channels whose video Apple's player can't show (HEVC or MPEG-2 in a live stream, often 24/7 channels, which played sound only) switch to a built-in VLC engine on their own, and start there from then on. Touch and hold a channel to pick the player yourself.
- **Stays connected**: when your provider drops a stream (busy servers, links that expire, a connection limit), Nightdial opens it again on its own within a second or two, then keeps trying for about a minute before showing an error. A picture that freezes is reopened too.
- **iPhone Duo**: uses the whole of both screens. Opened wide, the picture sits on one side of the fold and the program info on the other, movie covers never straddle it, and the sign-in card sits beside it; held tall, the picture is above the fold and the guide below. On the small outer screen turned sideways, the guide keeps its room.
- **Smooth on every screen**: menus, lists and the guide glide instead of jumping a page at a time, and the item you're on always has room around it.
- **Private and secure**: passwords, playlist links, Emby access tokens and the VPN key are stored encrypted on your device (Android Keystore on Fire TV, Keychain on iPhone) and only ever sent to your provider. The app pages run only their own code under a strict content security policy, can't be framed, and Fire TV backups are off.

## Download

| App | Download | Install with |
| --- | --- | --- |
| Fire TV | [Nightdial-FireTV.apk](https://github.com/S515BX/Nightdial/releases/download/firetv/Nightdial-FireTV.apk) | Downloader app (code **7856110**) or adb |
| Apple TV (tvOS 17+) | [Nightdial-AppleTV.ipa](https://github.com/S515BX/Nightdial/releases/download/appletv/Nightdial-AppleTV.ipa) | [Sideloadly](https://sideloadly.io) (signs it with your Apple ID) |
| iPhone and iPad | [Nightdial.ipa](https://github.com/S515BX/Nightdial/releases/download/ios/Nightdial.ipa) | [Sideloadly](https://sideloadly.io) (signs it with your Apple ID) |
| Web | [Web player](https://s515bx.github.io/Nightdial/app/) or the computer version from the [website](https://s515bx.github.io/Nightdial/#web) | A browser; the computer version runs with `node server.js` |

GitHub builds the apps every time something in `ios/`, `tvos/` or `firetv/` changes; only builds from `main` are published. Each release lists the file's SHA-256 so you can check your download.

### Fire TV

1. On the Fire Stick: Settings → My Fire TV → About, select the device name 7 times. Then in **Developer options** turn on **Apps from Unknown Sources** (or allow the Downloader app to install apps).
2. Install the free **Downloader** app from the Amazon Appstore.
3. Open Downloader, type the code **`7856110`** where it asks for a URL, and press **Go**. Then press **Install**.
   The code always gets the newest version. You can also type the full address,
   `https://github.com/S515BX/Nightdial/releases/download/firetv/Nightdial-FireTV.apk`,
   or install from a computer: `adb connect <fire-stick-ip>` then `adb install -r Nightdial-FireTV.apk`.

New builds install over the old one and keep your playlists and favorites.

**On the remote**

| Button | In the guide | In full screen |
| --- | --- | --- |
| ↑ ↓ | Move between channels | Change channel |
| ← → | Earlier and later programs, back to 12 hours ago | ← channel list |
| OK | Watch, or open program details and catch-up | Player panel: timeline (◀ ▶ to scrub, OK to jump) and buttons (▼) |
| OK (hold) | Channel options: favorites, details, find other airings, another player, rename, change number, hide channel or group, reload guide | |
| ▶❚❚ | Watch the selected channel | Pause and play |
| ◀◀ ▶▶ | Jump a screen earlier or later in the guide | Rewind and fast-forward 30 s |
| Back | Back to the playing channel, then the channel groups (← for the main menu); **press Back twice there to exit** | Clears the channel banner, closes the panel, then back to the guide |
| ☰ | Program details | Channel options (favorite, hide, picture shape, audio, another player) |

Nightdial opens on your last channel in full screen; press Back for the guide (turn this off in Settings → Open in full screen). In the channel groups, hold OK on a group to move it: ↑ ↓ move it, OK or Back puts it down.

### Apple TV (Sideloadly)

1. Download `Nightdial-AppleTV.ipa` on your computer and install [Sideloadly](https://sideloadly.io).
2. Put the computer and the Apple TV on the same network. On the Apple TV, open **Settings → Remotes and Devices → Remote App and Devices** and leave that screen open.
3. In Sideloadly, choose the Apple TV and type the code it shows to pair.
4. Drag in `Nightdial-AppleTV.ipa`, enter your Apple ID and press **Start**. If the Apple TV asks for Developer Mode, turn it on in Settings → Privacy & Security.
5. With a free Apple ID the app lasts 7 days, then needs installing again. Your playlists stay.

The buttons work as on Fire TV: the center button is OK, hold it for channel options, and Back goes to the playing channel, then the groups. MKV movies and channels Apple's player can't show play in the built-in VLC engine.

### iPhone and iPad (Sideloadly)

1. Download `Nightdial.ipa` on your computer.
2. Install [Sideloadly](https://sideloadly.io). On Windows it needs iTunes and iCloud from Apple's website, not the Microsoft Store versions.
3. Plug in your iPhone, drag `Nightdial.ipa` into Sideloadly, enter your Apple ID and press **Start**.
4. On the iPhone: Settings → General → VPN & Device Management → your Apple ID → **Trust**. Turn on Developer Mode if asked (Settings → Privacy & Security) and restart.
5. With a free Apple ID the app lasts 7 days. Turn on Sideloadly's automatic refresh, or press Start again before then.

On iPhone, most M3U channels need to be HLS (`.m3u8`) streams; Xtream-style `.ts` links are switched to `.m3u8` automatically. Movies in `.mkv` format play on Fire TV and the web but not on iPhone.

### Web

Open the [web player](https://s515bx.github.io/Nightdial/app/). Browsers block plain-`http` IPTV servers on secure web pages, so for most providers use the computer version: download it from the [website](https://s515bx.github.io/Nightdial/#web), run `node server.js` (Node.js 18+) and open http://localhost:8080.

## What's inside

- `firetv/`: Android TV app for Fire TV (Fire OS 5+). Opens in Android Studio.
- `ios/`: SwiftUI app (iOS 16+). Open `Nightdial.xcodeproj` in Xcode 27.1+ (the iOS 27.1 SDK, for iPhone Duo) if you have a Mac.
- `tvos/`: the Apple TV app (tvOS 17+). It shares the iPhone app's core in `ios/Nightdial/`. Run `./fetch-vlckit.sh`, then open `NightdialTV.xcodeproj`.
- `web/`: the computer version, with a small Node.js relay for your provider.
- `site/`: the website (home page and web player), published with GitHub Pages.
- `brand/`: the Nightdial logo (`icon.svg`) and the scripts that render the app icons, the Fire TV banner and this page's banner.
- `docs/`: the banner on this page.

Nightdial doesn't include any channels. Use it with a service you subscribe to.

The iPhone and iPad app includes [VLCKit](https://code.videolan.org/videolan/VLCKit) (MobileVLCKit 3.7.5) by VideoLAN, under the GNU LGPL 2.1 or later; its license comes with it, and `ios/fetch-vlckit.sh` downloads the exact build used. The Apple TV app includes TVVLCKit 3.7.4 under the same license (`tvos/fetch-vlckit.sh`). Nightdial's own source is all in this repository, so you can rebuild the app with a different VLCKit.
