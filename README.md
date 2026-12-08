# sunbird element themes (prototypes)

**These are testing prototypes, not finished themes.** They exist so that the element rules proposed for [Sunbird](https://github.com/sunbird-tools/sunbird) can be tried with something real. Expect rough edges, pages that were never looked at, and breakage on any Discord build other than the one below. They are not the released system24 or midnight themes and are not supported.

- `system24.theme.css`: an initial port of system24
- `midnight.theme.css`: an initial port of midnight

## what they need

- A Sunbird built with the element rules change: Gerrit topic [`element-rules`](https://review.sunbird.tools/q/topic:element-rules) (changes 1789 to 1801). Released Sunbird reads only the token colors in these files and ignores the rest.
- macOS on Apple silicon. Element rules are off on other platforms for now.
- Discord Phoenix build 2498 is the only build they were looked at on, on the Friends page and in a channel.

## install

Copy the `.theme.css` files into Sunbird's `themes` folder and pick one in the Themes tab.

Copy the `fonts` folder into the `themes` folder too, so that `themes/fonts/` holds the font files. Both themes need it: midnight uses Figtree, system24 uses DM Mono (regular and medium), each loaded from those files, so neither has to be installed on the Mac.

## what is in a file

Each file is one ordinary Sunbird theme: the `:root` token colors first, then the element rules (selectors on Discord's element ids such as `#sidebar-nav`). The language is described in `docs/element-rules.md` in the change.

## fonts

Figtree is by Erik Kennedy, under the SIL Open Font License; the license is in `fonts/OFL-Figtree.txt`. DM Mono is by the DM Mono Project Authors, under the SIL Open Font License; the license is in `fonts/OFL-DMMono.txt`.
