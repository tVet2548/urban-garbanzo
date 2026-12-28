<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:42b73e8c3af3bda192ea740a3d4e72520108b75a3a32454a19eb3974366532cd -->

# Bliss OS 16.9.7 Live for the OptiPlex 7010

All three options run the same Android system from the boot media. Live data stays in RAM.

| Boot option | When to choose it |
| --- | --- |
| **Bliss Live - CPU Graphics** | Start here. It uses software graphics, like the previous “QEMU Sandbox Test” option. |
| **Bliss Live - Intel Graphics (Trial)** | Try HD 4000 acceleration. This uses the graphics pairing from the stock ISO's Intel entry. The physical Dell still needs a boot test. |
| **Bliss Live - CPU + Alternate Audio** | Try this if the first option starts but music or video is silent. It uses Bliss's alternate audio driver with the same software graphics. |

Android uses CPU video decoding in all three modes. On a first boot, try a local H.264/AAC MP4 to separate media playback from browser, network, and streaming service problems. GIF animation also depends on the app displaying it.

If sound is still missing, note which physical jack you use and whether the same speaker works under another OS. From a host with an authorized ADB connection, these read-only checks show the selected audio backend and route:

```sh
adb shell getprop ro.hardware.audio.primary
adb shell cat /proc/asound/cards
adb shell dumpsys media.audio_policy
```

The GitHub Actions workflow checks the boot catalogs, Android startup, wallpaper indexing, and CPU decoding of synthetic H.264 video and AAC audio plus changing GIF frames. Emulator results do not establish that the Dell's physical graphics or speaker hardware works.


<!-- /coderabbit-ai-generated:v1 -->