# Android client (skeleton)

**Never compiled or run.** Expect to fix small things on the first build.

A single-activity app with no dependencies besides Kotlin and the Android platform (minSdk 30).
Protocol and usage: [docs/5-custom-client.md](../docs/5-custom-client.md).

| File | Role |
| --- | --- |
| `MainActivity.kt` | Full screen, no system bars, a `SurfaceView` for the video; starts and stops the other parts |
| `VideoReceiver.kt` | Connects over TCP, reconnects on failure, splits the Annex-B stream into NAL units |
| `Decoder.kt` | `MediaCodec` HEVC decoder in low-latency mode, rendering straight to the surface |
| `InputSender.kt` | Turns `MotionEvent`s (finger, S Pen with pressure, pen buttons) into input messages |
| `Protocol.kt` | Ports, defaults and the 16-byte input message format |

## Build

Requirements: JDK 17 and the Android SDK (platform 35). There is no Gradle wrapper in the
repository yet; generate one with a local Gradle 8.9+ or open the folder in Android Studio.

```sh
cd android
echo "sdk.dir=$HOME/Android/Sdk" > local.properties
gradle wrapper
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

The first build downloads Gradle and the Android plugin, so it needs internet. Later builds
work offline.
