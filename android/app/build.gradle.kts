import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Chave de assinatura definitiva. Fica fora do projeto, na pasta sysmec_chave do
// usuário, criada por tool/criar_chave.ps1. A variável SYSMEC_CHAVE troca a pasta.
val pastaChave = File(
    System.getenv("SYSMEC_CHAVE") ?: "${System.getProperty("user.home")}/sysmec_chave",
)
val dadosChave = Properties().apply {
    val arquivo = File(pastaChave, "chave.properties")
    if (arquivo.exists()) arquivo.inputStream().use { load(it) }
}
val temChave = dadosChave.getProperty("senha") != null

android {
    namespace = "br.com.wsys.sysmec"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "br.com.wsys.sysmec"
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
        if (temChave) {
            create("definitiva") {
                storeFile = File(pastaChave, "sysmec.jks")
                storePassword = dadosChave.getProperty("senha")
                keyAlias = "sysmec"
                keyPassword = dadosChave.getProperty("senha")
            }
        }
    }

    buildTypes {
        release {
            // Sem a chave definitiva o app ainda é gerado, mas só serve para teste.
            if (!temChave) {
                logger.warn("AVISO: sem a chave definitiva; app assinado com a chave de testes.")
            }
            signingConfig = signingConfigs.getByName(if (temChave) "definitiva" else "debug")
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
