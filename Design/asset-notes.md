# YueJi brand assets

Current: every icon, its dark and tinted appearances, the Icon Composer layers for iOS 26 and later, the in-app
`YueJiLogo`, the small pictures of the icon choices and the IPA/AltStore fallbacks (`YueJiIcon@2x/@3x`) are original
shape drawings made by `python scripts/generate_icon.py` (Pillow and NumPy). There is no mascot and no moon artwork: the
Moon Island companion, the crescent `MoonBuddy`, the living moon, its photographs and the moon notification thumbnails
are all gone. See `docs/apple-native-design.md` for the visual language.

Earlier icon (historical): generated with the built-in imagegen tool, then exported as an opaque 1024 × 1024 RGB PNG for the iOS asset catalog.

Historical generation prompt:

Use case: logo-brand. Create a polished 1024x1024 opaque square iOS app icon for YueJi, a friendly personal expense and savings app. Full bleed deep midnight navy background, no rounded-square outer border (iOS clips it). Large original warm ivory crescent moon mascot, thick softly rounded crescent opening to the upper right, two small dark navy oval eyes and tiny curved smile on the lower central body, subtle coral cheeks. One small four-point golden sparkle floats inside the open upper-right crescent. Cheerful premium tactile 2.5D vector-like illustration, soft bevel and controlled glow, very clean silhouette readable at 40px, no clutter, no text, no letters, no currency symbols, no owl, no copied brand character. Centered generous 15 percent padding. Warm ivory with buttery golden lower edge against navy and a very subtle royal blue radial glow. Deliver only the square icon artwork.

Audio: original synthesized bell tones. Rebuild with `python3 scripts/generate_sounds.py`. No external soundtrack or sound sample used.

QA pending on iPhone: cold launch / warm return, silent switch, music playing, sound toggle, reduced motion, save response, goal reached and opening preview. Linux checks confirm source wiring and resource integrity; they do not verify native rendering or audio routing.

1.38 motion: 4.8-second skippable opening; hello, dance, star and hug interactions, each with a distinct cue. Launch cue is peak-limited to 14000 PCM units. Check quick repeated taps, skip during each stage, large text, reduced motion, and toggling sound off during playback on device.

1.38.2: opening and melody shortened to 1.6 seconds; overview companion panel removed. Save/delete/goal feedback stays. Verify DuitNow successful-transfer notification and optional title with the added regression tests.

1.39.0: unified chronological ledger with transfer-purpose badges and zoom destinations. Adaptive category buttons, large amount input and save progress/retry. Six active cues (opening/save/delete/undo/deposit/goal), selectable scope and independent haptics. Automatic result notifications are silent. Pending TNG arrivals persist across launches until dismissed. First-install notice tracking establishes a baseline. Native QA still required: timeline sorting/filtering, rapid save, failed storage, delete/undo, large text, Reduce Motion, mute switch, each sound mode, new arrival while backgrounded, and savings threshold celebration.

1.39.1: single feedback host selected by presentation ownership (main page or top modal), shared by save and undo. Removed skip and motion/sound settings page; existing preferences remain. Native QA: confirm TNG purpose while pushed and inside a modal, edit/save from expense details, delete then undo, nested detail dismissal, and savings deposit.
