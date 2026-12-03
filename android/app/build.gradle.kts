plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigningValues = mapOf(
    "SOILDEX_ANDROID_KEYSTORE_PATH" to System.getenv("SOILDEX_ANDROID_KEYSTORE_PATH"),
    "SOILDEX_ANDROID_KEY_ALIAS" to System.getenv("SOILDEX_ANDROID_KEY_ALIAS"),
    "SOILDEX_ANDROID_KEYSTORE_PASSWORD" to
        System.getenv("SOILDEX_ANDROID_KEYSTORE_PASSWORD"),
    "SOILDEX_ANDROID_KEY_PASSWORD" to System.getenv("SOILDEX_ANDROID_KEY_PASSWORD"),
)

android {
    namespace = "com.example.soildex"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    signingConfigs {
        create("release") {
            storeFile = releaseSigningValues["SOILDEX_ANDROID_KEYSTORE_PATH"]
                ?.let { file(it) }
            keyAlias = releaseSigningValues["SOILDEX_ANDROID_KEY_ALIAS"]
            storePassword = releaseSigningValues["SOILDEX_ANDROID_KEYSTORE_PASSWORD"]
            keyPassword = releaseSigningValues["SOILDEX_ANDROID_KEY_PASSWORD"]
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.soildex"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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

gradle.taskGraph.whenReady {
    val releaseBuildRequested = allTasks.any { task ->
        task.name.contains("Release", ignoreCase = true)
    }
    val missingSigningValues = releaseSigningValues
        .filterValues { it.isNullOrBlank() }
        .keys
    val keystorePath = releaseSigningValues["SOILDEX_ANDROID_KEYSTORE_PATH"]
    if (releaseBuildRequested && missingSigningValues.isNotEmpty()) {
        throw GradleException(
            "Set ${missingSigningValues.joinToString()} to sign a release APK."
        )
    }
    if (releaseBuildRequested && keystorePath != null && !file(keystorePath).isFile) {
        throw GradleException("The configured Android keystore file was not found.")
    }
}
