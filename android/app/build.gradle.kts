import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import org.jetbrains.kotlin.konan.properties.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val agpMajorVersion = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION
    .substringBefore('.')
    .toInt()
val builtInKotlinProperty = providers.gradleProperty("android.builtInKotlin").orNull
val isBuiltInKotlinEnabled = agpMajorVersion >= 9 &&
        (builtInKotlinProperty == null || builtInKotlinProperty.toBoolean())
if (!isBuiltInKotlinEnabled) {
    apply(plugin = "org.jetbrains.kotlin.android")
}

android {
    namespace = "com.example.piliplus"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // This fork must not replace upstream PiliPlus or a private test install.
        applicationId = "io.github.pilipluscommunity.likemarks"
        minSdk = flutter.minSdkVersion
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packagingOptions.jniLibs.useLegacyPackaging = true

    val keyProperties = Properties().also {
        val properties = rootProject.file("key.properties")
        if (properties.exists()) {
            properties.inputStream().use(it::load)
        } else {
            // Allow a local secret store to supply a release identity without putting
            // plaintext credentials in the checkout or passing them on a command line.
            mapOf(
                "storeFile" to "PILI_RELEASE_STORE",
                "keyAlias" to "PILI_RELEASE_ALIAS",
                "storePassword" to "PILI_RELEASE_PASSWORD",
                "keyPassword" to "PILI_RELEASE_KEY_PASSWORD",
            ).forEach { (name, variable) ->
                providers.environmentVariable(variable).orNull?.let { value ->
                    it.setProperty(name, value)
                }
            }
        }
    }

    val config = keyProperties.getProperty("storeFile")?.let {
        require(file(it).name != "debug.keystore" &&
            !keyProperties.getProperty("keyAlias").equals("androiddebugkey", ignoreCase = true)) {
            "Choose a dedicated release key, not the Android debug key."
        }
        signingConfigs.create("release") {
            storeFile = file(it)
            storePassword = keyProperties.getProperty("storePassword")
            keyAlias = keyProperties.getProperty("keyAlias")
            keyPassword = keyProperties.getProperty("keyPassword")
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    buildTypes {
        release {
            signingConfig = config
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            applicationIdSuffix = ".debug"
        }
    }

    // Configure debug tooling without demanding a key; refuse to assemble an
    // unsigned or implicitly debug-signed release for distribution.
    if (config == null) {
        tasks.matching { it.name == "preReleaseBuild" }.configureEach {
            doFirst {
                throw GradleException("Android release signing missing: configure android/key.properties with your own release key.")
            }
        }
    }

    applicationVariants.all {
        val variant = this
        variant.outputs.forEach { output ->
            (output as ApkVariantOutputImpl).versionCodeOverride = flutter.versionCode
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
