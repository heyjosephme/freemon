# NorenBooks — Brand Identity & Product Design System

## 1. Purpose of This Document

This document is the long-lived source of truth for visual and interaction design decisions across the product (web app, marketing site, mobile app, and financial documents).

Do not introduce new colors, typography, decorative styles, spacing values, or component conventions without a clear functional justification. When a change is justified, update this document in the same change.

Implementation tasks reference this document; task-specific scope and sequencing live in the task prompt, not here.

## 2. Brand Context

- Brand name: NorenBooks (decided). The web app is still named **Freemon** in code, packages, and UI strings; renaming it is a separate task and not part of visual design work.
- Japanese name: ノレンブックス
- Marketing site: currently `norenbooks-hp.heyjoseph.me`; a dedicated NorenBooks domain will be purchased in the coming weeks, so the site URL must be a single configurable value
- Web app: currently `freemon.heyjoseph.me`
- Contact: contact@heyjoseph.me
- Primary market: Japan
- Product category: Accounting, bookkeeping, invoicing, and tax filing software
- Product positioning: Modern accounting SaaS for Japan
- Supported languages: Japanese, English, and Simplified Chinese

The primary audience includes freelancers, independent professionals, sole proprietors, and small business owners.

The product should make accounting feel manageable, organized, understandable, and approachable without compromising accuracy or professionalism.

## 3. Creative Direction

**Contemporary Noren × Digital Ledger**

Combine the cultural identity of an abstract Japanese noren with the structured visual language of modern accounting software.

The identity should be rooted in contemporary Japanese modernism, geometric abstraction, modular composition, intentional negative space, and restrained visual expression.

The product should feel like a thoughtfully designed Japanese technology company rather than a traditional Japanese shop, a generic fintech startup, or an administrative enterprise application.

### Brand Personality

- Trustworthy but not conservative
- Professional but not corporate
- Intelligent but not intimidating
- Approachable but not childish
- Minimal but not generic
- Japanese-rooted but internationally relevant
- Quietly sophisticated
- Precise, structured, and dependable

### Core Design Principles

- Clarity over decoration
- Structure over complexity
- Functionality over visual novelty
- Consistency over individual expression
- Accessibility over aesthetic preference
- Confidence without intimidation
- Warmth without excessive playfulness
- Timelessness over short-lived design trends

AI is a product capability, not a decorative visual theme.

Do not use generic AI sparkle icons, futuristic gradients, glowing effects, or chatbot-inspired aesthetics to communicate intelligence.

## 4. Logo and Visual Identity

### 4.1 Brand Mark

The brand mark is an abstract geometric interpretation of a traditional Japanese noren.

It consists of three vertically oriented panels with subtle folding geometry and intentional negative space.

The symbol should communicate:

- Structure
- Continuity
- Commercial trust
- Openness
- Order
- Quiet movement

Preserve the established Contemporary Noren symbol from the approved creative direction.

Do not replace it with a book, calculator, currency symbol, chart, or generic fintech icon.

### 4.2 Geometric Construction

When constructing or refining the vector artwork:

- Use three panels with equal nominal widths.
- Maintain consistent panel spacing.
- Maintain a consistent inclination angle across corresponding panel edges.
- Use a shared geometric construction grid.
- Preserve the characteristic central fold.
- Use intentional negative space to separate the panels.
- Avoid unnecessary geometric details.
- Apply optical corrections only where necessary to improve visual balance.
- Do not distort the symbol to fit arbitrary containers.

The final geometric proportions must be established in the master vector asset rather than recreated independently in individual components.

### 4.3 Wordmark

Use the original CamelCase spelling: **NorenBooks**.

The wordmark should feature:

- Modern sans-serif typography
- Balanced letter proportions
- Medium-to-bold visual weight
- Controlled tracking
- Carefully adjusted kerning

Do not use alternative capitalization such as NORENBOOKS or norenbooks as the primary brand wordmark.

Once finalized, the wordmark must be stored as vector artwork rather than reproduced using ordinary HTML text.

### 4.4 Logo Variants

Maintain a consistent family of approved logo assets:

