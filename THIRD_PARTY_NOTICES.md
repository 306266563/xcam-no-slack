# Third-party notices

## LiquidFrame

- Source: https://github.com/mouya-q/LiquidFrame
- License: Apache License 2.0
- Local use: the status-card icon selection, size, tint and bottom-end placement are adapted from `HomeStatusCard`; the separate page and dock backdrop structure follows `LiquidBackdropProvider` and `GlassBottomBar`.
- Changes: adapted for XCam's two-column overview and Compose Multiplatform WebAssembly UI.

## Miuix

- Source: https://github.com/compose-miuix-ui/miuix
- License: Apache License 2.0
- Local use: Compose Multiplatform controls, glass navigation and backdrop sampling components.

## Google Material Design Icons

- Sources:
  - https://github.com/google/material-design-icons/blob/master/src/action/check_circle_outline/materialicons/24px.svg
  - https://github.com/google/material-design-icons/blob/master/src/action/info/materialicons/24px.svg
- Copyright: Google LLC and Material Design Icons contributors
- License: Apache License 2.0
- Local use: the vector paths used by the HTML fallback, matching LiquidFrame's `Icons.Outlined.CheckCircle` and `Icons.Outlined.Info`.

The Apache License 2.0 text is in [third_party/licenses/Apache-2.0.txt](third_party/licenses/Apache-2.0.txt) and is included in the module package.

The LSPosed `ic_round_check_circle_24.xml` source was inspected, but its GPL-3.0-or-later license is incompatible with this MIT-licensed project. No LSPosed source file is copied.
