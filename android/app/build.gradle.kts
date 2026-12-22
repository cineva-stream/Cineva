import java.util.Properties
import java.util.Base64
import java.io.FileInputStream
import java.io.File

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val localPropertiesFile = rootProject.file("local.properties")
val localProperties = Properties()
if (localPropertiesFile.exists()) {
    localProperties.load(FileInputStream(localPropertiesFile))
}

val dotEnvFile = File(rootProject.projectDir.parentFile, ".env")
val dotEnvProperties = Properties()
if (dotEnvFile.exists()) {
    FileInputStream(dotEnvFile).use { dotEnvProperties.load(it) }
}

// Automatically inject API & Scraper credentials from key.properties / local.properties / .env
// into Flutter's `dart-defines` (Base64-encoded KEY=VALUE pairs).
run {
    val secretKeys = listOf(
        "TMDB_API_KEY",
        "TMDB_ACCESS_TOKEN",
        "OPENSUBTITLES_API_KEY",
        "CINEVA_SCRAPER_API_URL",
        "CINEVA_SCRAPER_FALLBACK_URL",
        "SUPABASE_URL",
        "SUPABASE_PUBLISHABLE_KEY",
        "SUPABASE_ANON_KEY"
    )
    val existingDefines = (project.findProperty("dart-defines") as? String)
        ?.split(",")
        ?.filter { it.isNotBlank() }
        ?.toMutableList()
        ?: mutableListOf()

    val existingDecodedKeys = existingDefines.mapNotNull { encoded ->
        try {
            val decoded = String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
            decoded.substringBefore("=", "")
        } catch (_: Exception) {
            null
        }
    }.toSet()

    for (key in secretKeys) {
        if (existingDecodedKeys.contains(key)) continue
        val rawValue = (
            keystoreProperties.getProperty(key)
                ?: localProperties.getProperty(key)
                ?: dotEnvProperties.getProperty(key)
                ?: System.getenv(key)
            )?.trim()?.removeSurrounding("\"")?.removeSurrounding("'")

        if (!rawValue.isNullOrEmpty()) {
            val encoded = Base64.getEncoder()
                .encodeToString("$key=$rawValue".toByteArray(Charsets.UTF_8))
            existingDefines.add(encoded)
        }
    }

    if (existingDefines.isNotEmpty()) {
        val mergedDefines = existingDefines.joinToString(",")
        project.extensions.extraProperties.set("dart-defines", mergedDefines)
        rootProject.extensions.extraProperties.set("dart-defines", mergedDefines)
    }
}