- Primary horizontal lockup
- Standalone brand mark
- Reversed horizontal lockup
- Reversed standalone mark
- Monochrome black version
- Monochrome white version
- Application icon
- Simplified favicon

All variants must preserve the same core geometry.

The monochrome version must communicate the panel structure through silhouette and negative space rather than relying on differences in color.

### 4.5 Clear Space

Define H as the height of the standalone brand mark.

Maintain a minimum clear space of 0.5H around the logo lockup and standalone mark in standard brand applications.

Application icons and favicons may use dedicated optical padding appropriate to their containers.

### 4.6 Minimum Sizes

Use the following provisional minimum sizes, subject to optical validation:

- Horizontal logo lockup: 120px wide on screen
- Standalone standard brand mark: 24px high
- Simplified favicon: 16 × 16px
- Standard favicon: 32 × 32px
- Printed horizontal logo: 30mm wide
- Printed standalone mark: 6mm high

Use a simplified solid-color symbol at sizes below 24px.

Do not render the logo below 16px.

Verify legibility at actual rendering sizes rather than relying on enlarged previews.

### 4.7 Rendering Rules

- Use SVG as the primary digital logo format.
- Use flat solid colors.
- Do not use gradients, shadows, bevels, textures, or three-dimensional effects.
- Do not stretch, rotate, outline, or recolor the logo arbitrarily.
- Use the reversed white logo on dark brand surfaces.
- Use monochrome variants for single-color printing.

If finalized vector assets are unavailable, identify this dependency explicitly. Do not invent a replacement logo or treat generated concept artwork as a production-ready asset.

## 5. Color System

### 5.1 Core Brand Palette

Use the following fixed brand color primitives.

| Token | Name | HEX |
|---|---|---|
| brand.ink | Ink Green | #0F2E2B |
| brand.sage | Moss Sage | #6B8F7B |
| brand.ivory | Sand Ivory | #F5F2E9 |
| brand.plum | Dusty Plum | #7A5165 |
| brand.coral | Clay Coral | #D4745F |

These colors constitute the permanent core brand palette.

Do not introduce additional decorative brand colors.

Additional neutral, semantic, and data visualization colors are permitted only when required for functionality or accessibility.

### 5.2 Color Responsibilities

**Ink Green — Primary Brand Color**

Use for:

- Primary brand identity
- Primary actions
- Active navigation
- Strong visual emphasis
- High-contrast brand surfaces
- Primary text where appropriate

Ink Green should remain the dominant chromatic color throughout the product.

**Moss Sage — Secondary Brand Color**

Use for:

- Selected-state backgrounds
- Secondary graphic elements
- Subtle surface tints
- Primary data visualization series where contrast permits
- Supporting brand imagery

Do not use Moss Sage as ordinary foreground text on white or Sand Ivory backgrounds.

Do not use Moss Sage for critical information unless the required contrast ratio is satisfied.

**Sand Ivory — Warm Brand Neutral**

Use for:

- Marketing backgrounds
- Brand-led surfaces (onboarding, empty states, completion screens)
- Subtle brand accents in the application (`background.brand`)

