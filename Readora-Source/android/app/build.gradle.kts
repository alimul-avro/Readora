import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val isVerificationBuild =
    System.getenv("READORA_VERIFICATION")?.equals("true", ignoreCase = true) == true ||
        project.findProperty("readoraVerification")?.toString()?.equals("true", ignoreCase = true) == true

val signingProperties = Properties()
val signingPropertiesFile = rootProject.file("key.properties")
if (signingPropertiesFile.exists()) {
    signingPropertiesFile.inputStream().use { signingProperties.load(it) }
}

// Release builds must never silently fall back to the debug key unless
// explicitly building the standalone verification APK (com.readora.app.verification).
// This check turns the opaque AGP "Keystore file not set" failure into an actionable
// message, and only runs for production release build tasks.
val releaseSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val releaseSigningIssue: String? = when {
    isVerificationBuild -> null
    !signingPropertiesFile.exists() ->
        "android/key.properties is missing. Create it from android/key.properties.example and point storeFile at your upload keystore."
    else -> releaseSigningKeys
        .firstOrNull { signingProperties.getProperty(it).isNullOrBlank() }
        ?.let { "android/key.properties is missing the '$it' entry." }
            ?: signingProperties.getProperty("storeFile")
                ?.let { path -> if (file(path).exists()) null else "The keystore at '$path' (storeFile) does not exist." }
}

tasks.register("readoraCheckReleaseSigning") {
    description = "Fails clearly when release signing is not configured."
    doFirst {
        releaseSigningIssue?.let { throw GradleException("Release signing is not configured: $it") }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn("readoraCheckReleaseSigning")
}

android {
    namespace = "app.readora.readora"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (isVerificationBuild) "com.readora.app.verification" else "app.readora.readora"
        manifestPlaceholders["appLabel"] = if (isVerificationBuild) "Readora 2.0 Verification" else "Readora"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = signingProperties.getProperty("keyAlias")
            keyPassword = signingProperties.getProperty("keyPassword")
            storeFile = signingProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = signingProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = if (isVerificationBuild) {
                signingConfigs.getByName("debug")
            } else {
                signingConfigs.getByName("release")
            }
        }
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
