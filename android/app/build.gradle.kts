
import java.io.FileInputStream
import java.io.StringReader
import java.security.KeyStore
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // Flutter Gradle Plugin must be applied after Android and Kotlin plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.app.tracker.expense_journal_budget"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.app.tracker.expense_journal_budget"
        minSdk = 24
        multiDexEnabled = true
        targetSdk = 36

        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Read Dart build-time definitions.
        val dartDefines = if (project.hasProperty("dart-defines")) {
            (project.property("dart-defines") as String)
                .split(",")
                .mapNotNull { entry ->
                    runCatching {
                        String(
                            Base64.getDecoder().decode(entry),
                            Charsets.UTF_8
                        )
                    }.getOrNull()
                }
                .mapNotNull { pair ->
                    val idx = pair.indexOf('=')
                    if (idx > 0) {
                        pair.substring(0, idx) to pair.substring(idx + 1)
                    } else {
                        null
                    }
                }
                .toMap()
        } else {
            emptyMap()
        }

        // AdMob configuration.
        val useTestAds =
            (dartDefines["USE_TEST_ADS"] ?: "true").toBoolean()

        val candidateAppId =
            (project.findProperty("ADMOB_APP_ID") as String?)
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?: dartDefines["ADMOB_APP_ID"]
                    ?.trim()
                    ?.takeIf { it.isNotEmpty() }

        val admobAppId =
            if (
                !useTestAds &&
                candidateAppId != null &&
                Regex("""^ca-app-pub-\d{16}~\d{10}$""")
                    .matches(candidateAppId)
            ) {
                candidateAppId
            } else {
                "ca-app-pub-3940256099942544~3347511713"
            }

        manifestPlaceholders["admobAppId"] = admobAppId
    }

    // Load release signing properties cleanly (UTF-8, stripping any optional BOM).
    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()

    if (keystorePropertiesFile.exists()) {
        val rawProps = keystorePropertiesFile.readText(Charsets.UTF_8)
            .removePrefix("\uFEFF")
        StringReader(rawProps).use { keystoreProperties.load(it) }
    }

    val releaseStorePath = keystoreProperties.getProperty("storeFile")?.trim()
    val releaseKeyAlias = keystoreProperties.getProperty("keyAlias")?.trim()
    val releaseStorePassword = keystoreProperties.getProperty("storePassword")
    val releaseKeyPassword = keystoreProperties.getProperty("keyPassword")
    val releaseKeystoreFile =
        if (!releaseStorePath.isNullOrBlank()) {
            rootProject.file(releaseStorePath)
        } else {
            null
        }
    val detectedKeystoreType =
        if (releaseKeystoreFile != null && releaseKeystoreFile.isFile) {
            val head = ByteArray(2)
            val readCount = FileInputStream(releaseKeystoreFile).use { it.read(head) }
            if (readCount == 2 &&
                head[0] == 0x30.toByte() &&
                head[1] == 0x82.toByte()
            ) {
                "pkcs12"
            } else {
                KeyStore.getDefaultType()
            }
        } else {
            KeyStore.getDefaultType()
        }

    // Configure release upload signing key when valid configuration is present.
    signingConfigs {
        create("release") {
            if (releaseKeystoreFile != null &&
                !releaseKeyAlias.isNullOrBlank() &&
                !releaseStorePassword.isNullOrEmpty() &&
                !releaseKeyPassword.isNullOrEmpty()
            ) {
                storeFile = releaseKeystoreFile
                storeType = detectedKeystoreType
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    // Debug and release build configurations.
    buildTypes {
        getByName("debug") {
            manifestPlaceholders["admobAppId"] =
                "ca-app-pub-3940256099942544~3347511713"
        }

        getByName("release") {
            signingConfig = signingConfigs.getByName("release")

            isMinifyEnabled = true
            isShrinkResources = true

            proguardFiles(
                getDefaultProguardFile(
                    "proguard-android-optimize.txt"
                ),
                "proguard-rules.pro"
            )
        }
    }

    gradle.taskGraph.whenReady {
        val runningReleaseTask = allTasks.any { task ->
            task.project == project && (
                task.name.contains("ReleaseBundle", ignoreCase = true) ||
                    task.name.contains("ReleaseApk", ignoreCase = true) ||
                    task.name == "assembleRelease" ||
                    task.name == "bundleRelease" ||
                    task.name == "signReleaseBundle" ||
                    task.name == "signReleaseApk" ||
                    task.name == "validateSigningRelease"
                )
        }
        if (runningReleaseTask) {
            require(keystorePropertiesFile.exists()) {
                "Missing android/key.properties required for release signing."
            }
            require(!releaseStorePassword.isNullOrEmpty()) {
                "Missing storePassword in android/key.properties."
            }
            require(!releaseKeyPassword.isNullOrEmpty()) {
                "Missing keyPassword in android/key.properties."
            }
            require(!releaseKeyAlias.isNullOrBlank()) {
                "Missing keyAlias in android/key.properties."
            }
            require(releaseKeystoreFile != null) {
                "Missing storeFile in android/key.properties."
            }
            require(releaseKeystoreFile.isFile) {
                "Upload keystore not found at: ${releaseKeystoreFile.absolutePath}"
            }

            logger.lifecycle(
                "Release signing preflight: properties=${keystorePropertiesFile.name}(present), " +
                    "storeFile=${releaseKeystoreFile.absolutePath}(exists=${releaseKeystoreFile.isFile}), " +
                    "type=$detectedKeystoreType, alias=$releaseKeyAlias, " +
                    "storePassword=SET, keyPassword=SET"
            )

            val ks = KeyStore.getInstance(detectedKeystoreType)
            try {
                FileInputStream(releaseKeystoreFile).use { fis ->
                    ks.load(fis, releaseStorePassword.toCharArray())
                }
            } catch (e: Exception) {
                throw GradleException(
                    "Release signing preflight failed: cannot open keystore " +
                        "${releaseKeystoreFile.absolutePath} (type=$detectedKeystoreType) using " +
                        "storePassword from android/key.properties (${e.message}).",
                    e
                )
            }
            require(ks.containsAlias(releaseKeyAlias) && ks.isKeyEntry(releaseKeyAlias)) {
                "Release signing preflight failed: private key alias '$releaseKeyAlias' not found in " +
                    releaseKeystoreFile.absolutePath
            }
            try {
                val entryKey = ks.getKey(releaseKeyAlias, releaseKeyPassword.toCharArray())
                require(entryKey != null) {
                    "Key entry '$releaseKeyAlias' returned null."
                }
            } catch (e: Exception) {
                throw GradleException(
                    "Release signing preflight failed: alias '$releaseKeyAlias' found, but " +
                        "keyPassword in android/key.properties could not recover the key (${e.message}).",
                    e
                )
            }
            logger.lifecycle("Release signing preflight: keystore & key entry '$releaseKeyAlias' verified.")
        }
    }
} // Correctly closes android block.

kotlin {
    compilerOptions {
        jvmTarget =
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring(
        "com.android.tools:desugar_jdk_libs:2.1.4"
    )
}
