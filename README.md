<div align="center">

<img src="docs/icon.png" width="112" alt="PinchDesk app icon">

# PinchDesk

**Your Mac on your iPhone, with a trackpad that feels like one.**

A free, open-source VNC app for iPhone and iPad. Formerly **Farglow** and **TailVNC**.<br>
Reach your Mac at home, or from anywhere over Tailscale or another private network.<br>
No account, no cloud relay, no tracking, nothing to install on the Mac.

[![iOS CI](https://github.com/Sancerio/pinchdesk/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Sancerio/pinchdesk/actions/workflows/ci.yml)

<img src="docs/demo.webp" width="100%" alt="A recording of PinchDesk. Light circles a Mac mini while it connects. A finger on the trackpad moves the Mac's pointer and ticks off a to-do. A finger on the dial scrolls the list. Then the keyboard opens under the trackpad, a command is typed, and it runs on the Mac.">

<sub>The real app, recorded in the iPhone simulator with a demo desktop. [Watch it as a video](docs/demo.mp4).</sub>

</div>

## Why it's nice to use

- **A laptop in your hand.** The Mac's screen sits on top and a trackpad below, with
  click buttons and a scroll dial you turn with one finger.
- **Type without losing the pointer.** The trackpad stays above the keyboard, next to
  a row of Mac keys: ⌘ ⌥ ⌃ ⇧, esc, tab, arrows and F1 to F12.
  Sideways or on an iPad, the keys and the trackpad can also sit next to each other.
- **Scrolling that feels like a Mac.** It moves pixel by pixel and glides to a stop.
- **Hold it sideways for the full screen.** Use it as a trackpad, or tap right where you
  want to click.
- **It keeps up.** It reconnects by itself after a dropped network or a trip to another
  app, and recovers if the picture freezes.
- **You see which computers are awake.** Each one is a small display showing the last
  screen you saw.

![Four iPhone screens: a Mac mini shown as a lit display with a Connect button, light circling the display while it connects, the Mac's screen above a trackpad with a trail of light behind a finger, and the same trackpad above the keyboard and a row of Mac keys.](docs/screens.jpg)

<details>
<summary><b>Everything else it does</b></summary>

- Right-click, drag, pinch to zoom, and a one-tap zoom that follows the pointer
- Three-finger swipes for Mission Control and Spaces, and a menu of common shortcuts
- Shortcuts from a hardware keyboard
- Sign in with your Mac account, or with a VNC password for other servers
- Passwords kept in the iPhone's Keychain
- A check, while you type an address, that something answers there
- A low data mode for slow connections
- Works with a host name, a Tailscale MagicDNS name, or an IP address

</details>

## Get it

**App Store:** coming soon. It will be free for 30 minutes of connected time a day, with a
one-time purchase to remove the limit.

**From source:** [build it with Xcode](#build-it-yourself) and run it on your own iPhone. That's
free and has no limit. It needs iOS 17 or newer.

## Set up your Mac

It takes about two minutes. On the same Wi-Fi there is nothing to install: skip step 1.
From anywhere else your iPhone has to reach the Mac over a private network, and
[Tailscale](https://tailscale.com) is an easy way to do that.

1. Install Tailscale on the Mac and the iPhone, and sign in on both.
2. On the Mac, open **System Settings → General → Sharing** and turn on
   **Screen Sharing**.
3. Open its details and keep **Allow access for** to the people who need it.
4. In PinchDesk, tap **+** and pick your Mac from the list, or enter its Tailscale name or
   address (usually `100.x.x.x`). Then enter your Mac user name and password.

> [!IMPORTANT]
> Never open port 5900 to the internet or forward it on your router. VNC doesn't encrypt
> the picture, so the private network is what keeps it private.

You don't need **VNC viewers may control screen with password**. It's an older sign-in
that uses only eight characters and can't unlock a locked Mac.

## Privacy and security

PinchDesk talks straight to your computer, and collects nothing about you. The full
[privacy policy](PRIVACY.md) is short.

<details>
<summary><b>What is and isn't protected</b></summary>

Classic VNC does not encrypt the framebuffer stream. PinchDesk should only be
used inside a trusted encrypted tunnel such as Tailscale, WireGuard, or an SSH
tunnel. Never expose TCP port 5900 directly to the public internet.

Mac Login encrypts the username and password during authentication, but it
does not encrypt the later framebuffer session or independently verify the
Mac's public key. Treat the private network tunnel as the primary security
boundary. Standard VNC authentication uses only the first eight password
bytes and cannot log in to a locked macOS account. PinchDesk stores remembered
credentials with
`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`; it does not sync the
credentials through iCloud.

While the list of computers is open, the app opens and closes a connection to each
saved address about every 20 seconds to see whether it answers. It sends nothing.

The picture on each computer's display is the last screen you saw. It is stored in
the app's caches, unreadable while the phone is locked, and deleted with the
computer.

See [SECURITY.md](SECURITY.md) for the security policy and current limitations.

</details>

## Build it yourself

Requirements:

- Xcode 16 or newer
- XcodeGen
- iOS 17 or newer

```sh
brew install xcodegen
xcodegen generate
xcodebuild \
  -project PinchDesk.xcodeproj \
  -scheme PinchDesk \
  -sdk iphonesimulator \
  CODE_SIGNING_ALLOWED=NO \
  build
```

The test suite includes a local mock RFB server that verifies protocol
negotiation, Apple RSA/AES account authentication, legacy VNC authentication,
Tight framebuffer delivery, quality negotiation, and the next incremental update
request end to end.
GitHub Actions also runs the unit, protocol integration, and UI tests on every
push and pull request.

To run on a physical iPhone, open `PinchDesk.xcodeproj`, select your Apple
development team for the PinchDesk target, and run it on the connected device.

### Releasing to TestFlight

Raise `CURRENT_PROJECT_VERSION` in `project.yml`, then run:

```sh
ASC_KEY_ID=… ASC_ISSUER_ID=… scripts/testflight.sh
```

It archives, signs, and uploads with an App Store Connect API key stored in
`~/.appstoreconnect/private_keys/`. The comments in the script list what else it needs. Internal testers get the build automatically.
TestFlight builds expire after 90 days.

<details>
<summary><b>How it works inside</b></summary>

PinchDesk speaks RFB 3.8, and Apple's `RFB 003.889` with Mac account sign-in (security type
33). It reads ZRLE and Zlib from Macs, Tight and JPEG from servers that offer them, and
raw pixels from the rest.

macOS Screen Sharing has no Tight encoder. A client that offers only Tight receives
uncompressed pixels, so PinchDesk asks Apple servers for ZRLE. The Low data mode also
drops to 15-bit color on Macs, because Apple ignores the Tight quality hints.

A VNC wheel click moves a Mac by a single pixel. PinchDesk instead sends the scroll
message Apple's own viewer uses (type 23), which carries exact distances and
momentum. Apple does not document it, so **Scrolling → Mac trackpad scrolling**
turns it off if a Mac does not respond.

- `RFBClient` owns the TCP connection and protocol state machine.
- `VNCAuthentication` implements the standard DES challenge response in pure
  Swift.
- `AppleRSAAuthentication` implements macOS security type 33 using Security
  and CommonCrypto system frameworks.
- `TightDecoder` handles fill, JPEG, palette, gradient, and persistent-zlib Tight
  rectangles using Apple image frameworks and the system zlib library.
- `ZRLEDecoder` handles the compressed rectangles macOS sends.
- `RFBFrameBuffer` applies raw and decoded rectangles and emits RGBA `CGImage`
  frames.
- `TouchInterpreter` turns raw touches into taps, slides, holds, scrolls, and
  pinches, and `TouchSurfaceView` feeds it from the picture and the trackpad.
- `ScrollMotion` turns finger movement into smooth steps with momentum.
- `RemoteCanvasView` draws the remote screen and turns those actions into input.
- `RemoteSessionModel` owns the session, including reconnection.
- SwiftUI views provide the computer list and remote controls.
- `KeychainStore` is the only persistence layer for credentials, and
  `ScreenPreview` keeps the last picture of each computer.

</details>

## What's next

- Copy and paste between the phone and the Mac
- Choosing between several displays
- Picture quality that adapts to the connection

## Contributing

Ideas, bug reports and pull requests are welcome. Start with
[CONTRIBUTING.md](CONTRIBUTING.md). Please keep new dependencies and network services out
of the default path unless they clearly improve security or compatibility.

Released under the [MIT License](LICENSE).
