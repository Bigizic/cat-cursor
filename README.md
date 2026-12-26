# Cat Cursor

A cat that replaces the arrow pointer on a Mac. It lives in the menu bar and is written entirely in Swift.

- Four cats: a furry black House Cat, a white blue-eyed Persian, and the flat Classic Black and Classic Orange. The fur is grown live on the graphics chip and moves with the cat.
- The cat stands in for the arrow, and has its own poses for links, resizing and grabbing. Typing and every other pointer show as normal, and the cat vanishes and reappears with a puff.
- Customize gives every cat its own fur and eye colours, a border (none, line or glow, any colour, thin to thick), whole outfits, and single hats, glasses, collars, clothes, capes and wings, each in any colour.
- Shake the pointer hard or click seven times quickly and the cat falls over with stars and birds round its head.
- ⌘⇧↑ and ⌘⇧↓ make the cat bigger and smaller. While this is on, those keys do not reach other apps; the menu can turn it off.
- A small dot marks the exact click point.
- The menu has the four cats, Dress Up, Customize, cat size, pointer speed, a ball of yarn, sounds (off by default) and Start at Login.

## Install

1. Open `CatCursor.dmg` and drag CatCursor into Applications.
2. Open it from Applications. The app is not notarized by Apple, so the first time macOS may refuse. If it does, go to System Settings → Privacy & Security, scroll down and choose Open Anyway.
3. A small window asks whether it should start at login, then closes. The cat stays in the menu bar and never appears in the Dock.

It works on Apple and Intel Macs with macOS 14 or later, and needs no permissions.

## Build

Needs Xcode's command line tools.

```sh
./build.sh          # builds build/CatCursor.app
./build.sh dmg      # also packs build/CatCursor.dmg for sharing
./build.sh install  # also copies it to ~/Applications and opens it
```

It uses private macOS functions to hide and read the pointer, so it cannot go on the App Store and a macOS update could break it.

`tools/make-icon.sh` redraws the app icon from the cat itself.

## Credits

The cat's design, movement and ball come from [Cat cursor](https://cat-cursor-xi.vercel.app/) by @bitan_builds, ported to Swift. No licence was found for that work. The site lists the sound recordings as CC0.
