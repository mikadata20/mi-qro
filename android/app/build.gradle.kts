import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.ngabar.app"
    compileSdk = flutter.compileSdkVersion
    val localProps = Properties().apply {
        val localFile = rootProject.file("local.properties")
        if (localFile.exists()) load(FileInputStream(localFile))
    }
    val sdkDirProp = localProps.getProperty("sdk.dir")
    val ndk30Dir = if (sdkDirProp != null) file("$sdkDirProp/ndk/30.0.14904198") else null
    ndkVersion = if (ndk30Dir != null && ndk30Dir.exists()) "30.0.14904198" else flutter.ndkVersion

    val keystoreProperties = Properties()
    val keystorePropertiesFile = rootProject.file("key.properties")
    val hasKeyProperties = keystorePropertiesFile.exists()

    if (hasKeyProperties) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    defaultConfig {
        applicationId = "com.ngabar.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildFeatures {
        resValues = true
    }

    flavorDimensions += "app"

    productFlavors {
        // Default Super-App flavor (all features; preserves existing com.ngabar.app)
        create("full") {
            dimension = "app"
            applicationId = "com.ngabar.app"
            resValue("string", "app_name", "Mi-Qro")
        }

        // 1. Mi-Qro: Al-Qur'an Mushaf & Terjemah, Murottal, Iqro 1-6, Ngaji Bareng, TV Mode
        create("miqro") {
            dimension = "app"
            applicationId = "com.ngabar.app"
            resValue("string", "app_name", "Mi-Qro")
        }

        // 2. Mi-Hafiz: Studio Hafalan AI 3 Langkah + Mode Pro (Ziyadah, Murojaah, Kitabah, Tasmi', SRS)
        create("mihafiz") {
            dimension = "app"
            applicationId = "com.ngabar.hafiz"
            resValue("string", "app_name", "Mi-Hafiz")
        }

        // 3. Mi-Pray: Prayer Mode / Mode Imam, Sajadah Smart (Kiblat + Sujud + Tasbih), Panduan Sholat 5 Waktu
        create("mipray") {
            dimension = "app"
            applicationId = "com.ngabar.pray"
            resValue("string", "app_name", "Mi-Pray")
        }

        // 4. Mi-Studio: Video Murottal Studio 9:16, Practice Studio (Pitch/Maqam DAW), Tajwid Academy
        create("mistudio") {
            dimension = "app"
            applicationId = "com.ngabar.studio"
            resValue("string", "app_name", "Mi-Studio")
        }
    }

    signingConfigs {
        create("release") {
            if (hasKeyProperties) {
                val storePass = keystoreProperties.getProperty("storePassword")
                val keyPass = keystoreProperties.getProperty("keyPassword")
                val alias = keystoreProperties.getProperty("keyAlias")
                val storePath = keystoreProperties.getProperty("storeFile")

                if (storePass != null && keyPass != null && alias != null && storePath != null) {
                    keyAlias = alias
                    keyPassword = keyPass
                    storeFile = file(storePath)
                    storePassword = storePass
                }
            }
        }
    }

    buildTypes {
        getByName("release") {
            // Only apply release signing configuration if the key properties actually exist
            if (hasKeyProperties && 
                keystoreProperties.containsKey("storePassword") && 
                keystoreProperties.containsKey("keyPassword") && 
                keystoreProperties.containsKey("keyAlias") && 
                keystoreProperties.containsKey("storeFile")) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                println("WARNING: key.properties or signing keys missing. Falling back to debug signingConfig so APK is installable.")
                signingConfig = signingConfigs.getByName("debug")
            }
            
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
        }
    }

    packaging {
        jniLibs {
            pickFirsts.add("**/libonnxruntime.so")
            pickFirsts.add("**/libc++_shared.so")
            useLegacyPackaging = true
        }
    }

    androidResources {
        noCompress += listOf("onnx", "txt", "json", "npy")
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.10.1")
}
