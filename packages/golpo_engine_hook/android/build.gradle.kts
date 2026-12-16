group = "me.nafiulis.golpo.engine_hook"
version = "0.1.0"

plugins {
    id("com.android.library")
}

android {
    namespace = "me.nafiulis.golpo.engine_hook"
    compileSdk = 35

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
