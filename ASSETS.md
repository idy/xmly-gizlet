# Art, fonts and audio

The project’s original [vinyl label](store/label.svg), [cassette landscape](store/key-art.svg), procedurally drawn jackets and moving reels use the project [MIT license](LICENSE). The SVG exports use `rsvg-convert` at the declared sizes. The title uses a locally installed Chinese font during rasterization. No system font files are copied into the app.

`store/rack.png`, `tape.png`, `chapters.png`, `number.png` and `find.png` are captures from the native release build. Generate them with the [capture command](README.md#build-and-test) and select its `shelf`, `listening`, `deep`, `jump` and `search` frames. The preview combines four frames using `magick montage store/{rack,tape,chapters,number}.png -tile 2x2 -geometry '640x480+6+6' -background '#091316' store/preview.png`.

Titles and covers visible in captures come from the public feeds of [科学史评话](https://www.ximalaya.com/album/5411224), [经典传统相声](https://www.ximalaya.com/album/72721793) and [儿童睡前故事](https://www.ximalaya.com/album/257813). Their publishers retain their rights. Neither the cover catalog nor any audio is packed with the executable.

The device loads Gizlet Sans from [Gizlet Runtime 1](https://github.com/gizlet/os/tree/main/runtime). [rayui 0.9.5](https://github.com/gizlet/rayui/tree/v0.9.5/fonts) supplies fallback fonts. Space Grotesk and Inter use SIL OFL 1.1. Droid Sans Fallback uses Apache 2.0. The package includes dependency and fallback font notices. [GStreamer](https://gstreamer.freedesktop.org/) and raylib are dynamically linked system libraries. [Gizlet device-input](https://github.com/gizlet/device-input) supplies the input mapping.
