# androidnative

A small, self-contained Android test project built without Android Studio:
Gradle (Kotlin DSL) + the NDK/CMake for the native library, plus a Gradle-free
fallback build that needs only the Android SDK command-line tools.

The app is intentionally tiny: it loads `libnativeapp.so`, calls a C function
through JNI, and displays the result. It is a good starting point for testing a
toolchain and for pushing an APK to a physical device.

## Quick start

```sh
./bootstrap.sh          # install SDK/NDK/CMake and generate ./gradlew
source env.sh           # optional for interactive shells; scripts do this themselves
make doctor             # verify JDK, SDK, NDK, CMake and adb
make test               # host-side C tests (no device required)
make apk                # debug APK
make apk-info           # SDK/ABI/signature check (also checks a connected phone)
adb devices             # confirm the phone is authorised
make install            # install on the connected device
make run                # install + launch
```

The debug APK is at
`app/build/outputs/apk/debug/app-debug.apk`. It is a universal APK containing
64-bit ARM, 32-bit ARM and x86/x86_64 native code, so it installs on both modern
phones and 32-bit-only Android 14 devices.

If `./gradlew` already exists, a system Gradle is **not** required. Gradle
downloads the pinned wrapper distribution on the first build.

> Setting up a brand-new machine? See **[QUICKSTART.md](QUICKSTART.md)** for a
> complete clean-slate walkthrough, including OS packages and device setup.

## Reusing this project

This repository is a **GitHub template**. Create a new project from it with:

```sh
gh repo create my-app --template abiiranathan/androidnative --private --clone
cd my-app

# Rename the app, package, source directories, JNI symbol and labels.
./scripts/new-project.sh --name "My App" --package com.example.myapp

git add -A
git commit -m "Initialize My App from the androidnative template"
```

`new-project.sh` edits the current checkout in place. It does not touch `.git`,
so the new project keeps a clean starting point. Review the diff before the
first commit.

If you prefer an archive instead of GitHub:

```sh
make dist
# dist/androidnative-<version>.tar.gz  (+ .sha256)
```

The archive contains only source and build files: no `.git`, build outputs,
`local.properties`, APKs or signing material.

For a file-by-file guide to branding, SDK/API updates, dependencies, release
signing and Play Store preparation, see **[CUSTOMIZING.md](CUSTOMIZING.md)**.

## Layout

| Path                                      | Purpose                                                                                                                                         |
| ----------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `bootstrap.sh`                            | Installs command-line tools, platform, build-tools, NDK, CMake, platform-tools. Idempotent.                                                     |
| `env.sh`                                  | Shared shell configuration. Reads versions from `gradle.properties`, puts SDK tools on `PATH`, detects a JDK. Safe to source from your profile. |
| `gradle.properties`                       | **Single source of truth** for SDK/NDK/CMake versions, ABIs, app identity, and Gradle settings.                                                 |
| `settings.gradle.kts`, `build.gradle.kts` | Gradle project and plugin configuration.                                                                                                        |
| `gradle/libs.versions.toml`               | Version catalog (AGP, Kotlin, AndroidX, Compose and test libraries). Add dependencies here.                                                      |
| `gradlew`, `gradle/wrapper/`              | Pinned Gradle 9.8.2 wrapper. Commit these.                                                                                                     |
| `app/build.gradle.kts`                    | App module: namespace, SDK levels, Compose, ABIs, CMake hookup, test dependencies, Eclipse/clangd integration.                                   |
| `app/src/main/java/`                      | Java + Kotlin sources: `MainActivity`, the `NativeGreeting` JNI facade, `KotlinSmoke`.                                                           |
| `app/src/test/java/`                      | JVM unit tests (Kotlin `KotlinSmokeTest`); run with `make unit-test`.                                                                           |
| `app/src/main/cpp/`                       | `core.[ch]` (portable C, no JNI), `jni_bridge.c`, `CMakeLists.txt`.                                                                             |
| `app/src/androidTest/`                    | On-device instrumentation tests (`NativeGreetingTest`).                                                                                         |
| `app/.clangd`                             | clangd config pointing at the build's native compile database.                                                                                  |
| `tests/test_core.c`                       | Host-side unit tests for `core.c`.                                                                                                              |
| `.vscode/`                                | Java/Kotlin/clangd extension recommendations and project settings.                                                                              |
| `build.sh`                                | Gradle-free fallback: NDK clang → aapt2 → javac → d8 → zipalign → apksigner.                                                                    |
| `scripts/`                                | `env-run`, `doctor`, `apk-info`, wrapper generation, device check, `local.properties`.                                                          |
| `Makefile`                                | Developer entry points (see `make help`).                                                                                                       |
| `QUICKSTART.md`                           | Clean-machine walkthrough, from prerequisites to a running app.                                                                                 |
| `CUSTOMIZING.md`                          | File-by-file guide: app identity, SDK/API updates, dependencies, signing and Play Store.                                                        |
| `scripts/new-project.sh`                  | Renames the template for a new app and package.                                                                                                 |
| `scripts/package-template.sh`             | Creates a clean, shareable source archive (`make dist`).                                                                                        |

