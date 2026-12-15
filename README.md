# Veil

Cover a name, address or QR code before sharing a screenshot. Veil replaces the pixels under each cover with a solid color, then lets you inspect the exact, flattened PNG you’ll save or copy. Your original image stays unchanged.

**[Download Veil.dmg](https://github.com/gunnerkim97/Veil/releases/latest/download/Veil.dmg)** or check the [releases](https://github.com/gunnerkim97/Veil/releases/latest) page.

**macOS 14 or later** on Intel and Apple silicon. The app is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. You can also [build from source](#build-and-verify).

스크린샷에서 이름, 주소, QR 코드 등을 가리고 실제로 저장될 PNG를 확인하세요. [한국어 빠른 시작](#한국어-빠른-시작)

![Veil reviewing a sample day pass with a solid cover over the name and numbered suggestions](docs/preview.png)

## Install

Open `Veil.dmg`, drag **Veil.app** into **Applications**, then open it from there. Veil lives in the menu bar. Opening a file or trying the sample requires no screen recording permission.

**Check the entire image before sharing.** The optional scan suggests places to inspect. The scanner looks for contact details, long numbers and machine-readable codes. Check faces, names, reflections and other identifying details yourself. Even a detected number may be only partly covered. Everything outside the covers is still visible in the PNG.

## Try it in one minute

1. Open **Veil.app** and choose **Try a sample**. The generated day pass starts with the name covered. The sample runs Apple Vision locally and needs no screen access.
2. Click a numbered suggestion in the right panel to zoom to it. Click again to fit the whole image. Choose **✓** to cover it or **×** to leave it visible. **Cover all suggested** accepts the remaining suggestions together.
3. Drag to add a cover. Drag its middle to move it or pull a corner to resize it. Use **View original** to compare. The original is visible on screen during comparison and export is paused.
4. Choose **Preview PNG**. This is the decoded output file with no selection handles or editable layers. Check its edges and anything left visible. Choose **Save PNG…** with a new filename, or **Copy PNG** to replace the clipboard with the flattened image.

The exporter requires at least one cover. If you run the scanner, review every orange suggestion before exporting. Moving or removing a cover can reopen a suggestion. Skipping a suggestion explicitly leaves that information visible unless another cover hides it.

## 한국어 빠른 시작

macOS 14 이상에서 Intel Mac과 Apple Silicon Mac을 지원합니다. DMG를 열고 **Veil.app**을 **응용 프로그램** 폴더로 옮겨 실행하세요. 배포본은 임시 서명되었으며 Apple 공증을 받지 않아 처음 실행할 때 macOS가 차단할 수 있습니다.

<details>
<summary>한국어 화면 보기</summary>

![가상의 일일 이용권에서 이름을 가리고 추가로 확인할 영역을 표시한 Veil의 한국어 화면](docs/ko.png)

</details>

1. **예제 체험**을 누르면 가상의 일일 이용권에서 이름이 가려진 상태로 시작합니다. 예제는 화면 기록 권한 없이 Mac에서 분석됩니다.
2. 오른쪽 번호를 선택해 확대하고 **✓**로 가리거나 **×**로 보이게 두세요. **모든 제안 가리기**를 누르면 남은 제안을 한 번에 가립니다.
3. 가릴 곳을 드래그하세요. 가운데를 끌면 이동하고 모서리를 끌면 크기가 바뀝니다. **원본 보기**에서는 원본이 노출되고 내보내기가 중단됩니다.
4. **PNG 미리보기**에서 실제 출력 파일을 확인한 뒤 **PNG 저장…**으로 새 파일을 만들거나 **PNG 복사**로 클립보드에 복사하세요.

**이 Mac에서 검색**은 개인 정보를 모두 찾아내지 못할 수 있습니다. 가리지 않은 영역은 결과물에 그대로 남으므로 공유 전 이미지를 직접 확인하세요. 화면 캡처는 **⌃⇧R**을 누른 후 **Control 키를 놓고** 드래그하세요.

## Open an image and manage permissions

| Source | How to use it |
| --- | --- |
| Screen region | Press **⌃⇧R** or select **Capture**. Release Control before dragging. Escape cancels the macOS picker. |
| Finder | Open a file with Veil, choose **Services → Redact Image in Veil**, or drop one image into the window. |
| Local file | Choose **Open…** or use **⌘O**. |
| Other apps | Drag a file or PNG from another app. Choose **Paste** or **⌘V** to read one image on the clipboard. |

Only an explicit screen capture starts the system region picker. macOS may ask for permission under **System Settings → Privacy & Security → Screen & System Audio Recording**. Holding Control during selection can send a screenshot directly to the clipboard. Release the key first. If the global shortcut is unavailable, use **Capture** in the menu bar.

Choose one local still image up to **64 MiB**, **32 megapixels** and **16,384 pixels per side**. Download cloud placeholders first. Multi-frame files, PDFs, directories and final-component symbolic links are rejected. The decoder honors orientation, converts the image to 8-bit sRGB and composites transparency on white. Wide-gamut and translucent artwork can therefore look different. The canvas and exported file use the same oriented dimensions.

## Editing controls

| Action | Gesture or shortcut |
| --- | --- |
| Add a cover | Drag on the image or use **⌘N** for a centered rectangle |
| Overlap an existing cover | Hold Shift and drag |
| Change the fill | Select black, white or indigo. All fills are opaque. |
| Select the previous or next cover | **⌘[** or **⌘]** |
| Move a selected cover | Drag or use arrow keys on the canvas |
| Resize a selected cover | Drag a corner or press Option and an arrow key |
| Increase a keyboard adjustment to ten pixels | Hold Shift with the arrow keys |
| Delete the selected cover | Delete on the canvas or the trash button |
| Undo or redo | **⌘Z** or **⇧⌘Z** |
| Pan | Choose **Pan**, scroll or hold Space and drag while zoomed |
| Zoom | Pinch, use Command and scroll, or press **⌘=** and **⌘−** |
| Fit the image | **⌘0**. A zoom value of 100% means fit to window. |
| Compare with the original | **⌘B** |
| Inspect the exported PNG | **⌘P** |
| Copy or save the flattened PNG | **⌘C** or **⌘S** |
| Close or quit | **⌘W** or **⌘Q** |

The interface follows your preferred system language for English and Korean. Closing the window clears the working image after any discard prompt. The menu bar icon remains available to start another edit.

## Privacy and output

- For imported images, **Scan on this Mac** starts an optional local Vision pass. It checks text for email addresses, likely phone numbers and long numbers, plus QR and barcode regions. The text request uses available English and Korean recognition. No data is sent to a remote model. Veil keeps the type and position of each suggestion. It does not follow QR links.
- The scanner adds padding around observations. A whole observation can include unrelated text. Enlarge, move or replace a proposed cover as needed. Rescanning checks the original again, including skipped items.
- The editable source, up to 80 undo steps and working previews stay in memory. A screen capture uses a private temporary PNG that Veil removes after reading or cancelling. Veil has no automatic clipboard watcher or persistent edit history. Clear the image or quit to end the session.
- Any change to the clipboard while an export is being prepared stops the pending copy. Clipboard contents can be accessed by other applications and system clipboard features. Use a new local file instead if the clipboard is unsuitable.
- Each cover is stored in integer source pixels. Drawing rounds outward and clips to the image. Export overwrites RGB values in a separate pixel buffer and encodes only that buffer. The PNG includes only its header, compressed image data and end marker. It has no alpha channel, source file, GPS, EXIF, profiles, thumbnail, undo history or editable cover objects.
- **Save PNG…** refuses existing paths. Choose a new filename that does not reveal sensitive information. The source remains on your device. Editing a copy does not remove previously shared files or undo prior clipboard activity.

## Build and verify

Use a Mac with Python 3.9 or later and recent Xcode Command Line Tools including Swift. Sign in to a macOS desktop session and run the commands from the repository root.

```sh
python3 -B build.py
python3 -B build.py test
python3 -B build.py dmg
```

The first command creates `build/Veil.app`. The second runs the app’s checks. The third creates `build/Veil.dmg`.

To run the bundled checks in a fresh folder, including a second run with Korean as the preferred language, use the following commands.

```sh
work="$(mktemp -d)"
build/Veil.app/Contents/MacOS/Veil --self-test "$work/en"
build/Veil.app/Contents/MacOS/Veil --self-test "$work/ko" -AppleLanguages '(ko)'
```

Tests render the production window offscreen using generated images. The results include `empty.png`, `preview.png`, `dark.png`, `compact.png`, `reviewed.png` and `proof.png`. Checks compare every output RGB channel against expected pixels, including overlaps, tiny images, boundary clipping, transparency and rotated JPEG input with embedded metadata. They verify scanner hits on a synthetic pass, repeat scanning after covering, exercise zoom, movement, resizing, review, undo and cancellation, reject stale simulated clipboard updates and confirm that an existing file cannot be overwritten.

These tests do not invoke the live region picker, register a real hotkey, access the general clipboard or change preferences. Validate those system integrations manually with a harmless image. A clean test fixture does not establish detection accuracy on other images.

## License

Veil is available under the [MIT License](LICENSE).
