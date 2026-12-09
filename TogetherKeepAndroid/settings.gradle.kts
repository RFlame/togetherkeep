pluginManagement {
    repositories {
        google {
            // Kotlin plugin markers and implementations are published to Maven Central.
            content { excludeGroupByRegex("org[.]jetbrains[.]kotlin([.].*)?") }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "TogetherKeepAndroid"
include(":app")
