plugins {
    id("com.android.application") version "9.5.3"
    id("org.jetbrains.kotlin.plugin.compose") version "2.2.10"
}

val betaVersionCode = providers.gradleProperty("betaVersionCode").map { value ->
    value.toIntOrNull()?.takeIf { it > 0 }
        ?: throw GradleException("betaVersionCode must be a positive 32-bit integer.")
}.getOrElse(1)
val betaVersionName = providers.gradleProperty("betaVersionName").map { value ->
    value.takeIf { it.isNotBlank() } ?: throw GradleException("betaVersionName must not be blank.")
}.getOrElse("1.0")
val betaStoreFile = providers.gradleProperty("betaStoreFile").orNull
val betaStorePassword = providers.gradleProperty("betaStorePassword").orNull
val betaKeyAlias = providers.gradleProperty("betaKeyAlias").orNull
val betaKeyPassword = providers.gradleProperty("betaKeyPassword").orNull
val betaSigningValues = listOf(betaStoreFile, betaStorePassword, betaKeyAlias, betaKeyPassword)
val betaSigningEnabled = betaSigningValues.all { it != null }
if (betaSigningValues.any { it != null } && !betaSigningEnabled) {
    throw GradleException(
        "Beta signing requires betaStoreFile, betaStorePassword, betaKeyAlias, and betaKeyPassword together."
    )
}

android {
    namespace = "com.togetherkeep.android"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.togetherkeep.android"
        minSdk = 26
        targetSdk = 37
        versionCode = betaVersionCode
        versionName = betaVersionName
    }

    buildFeatures {
        compose = true
    }

    signingConfigs {
        if (betaSigningEnabled) {
            register("beta") {
                storeFile = file(betaStoreFile!!)
                storePassword = betaStorePassword
                keyAlias = betaKeyAlias
                keyPassword = betaKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Without CI signing properties this remains a normal unsigned release build.
            if (betaSigningEnabled) {
                signingConfig = signingConfigs.getByName("beta")
            }
        }
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.12.00"))
    implementation("androidx.activity:activity-compose:1.8.2")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.9.4")
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    implementation("com.google.zxing:core:3.4.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    constraints {
        implementation("androidx.annotation:annotation-experimental:1.5.1")
    }
}
