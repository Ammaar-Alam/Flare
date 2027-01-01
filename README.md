<p align="center">
  <img src="assets/flare-icon.png" alt="Flare" width="140">
</p>

<h1 align="center">Flare</h1>

<p align="center">
  Type emoji anywhere on your Mac with <code>:shortcodes:</code>.<br>
  Free, open source and fully local.
</p>

Type `:sob` in any app, pick from the list at your cursor and keep typing. `:sob:` turns into 😭 right away.

- Finds emoji by name, by related words such as `suspicious` for 🤨, and with missing letters
- Puts the emoji you use most first
- Includes symbols and emoticons, and your own text, dates and images
- Leaves your clipboard as it was
- Turns itself off in the apps and websites you choose
- Imports your counts, shortcuts and settings from Rocket

There is no release yet.

## Build

Requires macOS 26 or later and Xcode 26 or later.

```sh
scripts/build-app.sh
open build/Flare.app
```

Run tests with `swift test`. See [Contributing](CONTRIBUTING.md) for more.

## Credits

Emoji names and related words come from [emojibase](https://github.com/milesj/emojibase), [emojilib](https://github.com/muan/emojilib) and [gemoji](https://github.com/github/gemoji). Updates use [Sparkle](https://sparkle-project.org).

## License

[GPLv3](LICENSE)
