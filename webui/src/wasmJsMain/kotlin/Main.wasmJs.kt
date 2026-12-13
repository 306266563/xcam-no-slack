@file:OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)

import androidx.compose.ui.window.ComposeViewport
import top.yukonga.miuix.kmp.theme.MiuixTheme

fun main() {
    ComposeViewport(
        viewportContainerId = "composeApp",
        configure = { enableBrowserWindowInsets = true },
    ) {
        MiuixTheme {
            XCamApp()
        }
    }
}
