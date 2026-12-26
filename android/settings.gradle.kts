pluginManagement {
    val flutterSdkPath = run {
        val properties = java.util.Properties()
        file("local.properties").inputStream().use { properties.load(it) }
        val flutterSdkPath = properties.getProperty("flutter.sdk")
        require(flutterSdkPath != null) { "flutter.sdk is not set in local.properties" }
        flutterSdkPath
    }
    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        maven {
            name = "GoogleMavenCentralMirror"
            url = java.net.URI("https://maven-central.storage-download.googleapis.com/maven2/")
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")

gradle.allprojects {
    val mirrorUri = java.net.URI("https://maven-central.storage-download.googleapis.com/maven2/")
    buildscript.repositories {
        if (findByName("Google") == null) {
            google()
        }
        if (findByName("GoogleMavenCentralMirror") == null) {
            maven {
                name = "GoogleMavenCentralMirror"
                url = mirrorUri
            }
        }
    }
}