Do not use Sand Ivory as the general application canvas. The application canvas is `background.canvas` (#FAFAF8), and dense financial data, forms, and tables sit on white (`background.surface`).

**Dusty Plum — Categorical Accent**

Use exclusively for:

- Secondary data visualization series
- Non-semantic categorical labels

Do not use Dusty Plum for primary buttons, navigation, large background surfaces, decorative gradients, error states, or general visual emphasis.

**Clay Coral — Negative-State Accent**

Use exclusively within the negative financial and destructive semantic color family:

- Errors
- Overdue payments
- Negative balances requiring attention
- Financial losses
- Destructive actions
- Adverse financial indicators

Use accessible semantic variants for foreground text and interactive elements.

Do not automatically treat ordinary expenses, accounting debits, or every negative numeric value as an error.

The meaning of financial data must be determined by its accounting context.

Do not use Clay Coral as a general decorative accent.

### 5.3 Color Distribution

For brand-led compositions, use the following approximate visual distribution:

- 70% neutral surfaces, including white and Sand Ivory
- 20% Ink Green and Moss Sage
- No more than 10% combined decorative and categorical accents

Ink Green and neutral surfaces must visually dominate.

These proportions are art direction guidelines, not literal pixel-count requirements.

Functional semantic indicators and data visualization are exempt when additional color is required to communicate information accurately.

Do not combine Plum and Coral decoratively.

### 5.4 Neutral Color Primitives

| Token | HEX |
|---|---|
| neutral.0 | #FFFFFF |
| neutral.50 | #FAFAF8 |
| neutral.100 | #F0F1EE |
| neutral.200 | #E3E7E3 |
| neutral.300 | #CDD5D0 |
| neutral.400 | #89968F |
| neutral.500 | #66736C |
| neutral.600 | #4D5B53 |
| neutral.700 | #36423C |
| neutral.800 | #25332D |
| neutral.900 | #18231F |
| neutral.950 | #101915 |

Use neutral colors to establish hierarchy, readability, borders, surface separation, and disabled states.

Avoid blue-tinted or purple-tinted gray palettes unless explicitly approved.

### 5.5 Semantic Colors

Keep semantic colors separate from brand color primitives.

Use the following initial semantic token values.

| Semantic State | Foreground | Background | Border |
|---|---|---|---|
| Success | #276749 | #EAF4EE | #B7D8C4 |
| Warning | #855A15 | #FBF4E3 | #E5D09C |
| Error | #A33F32 | #FCEEEA | #E8B9AF |
| Information | #315E7D | #EAF2F7 | #B8D1E2 |

Semantic colors must communicate functional meaning rather than serve as decorative accents.

Use consistent semantic colors across alerts, validation messages, status indicators, notifications, and financial workflows.

### 5.6 Accessibility and Contrast

Target WCAG 2.2 Level AA accessibility.

- Normal text contrast ratio: at least 4.5:1.
- Large text contrast ratio: at least 3:1.
- Meaningful non-text interface elements: at least 3:1 against adjacent colors where applicable.
- Focus indicators must remain clearly distinguishable.
- Do not communicate status or meaning through color alone.
- Pair semantic colors with text, icons, or other meaningful visual indicators.
- Do not reduce text opacity arbitrarily.
- Validate actual foreground and background combinations.

Brand palette values do not automatically qualify as accessible text or interactive colors.

Use darker or lighter semantic variants when necessary.

## 6. Typography and Internationalization

### 6.1 Typeface Selection

NorenBooks supports Japanese, English, and Simplified Chinese.

Maintain a balanced trilingual typographic system with locale-aware font selection.

| Language | Locale | Typeface |
|---|---|---|
| English | en | Inter |
| Japanese | ja | Noto Sans JP |
| Simplified Chinese | zh-CN / zh-Hans | Noto Sans SC |

Use Inter for Latin characters and financial numerals across all supported locales where appropriate.

Use language-specific CJK fonts for Japanese and Simplified Chinese characters.

Do not use Noto Sans JP as the default font for Simplified Chinese content.

Do not use Noto Sans SC as the default font for Japanese content.

### 6.2 Locale-Aware Font Stacks

English:

`Inter, system-ui, sans-serif`

Japanese:

`Inter, "Noto Sans JP", "Hiragino Sans", "Yu Gothic", sans-serif`

Simplified Chinese:

`Inter, "Noto Sans SC", "PingFang SC", "Microsoft YaHei", sans-serif`

Set the document language attribute according to the active locale.

Apply explicit language attributes to multilingual content where necessary to ensure appropriate glyph selection.

Load only the font resources required by the active locale where practical.

Avoid unnecessary full CJK font downloads.

Prefer self-hosted, optimized font assets where supported by the existing architecture.

### 6.3 Typography Scale

| Role | Font Size | Line Height | Weight |
|---|---|---|---|
| Caption | 12px | 18px | 400 |
| Supporting text | 13px | 20px | 400 |
| UI label | 14px | 20px | 500 |
| Body | 14px | 22px | 400 |
| Body large | 16px | 24px | 400 |
| Section heading | 18px | 28px | 600 |
| Page heading | 24px | 32px | 600 |
| Display small | 32px | 40px | 600 |
| Display large | 48px | 60px | 600 |

Use the display scale primarily on marketing pages.

Avoid oversized headings inside the accounting application.

Use a maximum of four standard font weights:

- 400 — Regular
- 500 — Medium
- 600 — Semibold
- 700 — Bold

### 6.4 Financial Typography

Financial information requires precise numerical presentation.

- Use tabular lining numerals.
- Apply `font-variant-numeric: tabular-nums lining-nums`.
- Right-align monetary values and comparable numerical columns.
- Left-align descriptive text.
- Maintain consistent decimal alignment where applicable.
- Use locale-aware number and currency formatting.
- Do not display unnecessary decimal places.
- Preserve meaningful negative signs.
- Prevent monetary values from wrapping across multiple lines.
- Use consistent formatting for totals, subtotals, and balances.

Do not use monospaced typography for ordinary interface content.

### 6.5 Multilingual Layout

Do not assume equivalent text length across languages.

- Avoid fixed-width text containers that truncate translated content.
- Allow controls to grow horizontally or vertically where appropriate.
- Preserve meaningful Japanese and Chinese line-breaking behavior.
- Avoid excessive letter spacing for CJK content.
- Do not rely on uppercase transformations for information hierarchy.
- Avoid embedding translatable text inside image assets.
- Use localization resources rather than hardcoded user-facing strings.

## 7. Layout and Spatial System

### 7.1 Spacing

Use a 4px base spacing grid.

Approved spacing values:

`0, 4, 8, 12, 16, 20, 24, 32, 40, 48, 64, 80, 96`

Use 2px only for fine optical adjustments, icon alignment, or compact internal details.

Do not introduce arbitrary spacing values when an existing token is suitable.

Recommended spacing conventions:

- Related inline elements: 4–8px
- Form field groups: 12–16px
- Component internal padding: 12–16px
- Standard card padding: 16–24px
- Section separation: 24–32px
- Marketing section separation: 64–96px

### 7.2 Application Layout

The web application is **desktop-only**. Phones are served by the separate React Native (Expo) app, which covers native tasks such as receipt capture and review. Do not build mobile-browser layouts or mobile navigation for the web app.

Supported web viewport: 1024px wide and up. Below that, the layout may scroll horizontally rather than reflow into a mobile design.

The standard application shell should support:

- Persistent primary navigation
- Contextual page header
- Main content workspace
- Optional contextual side panel

Recommended dimensions:

- Expanded sidebar: 240px
- Collapsed sidebar: 64px (for narrower desktop windows)
- Application header: 56px
- Page padding: 24px (16px at the 1024px breakpoint)

Do not force financial tables into narrow marketing-style content containers.

Allow dense accounting workflows to use the available horizontal space.

### 7.3 Responsive Breakpoints

Use these breakpoint tokens unless the existing framework defines an established compatible system:

- Web app: 1024px (minimum supported), 1280px, 1536px
- Marketing site: 640px, 768px, 1024px, 1280px (the marketing site must work on phones)

Prefer fluid layouts over unnecessary device-specific layouts.

## 8. Shape, Borders, and Elevation

### 8.1 Border Radius

Use a restrained geometric shape language.

| Token | Value | Usage |
|---|---|---|
| radius.none | 0px | Tables, document layouts |
| radius.sm | 4px | Badges, compact elements |
| radius.md | 6px | Buttons, inputs, controls |
| radius.lg | 8px | Cards, panels, dialogs |
| radius.full | 9999px | Avatars, switches, circular indicators only |

Do not use oversized rounded containers or pill-shaped primary buttons.

### 8.2 Borders

- Standard border width: 1px.
- Default border color: #E3E7E3.
- Strong border color: #CDD5D0.
- Interactive control boundaries must satisfy applicable accessibility contrast requirements.
- Focus outline: 2px with a 2px offset where appropriate.

Use borders and tonal surface differences as the primary methods of separating content.

### 8.3 Elevation

Limit elevation to three levels.

| Token | Value | Usage |
|---|---|---|
| elevation.none | none | Standard surfaces and cards |
| elevation.low | 0 1px 2px rgba(15, 46, 43, 0.06) | Floating compact controls |
| elevation.high | 0 8px 24px rgba(15, 46, 43, 0.12) | Popovers and dialogs |

Do not apply shadows to every card.

Avoid excessive depth, neumorphism, glassmorphism, and floating-card aesthetics.

## 9. Component Design

### 9.1 Buttons

Standard control heights:

- Compact: 32px
- Default: 36px
- Large: 44px

Use a 6px border radius.

Primary buttons:

- Ink Green background
- White foreground
- Clear hover, active, focus, disabled, and loading states

Secondary buttons:

- Neutral or transparent background
- Ink Green or high-contrast neutral foreground
- Subtle accessible border

Destructive buttons:

- Accessible error semantic colors
- Explicit destructive labels
- Confirmation when the action is irreversible or financially consequential

Do not use decorative gradients or unnecessary button shadows.

Maintain at least 24 × 24 CSS pixels for applicable pointer targets under WCAG 2.2 AA, subject to its defined exceptions.

Use 44 × 44px touch targets in the mobile app and on the marketing site's small-screen layouts.

### 9.2 Forms

- Default input height: 36px.
- Large input height: 44px.
- Border radius: 6px.
- Place persistent labels above fields.
- Do not use placeholder text as a replacement for labels.
- Provide inline validation and actionable error messages.
- Distinguish required, optional, invalid, disabled, and read-only states.
- Maintain predictable keyboard navigation.
- Preserve user-entered values during validation errors.

### 9.3 Cards and Panels

- Default border radius: 8px.
- Default padding: 16px.
- Use 24px padding for larger informational panels.
- Use 1px neutral borders.
- Use no shadow by default.

Do not wrap every section of the application inside an independent card.

Use flat content regions when they create a clearer hierarchy.

### 9.4 Data Tables

Data tables are a first-class component of the accounting experience.

Recommended row heights:

- Compact: 32px
- Standard: 40px
- Comfortable: 48px
- Table header: 36px

Additional requirements:

- Use 12px horizontal cell padding.
- Use subtle horizontal row dividers.
- Avoid unnecessary vertical gridlines.
- Right-align monetary amounts and comparable numerical columns.
- Use tabular numerals.
- Keep text columns left-aligned.
- Provide visible sorting indicators.
- Support keyboard-accessible row selection.
- Support sticky headers for long tables where appropriate.
- Support horizontal scrolling when required.
- Preserve readability at high information density.
- Distinguish subtotal and total rows through weight, spacing, and borders.

Do not transform dense financial tables into collections of decorative cards.

On smaller screens, adapt the workflow without silently hiding essential accounting information.

### 9.5 Status Indicators

Use compact semantic badges with:

- 4px border radius
- 12px typography
- 500 font weight
- Semantic foreground and background colors
- Clear text labels

Do not use decorative accent colors to represent functional status.

### 9.6 Icons

Use a single consistent outline icon library.

If the existing codebase does not have an established icon library, use Lucide.

Standard icon sizes:

- 16px for compact controls
- 20px for standard navigation and actions
- 24px for prominent controls

Use consistent stroke widths and visual weight.

Avoid mixing outline, filled, illustrative, and emoji-based icons.

Do not use icons as the sole means of communicating ambiguous or financially important actions.

## 10. Data Visualization

Use data visualization to improve comprehension rather than add decoration.

### Categorical Palette

Use the following initial sequence:

1. Ink Green — #0F2E2B
2. Dusty Plum — #7A5165
3. Moss Sage — #6B8F7B
4. Information Blue — #315E7D
5. Neutral Gray — #66736C

Clay Coral is reserved for negative or adverse semantic values.

Do not use it as an arbitrary categorical series.

For financial comparisons:

- Preserve consistent series identities across charts and reporting periods.
- Distinguish revenue, expenses, profit, and losses through explicit labels.
- Do not assume expenses are inherently negative or undesirable.
- Use semantic colors only when the underlying financial meaning warrants them.
- Provide legends, direct labels, or patterns where color alone is insufficient.

Chart styling:

- Flat solid fills
- Restrained gridlines
- Readable axis labels
- Consistent numerical formatting
- Minimal animation
- No unnecessary gradients
- No three-dimensional charts

Validate adjacent-series distinguishability and provide accessible data alternatives where appropriate.

## 11. Graphic Language

Limit the supporting graphic language to three core elements.

### Modular Panels

Geometric vertical panels derived from the noren-inspired brand mark.

### Fold Geometry

A simplified curved or angled fold derived from the central panel.

### Intentional Negative Space

Structured spacing and empty areas that communicate clarity, openness, and balance.

Do not introduce additional decorative graphic systems.

### Marketing Applications

Supporting graphics may be used on:

- Landing pages
- Brand campaigns
- Product introductions
- Marketing illustrations

### Product Applications

Decorative brand graphics should be almost entirely absent from functional accounting workflows.

Use them selectively in:

- Empty states
- Onboarding
- Completion screens
- Product introduction experiences

Do not use decorative graphics in data tables, transaction editors, accounting forms, financial statements, or routine dashboard backgrounds.

Whitespace within the application should support usability rather than serve as decoration.

## 12. Light and Dark Mode

### 12.1 Release Scope

Light Mode is the default and currently supported production theme.

Dark Mode is an architectural requirement but is not required for the initial product release.

Do not expose a Dark Mode toggle until the dark theme has been fully implemented and validated.

### 12.2 Light Mode Tokens

| Semantic Token | Value |
|---|---|
| background.canvas | #FAFAF8 |
| background.surface | #FFFFFF |
| background.subtle | #F0F1EE |
| background.brand | #F5F2E9 |
| foreground.primary | #18231F |
| foreground.secondary | #4D5B53 |
| foreground.muted | #66736C |
| border.default | #E3E7E3 |
| border.strong | #CDD5D0 |
| action.primary | #0F2E2B |
| action.primary.foreground | #FFFFFF |
| action.primary.hover | #1C403B |
| action.primary.active | #0A211F |
| action.selected.background | #E4EDE7 |
| focus.ring | #0F2E2B |

The focus ring is drawn with a 2px offset so it stays visible on Ink Green controls. It is intentionally distinct from the Success semantic color.

### 12.3 Future Dark Mode Tokens

The following values establish a provisional dark theme foundation.

| Semantic Token | Value |
|---|---|
| background.canvas | #101915 |
| background.surface | #18231F |
| background.subtle | #25332D |
| background.brand | #0F2E2B |
| foreground.primary | #F0F1EE |
| foreground.secondary | #CDD5D0 |
| foreground.muted | #A7B3AC |
| border.default | #36423C |
| border.strong | #66736C |
| action.primary | #9CC5AE |
| action.primary.foreground | #0F2E2B |
| action.primary.hover | #B3D4C1 |
| action.primary.active | #86B39B |
| action.selected.background | #294238 |
| focus.ring | #9CC5AE |

Dark Mode requirements:

- Use semantic token mappings rather than inverted Light Mode colors.
- Preserve brand identity.
- Use reversed logo assets where appropriate.
- Recalculate semantic and chart colors for dark surfaces.
- Validate text, borders, focus states, and interactive elements.
- Do not rely exclusively on shadows for surface separation.

Use semantic tokens in components from the beginning, even when only Light Mode is available.

## 13. Motion and Interaction

Motion should communicate state changes and improve usability.

Standard duration tokens:

- Instant: 0ms
- Fast: 120ms
- Standard: 180ms
- Slow: 240ms

Use restrained ease-out transitions for entering elements and standard ease-in-out transitions for state changes.

Avoid:

- Bouncing animations
- Excessive spring effects
- Decorative parallax
- Continuous background animation
- Animated financial values that delay comprehension

Respect the user's reduced-motion preferences.

Animations must not interfere with keyboard navigation, financial data entry, or task completion.

## 14. Marketing Website vs. Product Application

The marketing website and accounting application must share the same brand foundations while maintaining different information densities.

### Marketing Website

Prioritize:

- Brand storytelling
- Clear value propositions
- Generous whitespace
- Strong typographic hierarchy
- Restrained brand graphics
- Product credibility
- Japanese-first messaging with full multilingual support

The marketing site is built with Astro in the private `freemon-apps` monorepo and must work on phones.

Suggested Japanese brand messaging:

- 会計に、余白を。
- 日々の記帳から、確定申告まで。

### Product Application

Prioritize:

- Task efficiency
- Financial accuracy
- Information density
- Predictable navigation
- Readable data tables
- Clear system feedback
- Progressive disclosure of complexity
- Accessible workflows

Do not apply marketing-page typography, decorative graphics, oversized spacing, or promotional visual treatments to functional application screens.

## 15. Financial Documents and Print

Invoices, financial reports, and exported documents should prioritize clarity, legibility, and professional presentation.

Requirements:

- White document background
- High-contrast typography
- Consistent monetary alignment
- Clearly distinguished totals and subtotals
- Minimal decorative elements
- Monochrome print compatibility
- Appropriate locale-specific formatting
- Reliable Japanese and Simplified Chinese font rendering

Use the brand mark sparingly.

Do not allow brand styling to interfere with required financial information or document layout.

## 16. Design Token Architecture

Implement a layered design token architecture.

### Layer 1 — Primitive Tokens

Raw design values:

- Brand colors
- Neutral colors
- Spacing scale
- Font families
- Font sizes
- Font weights
- Border radii
- Border widths
- Elevation
- Motion durations
- Breakpoints

### Layer 2 — Semantic Tokens

Meaning-based values:

- Backgrounds
- Surfaces
- Foregrounds
- Borders
- Primary actions
- Secondary actions
- Selected states
- Focus indicators
- Disabled states
- Success
- Warning
- Error
- Information
- Data visualization

### Layer 3 — Component Tokens

Component-specific mappings where necessary:

- Button
- Input
- Select
- Data table
- Navigation
- Dialog
- Card
- Badge
- Tooltip
- Popover
- Tabs

Components must consume semantic tokens or component tokens rather than directly referencing raw brand colors.

Do not hardcode HEX values, arbitrary spacing values, font stacks, or border radii inside individual components when equivalent tokens exist.

Keep theme mappings centralized.

### Token Source and Consumers

- The single token source lives in the open-source web app repository, in the format that matches its existing styling architecture.
- freemon-apps keeps a manual copy in packages/tokens; sync it by hand when tokens change.

## 17. Decision Priorities

When requirements conflict, prioritize:

1. Financial accuracy and functional correctness
2. Accessibility
3. Usability
4. Design system consistency
5. Brand expression
6. Decorative aesthetics

## 18. Visual Anti-Patterns

Explicitly avoid:

- Generic fintech gradients
- Generic AI sparkle icons
- Glassmorphism
- Neumorphism
- Excessive shadows
- Oversized rounded cards
- Pill-shaped primary buttons
- Arbitrary accent colors
- Decorative mixtures of Plum and Coral
- Excessive whitespace in accounting workflows
- Unnecessary card-based layouts
- Oversized dashboard typography
- Cartoon-style illustrations
- Stereotypical Japanese cultural imagery
- Inconsistent icon styles
- Hardcoded component styling
- Low-contrast text
- Color-only status communication
- Incorrect locale-specific CJK glyphs
- Financial values with inconsistent alignment

## 19. Acceptance Criteria

The implementation is acceptable when:

- The interface is recognizably NorenBooks rather than a generic SaaS template.
- The Contemporary Noren visual identity remains intact.
- Ink Green and neutral surfaces dominate the visual system.
- Plum and Coral follow their assigned responsibilities.
- Brand colors and semantic colors remain separate.
- Components consume centralized design tokens.
- Japanese, English, and Simplified Chinese render with appropriate typography.
- Financial values use tabular numerals and consistent alignment.
- Accounting tables remain readable at practical information densities.
- Components provide consistent interactive states.
- Accessibility requirements are validated.
- The web app works at 1024px and wider; the marketing site works on phones.
- Decorative graphics do not interfere with accounting tasks.
- Light Mode is complete and internally consistent.
- The architecture supports future Dark Mode without requiring component-level redesign.
- Existing business logic remains unchanged.
- Available automated checks pass.
