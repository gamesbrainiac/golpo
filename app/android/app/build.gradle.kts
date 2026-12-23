import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The Flutter tool passes --dart-define values as a comma-separated list of
// base64 "NAME=value" entries in the `dart-defines` property.
val dartDefines: Map<String, String> = run {
    val out = HashMap<String, String>()
    val raw = project.findProperty("dart-defines") as String? ?: ""
    for (entry in raw.split(",")) {
        if (entry.isEmpty()) continue
        val decoded: String = try {
            String(Base64.getDecoder().decode(entry), Charsets.UTF_8)
        } catch (e: IllegalArgumentException) {
            continue
        }
        val eq: Int = decoded.indexOf('=')
        if (eq > 0) out[decoded.substring(0, eq)] = decoded.substring(eq + 1)
    }
    out
}
val golpoCallbackScheme: String =
    if (dartDefines["GOLPO_STORE_SAFE"] == "true") "golpo-plugin" else "golpo-open-plugin"

android {
    namespace = "me.nafiulis.golpo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (sleep timer notifications, PLY-409)
        // needs core library desugaring, as its README documents.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "me.nafiulis.golpo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Plugin sign-in callback scheme (PLG-408): the store flavour's when
        // the build passes GOLPO_STORE_SAFE=true, else the open flavour's,
        // exactly like SignInFlavour.current in Dart.
        manifestPlaceholders["golpoCallbackScheme"] = golpoCallbackScheme
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Required by flutter_local_notifications (README "Gradle setup").
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Cast discovery (PLY-708). Pinned exactly; 22.3.1 was published
    // 2026-04-07 (23.0.0, 2026-10-19, needs compileSdk 37, which Flutter's
    // default does not reach yet). Only CastChannel.kt and CastOptionsProvider (same file) use
    // it, so the open flavour can scope this line to `storeImplementation`
    // and ship a stub CastChannel (add-open-distribution task 2.11).
    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")
    // Background downloads (SRD-316, design D13): WorkManager runs each file
    // as work in a dataSync foreground service. Pinned exactly; 2.11.2 needs
    // compileSdk 35 or later (we compile against 36). It brings
    // kotlinx-coroutines-android 1.9.0 (CoroutineWorker) and merges
    // WAKE_LOCK, ACCESS_NETWORK_STATE, RECEIVE_BOOT_COMPLETED and
    // FOREGROUND_SERVICE into the manifest.
    implementation("androidx.work:work-runtime-ktx:2.11.2")
    // JVM unit tests of the native transfer rules (test classpath only;
    // never in the APK): `cd app/android && ./gradlew :app:testDebugUnitTest`.
    testImplementation("junit:junit:4.13.2")
}

// The Kotlin unit tests read the same security vectors as the Dart tests.
android.sourceSets.getByName("test").resources.srcDir("../../test/platform/downloads/fixtures")

flutter {
    source = "../.."
}
