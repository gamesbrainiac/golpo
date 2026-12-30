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
    if (dartDefines["GOLPO_FLAVOUR"] == "store") "golpo-plugin" else "golpo-open-plugin"

// Development CA for DEBUG builds only (add-reference-plugins design D9
// point 1; task 4.19). The CA is generated per machine by
// tools/mock-store/pki/gen.sh and never committed, so it comes from the
// build's own GOLPO_DEV_CA_PEM define (the same PEM the Dart client trusts;
// `make build-android-dev` passes it with GOLPO_DEV_HOSTS=true). With both,
// the debug variant gets a generated raw resource golpo_dev_ca holding it
// and its manifest selects src/debug/res/xml/network_security_config.xml
// (`debug-overrides` trusting @raw/golpo_dev_ca). Otherwise golpo_dev_ca is
// an empty, unreferenced placeholder and the manifest selects
// network_security_config_no_dev_ca.xml, so a normal `make build-android-<flavour>`
// on a machine without a CA builds exactly as before. Release and profile
// variants get neither the resource nor any network security config: the
// generation is registered for the debug build type only, and only the
// debug manifest references a config.
// A define cannot carry line breaks, so the PEM arrives on one line; each
// certificate is re-wrapped at 64 columns (normalizeDevCaPem in
// golpo_plugin_host does the same) and anything else is dropped.
fun golpoNormalizePem(text: String): String = buildString {
    val block = Regex("-----BEGIN CERTIFICATE-----([A-Za-z0-9+/=\\s]+?)-----END CERTIFICATE-----")
    for (m in block.findAll(text)) {
        val body = m.groupValues[1].replace(Regex("\\s"), "")
        if (body.isEmpty()) continue
        append("-----BEGIN CERTIFICATE-----\n")
        body.chunked(64).forEach { append(it).append('\n') }
        append("-----END CERTIFICATE-----\n")
    }
}
val golpoDevCaPem: String? = dartDefines["GOLPO_DEV_CA_PEM"]
    ?.takeIf { dartDefines["GOLPO_DEV_HOSTS"] == "true" }
    ?.let(::golpoNormalizePem)
    ?.takeIf { it.isNotEmpty() }
if (dartDefines["GOLPO_DEV_HOSTS"] == "true" && golpoDevCaPem == null) {
    logger.warn("GOLPO_DEV_HOSTS is set without a GOLPO_DEV_CA_PEM certificate: the debug build trusts no development CA")
}

// The device-test copy (bootstrap-foundation task 7.21; docs/device-tests.md). `make e2e-android` is the
// only build that passes GOLPO_E2E=true, and that define selects what exists at all: with it, only the
// variants e2eDebug and e2eProfile are there (so it can never produce a store or open APK); without it, no
// e2e variant is (so no other build, and no release build ever, can produce the test copy). Flutter's profile
// build type starts from the debug one and stays debuggable, which `run-as` in tools/e2e-android needs.
val golpoE2e: Boolean = dartDefines["GOLPO_E2E"] == "true"

androidComponents {
    beforeVariants { variant ->
        val isE2e = variant.productFlavors.any { it.second == "e2e" }
        if (isE2e != golpoE2e || (isE2e && variant.buildType !in listOf("debug", "profile"))) variant.enable = false
    }
}

/** Writes the debug variant's raw resource golpo_dev_ca (see above). */
abstract class GolpoDevTrustTask : DefaultTask() {
    @get:Input
    abstract val pem: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun write() {
        val raw = outputDir.get().dir("raw").asFile
        raw.deleteRecursively()
        raw.mkdirs()
        File(raw, "golpo_dev_ca.pem").writeText(pem.get())
    }
}

androidComponents {
    onVariants(selector().withBuildType("debug")) { variant ->
        val task = tasks.register<GolpoDevTrustTask>("golpoDevTrust${variant.name.replaceFirstChar { it.uppercase() }}") {
            pem.set(golpoDevCaPem ?: "")
        }
        variant.sources.res?.addGeneratedSourceDirectory(task, GolpoDevTrustTask::outputDir)
    }
}