android {
    namespace = "com.cinevagroup.cinevastream"
    compileSdk = maxOf(flutter.compileSdkVersion, 35)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.cinevagroup.cinevastream"
        minSdk = flutter.minSdkVersion
        targetSdk = maxOf(flutter.targetSdkVersion, 35)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        create("release") {
            val keyAliasVal = keystoreProperties.getProperty("keyAlias")
            val keyPasswordVal = keystoreProperties.getProperty("keyPassword")
            val storeFileVal = keystoreProperties.getProperty("storeFile")
            val storePasswordVal = keystoreProperties.getProperty("storePassword")

            if (storeFileVal != null && keyAliasVal != null && storePasswordVal != null && keyPasswordVal != null) {
                val resolvedStoreFile = if (File(storeFileVal).isAbsolute) {
                    File(storeFileVal)
                } else {
                    val inApp = file(storeFileVal)
                    if (inApp.exists()) inApp else rootProject.file(storeFileVal)
                }
                storeFile = resolvedStoreFile
                storePassword = storePasswordVal
                keyAlias = keyAliasVal
                keyPassword = keyPasswordVal
            }
        }
    }

    buildTypes {
        release {
            val releaseSigning = signingConfigs.findByName("release")
            if (releaseSigning?.storeFile?.exists() == true) {
                signingConfig = releaseSigning
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

// Automatically generate Cineva_v{version}-{abi}.apk and Cineva_v{version}.apk after release assemble
afterEvaluate {
    tasks.findByName("assembleRelease")?.doLast {
        var version = flutter.versionName ?: android.defaultConfig.versionName
        if (version.isNullOrEmpty()) {
            val pubspecFile = File(rootDir.parentFile, "pubspec.yaml")
            if (pubspecFile.exists()) {
                val match = Regex("""version:\s*([0-9]+\.[0-9]+\.[0-9]+)""").find(pubspecFile.readText())
                if (match != null) {
                    version = match.groupValues[1]
                }
            }
        }
        val finalVersion = version ?: "1.1.2"
        val flutterApkDir = File(rootDir.parentFile, "build/app/outputs/flutter-apk")
        val gradleApkDir = File(layout.buildDirectory.get().asFile, "outputs/apk/release")

        flutterApkDir.mkdirs()

        // Mapping of source Gradle APK names to customized Cineva release filenames.
        // Android TV build is mapped to universal app-release.apk (multi-ABI) ensuring 100% compatibility
        // across modern 64-bit (arm64-v8a) and 32-bit (armeabi-v7a) Android TV / Google TV hardware.
        val apkMapping = mapOf(
            "app-arm64-v8a-release.apk" to listOf("Cineva_v${finalVersion}-arm64-v8a.apk"),
            "app-armeabi-v7a-release.apk" to listOf("Cineva_v${finalVersion}-armeabi-v7a.apk"),
            "app-x86_64-release.apk" to listOf("Cineva_v${finalVersion}-x86_64.apk"),
            "app-release.apk" to listOf(
                "Cineva_v${finalVersion}.apk",
                "Cineva_v${finalVersion}-android-tv.apk"
            )
        )

        val activeCustomNames = apkMapping.values.flatten().toSet()

        // Clean up previous older version Cineva_v*.apk files so directory stays tidy
        flutterApkDir.listFiles()?.filter { it.name.startsWith("Cineva_v") && it.name.endsWith(".apk") }?.forEach { oldFile ->
            if (!activeCustomNames.contains(oldFile.name)) {
                oldFile.delete()
            }
        }

        println("\n=======================================================")
        println(" [Cineva Release] Output APK Artifacts Generated:")

        var generatedCount = 0
        apkMapping.forEach { (sourceName, targetNames) ->
            val sourceApk = listOf(
                File(gradleApkDir, sourceName),
                File(flutterApkDir, sourceName)
            ).firstOrNull { it.exists() }

            if (sourceApk != null) {
                targetNames.forEach { targetName ->
                    val destInFlutter = File(flutterApkDir, targetName)
                    val destInGradle = File(gradleApkDir, targetName)
                    sourceApk.copyTo(destInFlutter, overwrite = true)
                    sourceApk.copyTo(destInGradle, overwrite = true)
                    println(" -> ${destInFlutter.name} (${destInFlutter.length() / (1024 * 1024)} MB)")
                    generatedCount++
                }
            }
        }

        if (generatedCount == 0) {
            println(" (No release APKs found to rename in ${gradleApkDir.name})")
        }

        // Fallback: If Cineva_v{ver}-android-tv.apk was not generated (e.g. split-per-abi without app-release.apk),
        // fallback to arm64-v8a or armeabi-v7a
        val tvArtifact = File(flutterApkDir, "Cineva_v${finalVersion}-android-tv.apk")
        if (!tvArtifact.exists()) {
            val fallbackSource = listOf(
                File(gradleApkDir, "app-arm64-v8a-release.apk"),
                File(flutterApkDir, "app-arm64-v8a-release.apk"),
                File(gradleApkDir, "app-armeabi-v7a-release.apk"),
                File(flutterApkDir, "app-armeabi-v7a-release.apk")
            ).firstOrNull { it.exists() }
            if (fallbackSource != null) {
                fallbackSource.copyTo(tvArtifact, overwrite = true)
                val tvGradle = File(gradleApkDir, "Cineva_v${finalVersion}-android-tv.apk")
                fallbackSource.copyTo(tvGradle, overwrite = true)
                println(" -> ${tvArtifact.name} [fallback] (${tvArtifact.length() / (1024 * 1024)} MB)")
            }
        }

        println(" Target Output: ${flutterApkDir.absolutePath}")
        println("=======================================================\n")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
    val media3Version = "1.8.0"
    implementation("androidx.media3:media3-common:$media3Version")
    implementation("androidx.media3:media3-transformer:$media3Version")
    implementation("androidx.media3:media3-muxer:$media3Version")
    implementation("androidx.media3:media3-extractor:$media3Version")
    implementation("androidx.media:media:1.7.0")
    implementation("androidx.work:work-runtime-ktx:2.9.0")
}
