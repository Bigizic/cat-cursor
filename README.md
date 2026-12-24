# Cat Cursor

A cat that replaces the arrow pointer on a Mac. It lives in the menu bar and is written entirely in Swift.

- The cat stands in for the plain arrow only. Typing, link and other pointers show as normal, and the cat vanishes and reappears with a puff.
- A small dot marks the exact click point.
- The menu has cat size, pointer speed, two coats, a ball of yarn, sounds (off by default) and Start at Login.

## Build

Needs macOS 14 or later and Xcode's command line tools.

```sh
./build.sh          # builds build/CatCursor.app
./build.sh install  # also copies it to ~/Applications and opens it
```

It uses private macOS functions to hide and read the pointer, so it cannot go on the App Store and a macOS update could break it.

## Credits

The cat's design, movement and ball come from [Cat cursor](https://cat-cursor-xi.vercel.app/) by @bitan_builds, ported to Swift. No licence was found for that work. The site lists the sound recordings as CC0.
