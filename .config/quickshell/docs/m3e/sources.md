# Sources

Part of `docs/m3e/` (index: `README.md`). Older web sources; new citations name a file in
`~/Projects/m3-source/` instead.

## Sources

- m3.material.io/styles/shape/overview-principles (text via search snippets, 2026-11-07)
- github.com/material-components/material-components-android `docs/theming/Motion.md`,
  `docs/components/ButtonGroup.md`, `docs/components/LoadingIndicator.md`
- github.com/yschimke/m3-catalog PR #543 (a rule set distilled from m3.material.io and the Android quality guidelines)
- m3.material.io/foundations/interaction/states/state-layers (search snippets, 2026-11-07)
- Expressive list states: m3.material.io Lists quoted in floor/material PR #38, minop1205/m3-expressive-react #224,
  jethac/slint PR #44 (2026-11-07); `material-components-android/docs/components/Card.md`, `Carousel.md`
- `material-components-android/docs/components/Carousel.md`, `DatePicker.md` (raw GitHub, 2026-11-08)
- Focus ring: material-web `tokens/_md-comp-focus-ring.scss`, `docs/components/focus-ring.md` (2026-11-08)
- Corner tokens: material-web `md-sys-shape` tokens, which `Motion.qml` already matches
- `material-components-android/docs/components/NavigationRail.md`, `NavigationDrawer.md`, `SideSheet.md`, `Snackbar.md`, `Tabs.md`;
  m3.material.io/components/search/specs and side-sheets/specs (snippets); support.apple.com/en-us/102650;
  macstories.net macOS 26 Tahoe review (2026-11-09)
- Floating toolbar: `material-components-android/docs/components/FloatingToolbar.md`; pub.dev/packages/m3_floating_toolbar;
  github.com/floor/mtrl PR #310. Panes: m3.material.io/styles/spacing (2026-11-09)
- Layout grammar (2026-11-21): androidx-main `compose/material3/.../FloatingToolbar.kt`, `IconButtonDefaults.kt`,
  `ButtonGroup.kt`, `Tooltip.kt`, `tokens/{FloatingToolbar,DockedToolbar,FabBaseline,FabMedium,FabLarge,FabSmall,
  FabPrimaryContainer,AppBar,AppBarSmall,PlainTooltip,XSmall…XLargeIconButton}Tokens.kt`, `samples/FloatingToolbarSamples.kt`,
  `ButtonGroupSamples.kt` (raw GitHub); 9to5google.com/2025/05/18/material-3-expressive-toolbars
- Type scale: android.googlesource.com androidx-main `compose/material3/.../tokens/TypeScaleTokens.kt` (2026-11-09)
- Component type roles: same tokens dir, `AssistChipTokens`, `FilterChipTokens`, `BadgeTokens`, `NavigationBarTokens`,
  `NavigationRail*ItemTokens`, `PrimaryNavigationTabTokens`, `AppBarSmallTokens` (2026-11-09)
- Emphasized type: m3.material.io/blog/building-with-m3-expressive ("Guide attention with typography") (2026-11-09)
- Tags: github.com/KDE/kfilemetadata `src/usermetadata.cpp`; github.com/material-foundation/material-color-utilities
  `typescript/blend/blend.ts`; matugen wiki Configuration (custom_colors) (2026-11-10)
- [Antigravity] M3 Expressive & Google/Android TV 10-foot UI (2026-11-15): `m3.material.io` (Shape, Motion Physics
  System `Expressive`/`Standard` spatial & effects springs, Typography, Color, `ButtonGroup`, `SplitButton`,
  `LoadingIndicator`); `developer.android.com/design/ui/tv` & `developer.android.com/training/tv/start/layouts`
  (10-foot UI, 16:9 landscape, 960×540 baseline & 5% overscan safe area, `Roboto` / Distance typography, `16:9`/`2:3`/`1:1`
  cards, `ImmersiveList`, `Carousel`, `TabRow`, `NavigationDrawer`, `androidx.tv.material3` focus scale & scrims)
