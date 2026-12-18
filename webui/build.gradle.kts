plugins {
    id("org.jetbrains.kotlin.multiplatform") version "2.5.0"
    id("org.jetbrains.compose") version "1.13.0"
    id("org.jetbrains.kotlin.plugin.compose") version "2.5.0"
}

kotlin {
    wasmJs {
        outputModuleName = "xcamWebUI"
        browser {
            commonWebpackConfig {
                outputFileName = "xcam-webui.js"
            }
        }
        binaries.executable()
    }

    sourceSets {
        commonMain.dependencies {
            implementation(compose.runtime)
            implementation(compose.foundation)
            implementation(compose.ui)
            implementation("org.jetbrains.compose.material:material:1.13.0")
            implementation("org.jetbrains.compose.material:material-icons-extended:1.7.3")
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
            implementation("top.yukonga.miuix.kmp:miuix-ui:0.9.5-rc06")
            implementation("top.yukonga.miuix.kmp:miuix-preference:0.9.5-rc06")
            implementation("top.yukonga.miuix.kmp:miuix-icons-symbol:0.9.5-rc06")
            implementation("top.yukonga.miuix.kmp:miuix-squircle:0.9.5-rc06")
            implementation("top.yukonga.miuix.kmp:miuix-glass:0.9.5-rc06")
        }
    }
}
