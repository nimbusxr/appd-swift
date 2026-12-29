# appd for iPhone and iPad

For an app that shows the screens which the components of an [appd](https://appd.nimbusxr.us) application make.

```swift
.package(url: "https://github.com/nimbusxr/appd-swift", .upToNextMinor(from: "0.1.0"))
```

It takes Xcode 26.6 or newer, and is for iOS 17 and later. An app that is built with an Xcode older than 27.1 makes nothing special of a phone that folds.

A whole app for one application, and the only line it needs, is in `AppdUI`:

```swift
import AppdUI
import SwiftUI

@main struct Library: App {
    var body: some Scene { WindowGroup { AppdScreens(at: "https://library.example/library/main/desk") } }
}
```

- **`Appd`** asks for the screens and sends what is pressed. It draws nothing: [how an app uses it](https://github.com/nimbusxr/appd/blob/main/sdk/swift/README.md).
- **`AppdNode`** is for an app that goes on with no connection. It has appd's edge host in it.
- **`AppdBlocks`** draws what a component made of building blocks. **`AppdCamera`**, **`AppdMap`** and **`AppdScene`** are [pieces](https://github.com/nimbusxr/appd/blob/main/sdk/pieces.md)
  for what blocks cannot be, each by itself.
- **`AppdUI`** is a whole app, or some of its parts, and **`AppdPieces`** two of them for an app that draws the rest itself.

This repository is made by the releases of [nimbusxr/appd](https://github.com/nimbusxr/appd). Issues and pull requests belong there.
