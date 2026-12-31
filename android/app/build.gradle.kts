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
val temChave = dadosChave.getProperty("senha") != null && File(pastaChave, "sysmec.jks").exists()

// Sem a chave definitiva, a versão para distribuir não é gerada: o Android recusaria a atualização em quem já tem o app.
gradle.taskGraph.whenReady {
    if (!temChave && allTasks.any { it.project == project && it.name in listOf("packageRelease", "signReleaseBundle") }) {
        throw GradleException(
            "Falta a chave de assinatura do SysMec em $pastaChave (sysmec.jks e chave.properties). " +
                "Copie a pasta do backup. NÃO crie outra chave: os celulares recusariam a atualização.",
        )
    }
}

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
            signingConfig = signingConfigs.findByName("definitiva")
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
