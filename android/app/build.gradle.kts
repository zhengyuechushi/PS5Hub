import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// 签名信息放 android/keystore.properties，不写死在脚本里。
// 文件不存在也能编译（只是出的是未签名包，装不上），方便别人拿代码直接跑。
val keyPropsFile = rootProject.file("keystore.properties")
val keyProps = Properties().apply {
    if (keyPropsFile.exists()) FileInputStream(keyPropsFile).use { load(it) }
}
val hasReleaseKey = keyPropsFile.exists() && !keyProps.getProperty("storeFile").isNullOrBlank()

android {
    namespace = "com.ps5hub.app"
    // Android 17 (API 37) 出来后把这两个数字改成 37 重新编译即可，
    // 代码里没有用到任何会被新版本移除的 API。
    compileSdk = 35

    defaultConfig {
        applicationId = "com.ps5hub.app"
        minSdk = 26
        targetSdk = 35
        versionCode = 22
        versionName = "1.0.21"
        // 纯 Kotlin 无 native 库，64 位设备上自动以 64 位进程运行
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (hasReleaseKey) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        buildConfig = false
    }
}

// web/index.html 是唯一真源，打包前自动同步到 assets，省得两边各改一份
val syncWeb = tasks.register<Copy>("syncWeb") {
    from(rootProject.file("../web/index.html"))
    into("src/main/assets")
}

tasks.named("preBuild") {
    dependsOn(syncWeb)
}
