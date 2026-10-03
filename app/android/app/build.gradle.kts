plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ru.lampanew.lamp_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true // нужно для ota_update (обновление по воздуху)
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ru.lampanew.lamp_app"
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

    // Постоянный ключ подписи: обновление по воздуху ставится поверх старой версии, только если подпись совпадает.
    // Ключ лежит в репозитории, пароль можно переопределить переменной окружения LAMP_KEYSTORE_PASSWORD.
    signingConfigs {
        create("lamp") {
            storeFile = file("lamp-release.p12")
            storeType = "PKCS12"
            storePassword = System.getenv("LAMP_KEYSTORE_PASSWORD") ?: "lampa-release-2026"
            keyAlias = "lamp"
            keyPassword = System.getenv("LAMP_KEYSTORE_PASSWORD") ?: "lampa-release-2026"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("lamp")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
