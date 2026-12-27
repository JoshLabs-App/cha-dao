import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

val releaseProps = File(System.getProperty("user.home"), ".config/android/chadao-release.properties")

android {
    namespace = "app.joshlabs.chadao"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.joshlabs.chadao"
        minSdk = 26
        targetSdk = 36
        versionCode = 23
        versionName = "V72 · 12-04 16:22"
    }
    // 正式签名：钥匙在 ~/.config/android/chadao-release.properties（不进仓库，见 CLAUDE.md 8.4c）
    signingConfigs {
        if (releaseProps.exists()) create("release") {
            val p = Properties()
            FileInputStream(releaseProps).use { p.load(it) }
            storeFile = file(p.getProperty("storeFile"))
            storePassword = p.getProperty("storePassword")
            keyAlias = p.getProperty("keyAlias")
            keyPassword = p.getProperty("keyPassword")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true; buildConfig = true }

    // 两种包（Josh 2026-09-23）。**代码完全一样，差别只在 assets 里装了多少东西**：
    // - full   完整包：67 卷正文 + 1189 课全打进去，装上就能用，约 20M
    // - online 连线包：只带《使用指南》样例，正文和课程在「我的 → 内容库」下载，约 5M
    // 读内容的优先级永远是「下载的 > 打进去的」（见 Content.kt），所以完整包也能用内容库更新内容。
    flavorDimensions += "content"
    productFlavors {
        create("full") {
            dimension = "content"
            buildConfigField("String", "PACK_KIND", "\"full\"")
        }
        create("online") {
            dimension = "content"
            buildConfigField("String", "PACK_KIND", "\"online\"")
        }
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("com.google.zxing:core:3.4.1")
    testImplementation("junit:junit:4.13.2")
}

// 云端形状往返测试：scripts/test-cloud-shape.sh 传样本路径进来（OPEN-ITEMS #46）
tasks.withType<Test>().configureEach {
    listOf("chadao.iosSample", "chadao.androidOut").forEach { k ->
        (project.findProperty(k) as String?)?.let { systemProperty(k, it) }
    }
    outputs.upToDateWhen { false }
}
