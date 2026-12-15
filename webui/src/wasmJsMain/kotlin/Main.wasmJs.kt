@file:OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)

import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.InternalComposeApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalFontFamilyResolver
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.window.ComposeViewport
import top.yukonga.miuix.kmp.theme.MiuixTheme
import webfont.installOnDemandWebFonts
import webfont.withFontFamily

private const val MI_SANS_CSS_URL = "https://i02.appmifile.com/i18n/fonts/MiSans/vf/index.css"

@OptIn(InternalComposeApi::class)
fun main() {
    ComposeViewport(
        viewportContainerId = "composeApp",
        configure = { enableBrowserWindowInsets = true },
    ) {
        MiuixTheme {
            val resolver = LocalFontFamilyResolver.current
            val scope = rememberCoroutineScope()
            var miSansFamily by remember { mutableStateOf<FontFamily?>(null) }

            DisposableEffect(resolver, scope) {
                val fontManager = installOnDemandWebFonts(
                    cssUrl = MI_SANS_CSS_URL,
                    resolver = resolver,
                    scope = scope,
                    onLatinFamilyLoaded = { family -> miSansFamily = family },
                )
                onDispose { fontManager.close() }
            }

            val baseTextStyles = MiuixTheme.textStyles
            val textStyles = remember(miSansFamily, baseTextStyles) {
                miSansFamily?.let { baseTextStyles.withFontFamily(it) } ?: baseTextStyles
            }

            MiuixTheme(textStyles = textStyles) {
                XCamApp()
            }
        }
    }
}