## Make targets

Run `make help` for the full list.

| Target                | What it does                                                           |
| --------------------- | ---------------------------------------------------------------------- |
| `make bootstrap`      | Install missing SDK components and generate `gradlew`.                 |
| `make doctor`         | Diagnostic check; non-zero exit if something is missing.               |
| `make test`           | Compile and run the portable C core tests on the host.                 |
| `make test-sanitize`  | Same tests with ASan + UBSan.                                          |
| `make unit-test`      | Run the JVM/Kotlin unit tests (`:app:testDebugUnitTest`).              |
| `make apk`            | Debug APK via Gradle.                                                  |
| `make apk-raw`        | Debug APK without Gradle (offline/no-wrapper fallback).                |
| `make apk-info`       | Print SDK/ABI/signature details and check the connected device.        |
| `make ide`            | Regenerate the JARs the Java language server reads.                    |
| `make release`        | Release APK, signed with the local debug key.                          |
| `make bundle`         | Release App Bundle (`.aab`) for Play; configure release signing first. |
| `make dist`           | Clean source archive in `dist/`, with SHA-256 checksum.                |
| `make install`        | Install the debug APK with `adb install -r`.                           |
| `make install-raw`    | Install the Gradle-free APK (builds it if missing).                    |
| `make run`            | Build, install, launch, and wait for the activity.                     |
| `make run-raw`        | Same as `run`, using the Gradle-free build.                            |
| `make connected-test` | Run instrumentation tests on the connected device.                     |
| `make log`            | `adb logcat -s NativeApp:V AndroidRuntime:E`.                          |
| `make devices`        | List attached devices.                                                 |
| `make uninstall`      | Remove the app from the device.                                        |
| `make clean`          | Remove build outputs, including `app/bin/`.                            |
| `make distclean`      | Also remove caches, `local.properties`, IDE files, `dist/`.            |
| `make lint`           | Android Lint report at `app/build/reports/lint-results-debug.html`.    |
| `make check`          | Host + JVM tests and debug APK.                                        |

## Requirements

- JDK 17+ (Arch: `sudo pacman -S jdk17-openjdk`, Debian/Ubuntu:
  `sudo apt install openjdk-17-jdk`)
- `curl`, `unzip`, `zip`
- A C compiler for host tests (`cc`; usually part of the base system)
- A system Gradle **only** for the one-time wrapper generation
  (Arch: `sudo pacman -S gradle`)
- A device with USB debugging enabled, or an emulator
  (`./bootstrap.sh --emulator --avd`)

`bootstrap.sh` installs everything under `$ANDROID_HOME` (default
`$HOME/Android/Sdk`) and writes a gitignored `local.properties` so Gradle and
IDEs find the same SDK.

## Editor setup

VS Code settings and extension recommendations (Java, Kotlin and clangd) are
included. If the Java extension uses Buildship to import the Gradle project, its
Gradle daemon must run on a full JDK 21+ (with `jlink`) because AGP needs it
during import. `make ide` prints a suitable path and regenerates the JARs the
language server reads:

```sh
make ide
# Java Gradle JDK: /usr/lib/jvm/java-27-openjdk
```

Set that path as `"java.import.gradle.java.home"` if your setup needs it, then
run **Java: Reload Projects**. A normal `make apk` also regenerates the JARs.

`make ide` also recreates the gitignored `.settings` and `app/.settings`
Buildship metadata. If VS Code says **“Missing Gradle project configuration
folder: .settings”**, run `make ide` and reload the Java projects.

clangd reads the native compile database produced by the Gradle build. Build
once after a clean (for example `make apk`) to regenerate it. Generated files
such as `.classpath`, `app/bin/` and `app/.cxx/` are gitignored.

## Using a physical device

1. Enable Developer options: tap **Build number** seven times.
2. Enable **USB debugging**.
3. Connect the cable and accept the RSA fingerprint prompt.
4. Check the device:

   ```sh
   adb devices          # must show "device", not "unauthorized"
   make install
   make run
   ```

