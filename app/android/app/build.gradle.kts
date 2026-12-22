import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Постоянный ключ подписи: обновление по воздуху ставится поверх старой версии, только если подпись совпадает.
// Сам файл ключа и пароль в репозитории не хранятся: файл восстанавливается в CI из секрета,
// пароль передаётся через переменную окружения LAMP_KEYSTORE_PASSWORD.
val lampKeystoreFile: String = System.getenv("LAMP_KEYSTORE_FILE") ?: "lamp-release.p12"
val lampKeystorePassword: String = System.getenv("LAMP_KEYSTORE_PASSWORD")
    ?: throw GradleException(
        "Нет переменной окружения LAMP_KEYSTORE_PASSWORD. " +
            "Укажите пароль ключа подписи перед сборкой (в CI он берётся из секрета LAMP_KEYSTORE_PASSWORD)."
    )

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

    signingConfigs {
        create("lamp") {
            storeFile = file(lampKeystoreFile)
            storeType = "PKCS12"
            storePassword = lampKeystorePassword
            keyAlias = "lamp"
            keyPassword = lampKeystorePassword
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