// The permission for the home network (add-book-summaries task 2.3). Android 17 wants it from an app that targets API 37
// or later, and wants it left out of the manifest of an app with a lower target. So it comes with the target by itself.
androidComponents {
    onVariants { variant ->
        if (variant.targetSdk.apiLevel >= 37) {
            variant.sources.manifests.addStaticManifestFile("src/localNetwork/AndroidManifest.xml")
        }
    }
}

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
        // the build passes GOLPO_FLAVOUR=store, else the open flavour's,
        // exactly like golpoFlavour.signIn in Dart (app/lib/flavour/flavour.dart).
        manifestPlaceholders["golpoCallbackScheme"] = golpoCallbackScheme
    }

    // Build flavours (add-open-distribution design D2, task 1.4). Every build names one:
    // `make build-android-store` / `make build-android-open` pass `--flavor` together with the
    // matching GOLPO_FLAVOUR define (tools/lib/flavour.sh); an unflavoured
    // `flutter build apk` now fails ("You must specify a --flavor option"). The store flavour keeps
    // the base id and the "Golpo" label of every earlier build; the open flavour installs beside it
    // as me.nafiulis.golpo.open ("Golpo Open"), with its own data. The build-type source sets
    // (src/debug, src/profile, src/release) apply to both flavours unchanged, so the development-host
    // code stays debug-only in both. src/open/ is the open flavour's own source set (its icon variant
    // arrives with task 1.6).
    flavorDimensions += "distribution"
    productFlavors {
        create("store") {
            dimension = "distribution"
            resValue("string", "app_name", "Golpo")
        }
        create("open") {
            dimension = "distribution"
            applicationIdSuffix = ".open"
            resValue("string", "app_name", "Golpo Open")
        }
        // Not an edition: the device-test copy, never a release and only with GOLPO_E2E (golpoE2e above). Its
        // own full id and label, and a callback scheme of its own, so while it is installed no sign-in
        // of a real Golpo can be answered by it. Everything else keyed on the id follows
        // ${applicationId} or the package name at run time.
        create("e2e") {
            dimension = "distribution"
            applicationId = "me.nafiulis.golpo.e2e"
            resValue("string", "app_name", "Golpo test")
            manifestPlaceholders["golpoCallbackScheme"] = "golpo-e2e-plugin"
        }
    }

    // A per-ABI APK holds the libraries of its own ABI only (add-open-distribution task 2.4). Some packages
    // (jni's libdartjni.so, datastore's libdatastore_shared_counter.so) ship their libraries for every ABI whatever
    // `--target-platform` says; in a per-ABI APK the other ABIs' copies are dead weight, and a device that prefers
    // another ABI would install the file and then fail to start it. Flutter hands the build its target platforms in
    // the `target-platform` property ("android-arm64", or "android-arm,android-arm64,android-x64" for the universal
    // APK and the app bundle): only a single platform strips the others, so the universal APK, the store archive and
    // the app bundle keep all three ABIs. tools/release/android-open-check.mjs refuses a per-ABI APK holding another ABI.
    val golpoAbiOfPlatform = mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
    val golpoTargetPlatforms = (project.findProperty("target-platform") as String? ?: "").split(",").map { it.trim() }.filter { it.isNotEmpty() }
    if (golpoTargetPlatforms.size == 1 && golpoTargetPlatforms[0] in golpoAbiOfPlatform) {
        val keep = golpoAbiOfPlatform.getValue(golpoTargetPlatforms[0])
        packaging {
            jniLibs {
                golpoAbiOfPlatform.values.filter { it != keep }.forEach { excludes += "/lib/$it/**" }
            }
        }
    }

    buildFeatures {
        // resValue (the flavour's app_name above) is off by default in this Android Gradle plugin.
        resValues = true
    }

    buildTypes {
        debug {
            // Which debug network security config the debug manifest names
            // (task 4.19; see golpoDevCaPem above).
            manifestPlaceholders["golpoNetworkSecurityConfig"] =
                if (golpoDevCaPem != null) "network_security_config" else "network_security_config_no_dev_ca"
        }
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
    // it. Both flavours keep it, as an optional dependency (add-open-distribution task 2.11):
    // CastAvailability asks Play services once before anything of the framework starts, and
    // tools/android/check-play-services.sh checks the built APK needs nothing of them.
    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")
    // Background downloads (SRD-316, design D13): WorkManager runs each title's
    // files as one work in a dataSync foreground service. Pinned exactly; 2.11.2 needs
    // compileSdk 35 or later (we compile against 36). It brings
    // kotlinx-coroutines-android 1.9.0 (CoroutineWorker) and merges
    // WAKE_LOCK, ACCESS_NETWORK_STATE, RECEIVE_BOOT_COMPLETED and
    // FOREGROUND_SERVICE into the manifest.
    implementation("androidx.work:work-runtime-ktx:2.11.2")
    // JVM unit tests of the native transfer rules (test classpath only;
    // never in the APK): `bash tools/android/unit-test.sh` (both flavours).
    testImplementation("junit:junit:4.13.2")
}

// The Kotlin unit tests read the same security vectors as the Dart tests.
android.sourceSets.getByName("test").resources.srcDir("../../test/platform/downloads/fixtures")

// The test copy is built with the store defines, so it uses the store edition's (empty) installer lookup;
// its assets are the test fixtures tools/e2e-android/fixtures.mjs collects into the build directory.
android.sourceSets.getByName("e2e") {
    kotlin.srcDir("src/store/kotlin")
    assets.srcDir(rootProject.file("../build/e2e/assets"))
}

flutter {
    source = "../.."
}

// The plugins a build holds (add-reference-plugins task 2.14; docs/first-party-key.md). Flutter packs the development bundle
// app/assets/plugins into every build. In a release build of any flavour, APK or app bundle, whoever starts it, the committed
// release bundle app/release_plugins takes its place. A build that is not of the open edition, in any mode, gets the list for
// store builds (app/store_plugins) and only the packages that it names, so no plugin that only the open edition has
// (complete-book-details D8). app/ios/release_plugins.sh does the same for the iPhone. Nothing in the source tree is changed.
// tools/build-check, tools/guardrails/no-dev-trust.mjs and tools/release/guard look at the finished file.
val golpoAppDir = rootProject.file("..")
tasks.withType<com.flutter.gradle.tasks.CopyFlutterAssetsTask>().configureEach {
    val release = name.endsWith("Release")
    val open = name.startsWith("copyFlutterAssetsOpen")
    if (open && !release) return@configureEach
    val source = golpoAppDir.resolve(if (release) "release_plugins" else "assets/plugins")
    val list = if (open) source.resolve("index.json") else golpoAppDir.resolve("store_plugins/${if (release) "release" else "development"}.json")
    inputs.dir(source)
    inputs.file(list)
    doLast {
        val target = (this as com.flutter.gradle.tasks.CopyFlutterAssetsTask).destinationDir.get().asFile.resolve("flutter_assets/assets/plugins")
        check(target.isDirectory) { "$target is not there: Flutter moved its assets, and the plugins have no place" }
        check(list.isFile) { "$list is missing: a build needs the list of its plugins" }
        val names = list.readText()
        target.deleteRecursively()
        target.mkdirs()
        list.copyTo(target.resolve("index.json"))
        source.listFiles { f -> f.extension == "golpo" && "\"${f.name}\"" in names }!!.forEach { it.copyTo(target.resolve(it.name)) }
    }
}
