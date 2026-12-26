plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Akhiran application id opsional untuk build release, supaya bisa dipasang berdampingan
// dengan aplikasi asli saat pengujian. Contoh:
//   flutter build apk --release -P tallyIdSuffix=.rel
// Lewat env ORG_GRADLE_PROJECT_tallyIdSuffix juga bisa. Di Windows, flutter meneruskan nama
// env dalam huruf besar semua, jadi nama versi huruf besarnya ikut dibaca. Tanpa itu akhiran
// diam-diam hilang dan APK uji memakai id aplikasi asli.
val tallyIdSuffix = providers.gradleProperty("tallyIdSuffix")
    .orElse(providers.gradleProperty("TALLYIDSUFFIX"))
    .orNull?.trim().orEmpty()

android {
    namespace = "com.example.tally"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Dibutuhkan flutter_local_notifications (java.time di Android lama)
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.tally"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "Tally"
    }

    buildTypes {
        debug {
            // Id terpisah: build debug tidak pernah menimpa aplikasi asli beserta datanya
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Tally Dev"
        }
        release {
            if (tallyIdSuffix.isNotEmpty()) {
                applicationIdSuffix = tallyIdSuffix
                manifestPlaceholders["appLabel"] = "Tally Tes"
            }
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// Flutter menambah 1000 sampai 4000 ke versionCode APK per ABI, sehingga APK universal dianggap
// lebih lama dan ditolak Android. Semua APK satu rilis memakai nomor yang sama.
android.applicationVariants.all {
    val code = versionCode
    outputs.all {
        (this as com.android.build.gradle.api.ApkVariantOutput).versionCodeOverride = code
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

val copyReleaseApkTask = tasks.register("copyReleaseApk") {
    // APK uji (id berakhiran) jangan sampai tersalin sebagai Tally.apk
    onlyIf { tallyIdSuffix.isEmpty() }
    doLast {
        val outputDir = File(layout.buildDirectory.asFile.get(), "outputs/flutter-apk")
        val arm64 = File(outputDir, "app-arm64-v8a-release.apk")
        val universal = File(outputDir, "app-release.apk")
        val releaseDir = File(rootDir.parentFile, "release")
        releaseDir.mkdirs()

        val sourceApk = if (arm64.exists()) arm64 else if (universal.exists()) universal else null
        if (sourceApk != null) {
            sourceApk.copyTo(File(outputDir, "Tally.apk"), overwrite = true)
            sourceApk.copyTo(File(releaseDir, "Tally.apk"), overwrite = true)
            sourceApk.copyTo(File(releaseDir, "Tally-v${flutter.versionName}.apk"), overwrite = true)
        }
    }
}

tasks.matching { it.name.startsWith("assemble") && it.name.endsWith("Release") }.configureEach {
    finalizedBy(copyReleaseApkTask)
}