If more than one device is attached, select one with
`ANDROID_SERIAL=<serial> make run`.

The debug APK is universal: it contains `arm64-v8a`, `armeabi-v7a`, `x86` and
`x86_64` native libraries. Most phones use `arm64-v8a`; 32-bit phones and
tablets (including some Android 14 devices) use `armeabi-v7a`; emulators use
the x86 entries. `make apk-info` prints the ABIs and checks the connected phone.

## Install troubleshooting

Android 14 is stricter about sideloading, but it is not necessarily the cause.
Run `make apk-info` (or `scripts/apk-info.sh path/to/app.apk`) first. It checks
the APK's minimum/target SDK, native ABIs, signature schemes and page alignment,
and compares them with a connected phone. Common failures:

| Message | Cause | Fix |
| --- | --- | --- |
| `INSTALL_FAILED_DEPRECATED_SDK_VERSION` / "app isn't compatible" | APK targets an API below 23 (Android 14's floor) | Rebuild with this template (`targetSdk=36`); do not install an old APK |
| `INSTALL_FAILED_NO_MATCHING_ABIS` / "app isn't compatible with your phone" | Phone has a 32-bit-only CPU/userspace but the APK contains only 64-bit libs | The default `android.abis` now includes `armeabi-v7a`; rebuild the APK |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` / signatures do not match | A copy with the same package name but a different signing key is installed | `adb uninstall <applicationId>`, then install again |
| "App not installed" with no detail | The APK was truncated/corrupted in transit, or the phone blocks unknown sources for that file manager | Rebuild, copy again, and enable **Install unknown apps** for the app opening the APK |

`make install` runs the same compatibility check before calling
`adb install -r --no-streaming`.

## Versions

`gradle.properties` is authoritative:

```properties
android.compileSdk=36
android.targetSdk=36
android.minSdk=24
android.buildToolsVersion=36.0.0
android.ndkVersion=27.0.12077973
android.cmakeVersion=3.22.1
android.abis=arm64-v8a,armeabi-v7a,x86_64,x86
android.applicationId=com.example.nativeapp
android.versionCode=1
android.versionName=1.0
```

`env.sh` reads those values and exports `API_LEVEL`, `TARGET_API`, `MIN_API`,
`BUILD_TOOLS_VERSION`, `NDK_VERSION`, `CMAKE_VERSION`, `ABIS`, `APP_ID` and the
version fields for the shell scripts. Gradle reads the same `gradle.properties`
directly. There is therefore one place to edit, and bootstrap, the raw build and
Gradle stay in sync even when a long-lived Gradle daemon is reused.

To upgrade the SDK/NDK/CMake, edit `gradle.properties` and re-run
`make bootstrap`. To upgrade Gradle itself, run
`./gradlew wrapper --gradle-version <version>`.

## Adding dependencies

Java/Kotlin (including AARs and AndroidX): add an entry to
`gradle/libs.versions.toml`, then reference it in `app/build.gradle.kts`:

```toml
[versions]
gson = "2.11.0"
[libraries]
gson = { module = "com.google.code.gson:gson", version.ref = "gson" }
```

```kotlin
dependencies { implementation(libs.gson) }
```

Native: vendor the source with `add_subdirectory` in
`app/src/main/cpp/CMakeLists.txt`, or link a prebuilt library with
`find_package` / `target_link_libraries`.

## Troubleshooting

- **`adb devices` says `unauthorized`:** unlock the phone and accept the RSA
  prompt. Revoke/authorise again under Developer options if needed.
- **`make install`: no device found:** check the cable, USB mode (file transfer
  often enables adb), and USB debugging.
- **Gradle cannot find the SDK:** run `make local-properties` (or
  `source env.sh`). `local.properties` contains `sdk.dir=/path/to/Sdk`.
- **cmdline-tools download 404s:** set `CMDLINE_TOOLS_REV` to the current
  revision from Google's "Command line tools only" downloads and re-run
  `./bootstrap.sh`.
- **JDK/toolchain errors:** `make doctor`; the Gradle daemon uses the
  project-pinned JDK 17 (on Arch: `sudo archlinux-java set java-17-openjdk`).
- **Gradle download/network problems:** `make apk-raw` builds the same APK
  without Gradle, using only the installed SDK tools.
- **16 KB page devices (Android 15+):** both build paths already pass
  `-Wl,-z,max-page-size=16384`; the NDK is r27.
- **Lint reports newer dependency versions:** informational only. This project
  pins AGP 9.5.1 and Gradle 9.8.2.
