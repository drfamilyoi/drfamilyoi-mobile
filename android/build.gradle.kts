allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// zego_express_engine 3.25 ghi cứng compileSdkVersion 31, thấp hơn mức các thư viện AndroidX của
// nó đòi (34+): checkDebugAarMetadata dừng build. Chỉ nâng compileSdk, không đổi minSdk/targetSdk.
// Phải đứng trước evaluationDependsOn bên dưới, khi plugin chưa được evaluate.
subprojects {
    if (name == "zego_express_engine") {
        afterEvaluate {
            extensions.configure<com.android.build.gradle.LibraryExtension>("android") { compileSdk = 36 }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
