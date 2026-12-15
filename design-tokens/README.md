# Design tokens

`tokens.json` is the one place a design token's value is written. The values
come from [`docs/DESIGN_SYSTEM.md`](../docs/DESIGN_SYSTEM.md); a change to one
is a change to the other, in the same commit.

| Consumer                                 | How it reads the tokens                                                          |
| ---------------------------------------- | -------------------------------------------------------------------------------- |
| This web app                             | `bin/rails tokens:build` writes `app/assets/tailwind/tokens.css`, which Tailwind imports |
| `freemon-apps` (marketing site, mobile)  | a manual copy in `packages/tokens`, synced by hand                               |

freemon-apps keeps a manual copy in packages/tokens; sync it by hand when tokens change.

## The file

A string in braces, `"{primitive.color.neutral.50}"`, refers to another token
by its path. Keys starting with `$` are notes, not tokens.

| Section      | What it holds                                                                                              |
| ------------ | ---------------------------------------------------------------------------------------------------------- |
| `primitive`  | Raw values: brand and neutral colours, the spacing grid, font families, weights and sizes, radii, border widths, elevation, durations, easing, breakpoints. Lengths are in px, as the spec writes them. |
| `semantic`   | Meanings, one object a theme (`light` only, for now): backgrounds, foregrounds, borders, the primary action, selection, focus, the four status families, the chart series. A dark theme is a second object with the same keys. |
| `typography` | The type scale: size, line height and weight by role (`caption` … `display-lg`).                           |
| `fontStack`  | The font families of each language (`en`, `ja`, `zh-CN`), in order, and which is the default.              |
| `focus`, `motion`, `numeric` | The focus outline, the default transition, and `font-variant-numeric` for amounts.          |
| `role`       | The short names used as Tailwind utilities (`bg-canvas`, `text-ink`, `border-line`), each pointing at a semantic token, and which Tailwind size steps (`text-xs`, `text-sm` …) take which typography role. |

Components use roles (or semantic tokens), never a primitive.

## Changing a token (in this repository)

```sh
$EDITOR design-tokens/tokens.json
bin/rails tokens:build      # rewrites app/assets/tailwind/tokens.css
bin/rails test test/lib/freemon/design_tokens_test.rb
```

The test fails if the generated stylesheet is out of date, if a reference
points nowhere, or if a text colour falls below WCAG AA on a surface it is
used on. Commit the JSON and the generated stylesheet together.

## Other repositories

freemon-apps keeps a manual copy in packages/tokens; sync it by hand when tokens change.

The copy follows this file: a value is changed here first, then there. A
string in braces is a reference, resolved by a path lookup repeated until the
value isn't one; `lib/freemon/design_tokens.rb` does that for this app. The
font files are not tokens: a consumer installs the same families itself
(`@fontsource-variable/inter`, `@fontsource-variable/noto-sans-jp`,
`@fontsource-variable/noto-sans-sc`) and uses the family names in
`primitive.font.family`.
