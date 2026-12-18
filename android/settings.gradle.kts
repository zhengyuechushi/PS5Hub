// 依赖仓库。google() / mavenCentral() 在国内直连很慢（实测 repo1 只有几 KB/s），
// 所以先走阿里云镜像，取不到时再回落到官方源。镜像只做加速，不改任何依赖版本。
pluginManagement {
    repositories {
        google()
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        mavenCentral()
    }
}

rootProject.name = "PS5Hub"
include(":app")
