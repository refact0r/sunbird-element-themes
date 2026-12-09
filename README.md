# sunbird element themes (prototypes)

**These are testing prototypes, not finished themes.** They exist so that the element rules proposed for [Sunbird](https://github.com/sunbird-tools/sunbird) can be tried with something real. Expect rough edges, pages that were never looked at, and breakage on any Discord build other than the one below. They are not the released system24 or midnight themes and are not supported.

- `system24.theme.css`: an initial port of system24
- `midnight.theme.css`: an initial port of midnight
- `translucent/`: translucent midnight with a live shader behind the window, one file per background

## what they need

- A Sunbird built with the element rules change: Gerrit topic [`element-rules`](https://review.sunbird.tools/q/topic:element-rules) (changes 1789 to 1801). Released Sunbird reads only the token colors in these files and ignores the rest.
- macOS on Apple silicon. Element rules are off on other platforms for now.
- Discord Phoenix build 2498 is the only build they were looked at on, on the Friends page and in a channel.

## translucent midnight (not available yet)

The files in `translucent/` are midnight with see-through, frosted panels over a shader drawn behind the window. They will not look like this on the fork from the Gerrit topic or on released Sunbird: they rely on `background: clear` and `backdrop-filter`, and on a patched `shader-background` plugin, which exist only in local builds for now. Elsewhere they show as plain dark midnight or with gaps where the window is cleared.

Each `midnight-translucent-*.theme.css` is generated from `translucent/source/` (the color flavor and the panel rules) and one shader from `translucent/shaders/`, which is the last block of the file. `contours.css` holds rules only the papercut variant has.

| file | in the Themes tab | background |
|---|---|---|
| `midnight-translucent.theme.css` | Midnight translucent | no shader: the panels over whatever is behind the window |
| `-ink-original` | ink | deep blue ink blooming through turquoise water, a fluid simulation |
| `-ink-dark` | ink, dark | the same with Midnight teal ink in dark navy water |
| `-ink` | ink, new | three inks folding into each other over a night ground, stirred by the pointer |
| `-shallows` | water | clear shallow water over sand, with real ripples under the pointer |
| `-strata` | hills | cobalt and coral ridges under a banded sun, in parallax |
| `-folds` | ribbons | twisting ribbons of saturated colour over a dark ground |
| `-dither` | dither | a flowing gradient printed as an ordered dither in five inks |
| `-contours` | papercut | flat bands of a morphing height field in blues and violets, with light panels |
| `-rays` | rays | violet, blue and white light shafts from a star at the top edge |
| `-liquid` | liquid | marbled ultramarine, violet and magenta paint combed into folds |
| `-photo` | halftone, vineyard | a halftone print of a photo |
| `-photo-tahoe` | halftone, tahoe | the same, inked for a Lake Tahoe picture |
| `-photo-iceland` | halftone, iceland | the same, inked for the picture of midnight's background flavor |

The three halftone variants read a picture from the `themes` folder, named in the `@image` comment above the shader (`sonoma-horizon.jpg`, `tahoe.jpg`, `iceland.jpg`). The pictures are not in this repository; any JPEG or PNG up to 4096 pixels works under that name. The iceland one is midnight's own, at `https://refact0r.github.io/midnight-discord/assets/iceland.jpg`.

## install

Copy the `.theme.css` files into Sunbird's `themes` folder and pick one in the Themes tab. The translucent ones go in the same folder, next to the others, not in a subfolder.

Copy the `fonts` folder into the `themes` folder too, so that `themes/fonts/` holds the font files. Both themes need it: midnight uses Figtree, system24 uses DM Mono (regular and medium), each loaded from those files, so neither has to be installed on the Mac.

## what is in a file

Each file is one ordinary Sunbird theme: the `:root` token colors first, then the element rules (selectors on Discord's element ids such as `#sidebar-nav`). The language is described in `docs/element-rules.md` in the change.

## fonts

Figtree is by Erik Kennedy, under the SIL Open Font License; the license is in `fonts/OFL-Figtree.txt`. DM Mono is by the DM Mono Project Authors, under the SIL Open Font License; the license is in `fonts/OFL-DMMono.txt`.
