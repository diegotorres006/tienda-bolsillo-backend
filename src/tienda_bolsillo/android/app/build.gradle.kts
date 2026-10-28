import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma de release: lee las credenciales desde key.properties (fuera de
// git, ver android/.gitignore) en vez de firmar con la clave de debug. Si
// el archivo no existe (ej. otra máquina sin el keystore todavía), cae de
// vuelta a debug para no romper el build.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

android {
    namespace = "com.dk.tiendabolsillo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
      
        applicationId = "com.dk.tiendabolsillo"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

// El plugin agora_rtc_engine depende de "io.agora.rtc:full-sdk", que
// empaqueta TODAS las extensiones nativas del SDK (spatial audio, fondo
// virtual, detección facial, belleza, codec AV1, screen sharing, etc.) --
// ~35-40MB por ABI de .so que esta app nunca llama (solo se usa
// enableVideo() para la llamada 1 a 1, ver lib/service/call_service.dart).
// "full-rtc-basic" es el artefacto oficial de Agora para audio/video básico
// sin extensiones (ver https://docs.agora.io/en/video-calling/reference/downloads
// "App size optimization"). Se excluye full-sdk y full-screen-sharing
// (tampoco se usa) y se reemplaza por la variante básica, en la MISMA
// versión que el plugin ya fija para iris-rtc (4.5.2) para no romper la
// compatibilidad JNI entre ambos.
configurations.all {
    exclude(group = "io.agora.rtc", module = "full-sdk")
    exclude(group = "io.agora.rtc", module = "full-screen-sharing")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("io.agora.rtc:full-rtc-basic:4.5.2")
}