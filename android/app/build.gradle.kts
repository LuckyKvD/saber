import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
} else {
    throw GradleException(
        "android/key.properties fehlt. Feder wird nur mit eigenem Signing-Key gebaut " +
            "(siehe FEDER-DOKU.md, Abschnitt Signing). Es gibt bewusst keinen Fallback-Key."
    )
}

android {
    namespace = "com.adilhanney.saber"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications: Java-8-Zeit-APIs auch auf älteren Android-Versionen
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // https://flutter.dev/to/review-gradle-config
        applicationId = "de.luckykvd.feder"
        // If you change this minSdk, also update patches/pre/remove_proprietary_dependencies.sh.
        minSdk = 26
        multiDexEnabled = true
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Feder: Offline-Spracherkennung (whisper.cpp) wird nur für arm64 gebaut.
        externalNativeBuild {
            cmake {
                abiFilters += listOf("arm64-v8a")
                arguments += listOf("-DCMAKE_BUILD_TYPE=Release", "-DANDROID_STL=c++_static")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
        debug {
            signingConfig = signingConfigs.getByName("release")
        }
    }

    packaging {
        jniLibs.pickFirsts.add("lib/*/libc++_shared.so")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("org.jetbrains.kotlin:kotlin-stdlib-jdk7:2.2.10")
    implementation("com.google.android.material:material:1.14.0")
    // Feder: schnelles, geprüftes Argon2id (Java) für die Passwort-Ableitung
    implementation("org.bouncycastle:bcprov-jdk18on:1.87")
    // Feder: Handschrift-Erkennung auf dem Gerät (Aufgaben aus Notizen)
    implementation("com.google.mlkit:digital-ink-recognition:19.0.0")
    // Feder: Übersetzen auf dem Gerät (Sprachpakete werden einmalig geladen) und Spracherkennung
    implementation("com.google.mlkit:translate:17.0.3")
    implementation("com.google.mlkit:language-id:17.0.6")
    // Feder: Widget-Haken beauftragt das Erledigen im Hintergrund (gleiche Bibliothek wie das Workmanager-Plugin)
    implementation("androidx.work:work-runtime:2.10.0")
    // Feder-Archiv: Fingerabdruck mit Schlüsselspeicher (Apache 2.0)
    implementation("androidx.biometric:biometric:1.1.0")
    // Feder: Schritte-Widget liest die Tagesschritte aus Health Connect (nur lesen, nur auf diesem Gerät)
    implementation("androidx.health.connect:connect-client:1.1.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    // Feder: Video auf dem zweiten Bildschirm (dieselbe Fassung wie im video_player-Plugin, Apache 2.0)
    implementation("androidx.media3:media3-exoplayer:1.11.2")
    implementation("androidx.media3:media3-exoplayer-hls:1.11.2")
    implementation("androidx.media3:media3-exoplayer-dash:1.11.2")
}

val abiCodes = mapOf("armeabi-v7a" to 1, "arm64-v8a" to 2, "x86_64" to 3)
android.applicationVariants.configureEach {
    val variant = this
    variant.outputs.forEach { output ->
        val abiVersionCode = abiCodes[output.filters.find { it.filterType == "ABI" }?.identifier]
        if (abiVersionCode != null) {
            (output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 10 + abiVersionCode
        }
    }
}
