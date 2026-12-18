# Third-party notices

## LiquidFrame — HomeStatusCard source adaptation

- Source: https://github.com/mouya-q/LiquidFrame/blob/main/app/src/main/java/com/mouya/LiquidFrame/ConfigActivity.kt#L1575-L1598
- License: Apache License 2.0
- Local use: the overview status-card icon placement, tint, size and enabled/disabled icon selection are adapted from `HomeStatusCard`. The Compose implementation in `webui/src/commonMain/kotlin/App.kt` uses the same `Icons.Outlined.CheckCircle` / `Icons.Outlined.Info` API. The HTML fallback uses equivalent vector paths so both renderers share the same glyph and placement.
- Changes: adapted for the XCam card layout and Compose Multiplatform WebAssembly target.

## Google Material Design Icons — `check_circle_outline` and `info`

- Sources:
  - https://github.com/google/material-design-icons/blob/master/src/action/check_circle_outline/materialicons/24px.svg
  - https://github.com/google/material-design-icons/blob/master/src/action/info/materialicons/24px.svg
- Copyright: Google LLC and Material Design Icons contributors
- License: Apache License 2.0
- Local use: the vector paths used by the HTML fallback. They match the Material icon vectors exposed in LiquidFrame through `Icons.Outlined.CheckCircle` and `Icons.Outlined.Info`.

The Apache License 2.0 text is in [third_party/licenses/Apache-2.0.txt](third_party/licenses/Apache-2.0.txt) and is included in both module package builders.

The LSPosed `ic_round_check_circle_24.xml` source was inspected earlier, but it is GPL-3.0-or-later and is not copied into this MIT-licensed repository.
