# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  swift,
  swiftpm,
  apple-sdk_26,
  python3,
  rcodesign,
}:
swift.stdenv.mkDerivation {
  pname = "ac-awake";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./Package.swift ./Sources ./Tests ./Resources ./scripts];
  };

  nativeBuildInputs = [swift swiftpm python3 rcodesign];
  buildInputs = [apple-sdk_26];
  doCheck = true;

  postBuild = ''
    app="AC Awake.app"
    extension="$app/Contents/PlugIns/ACAwakeControl.appex"
    developerDir="${apple-sdk_26}"
    sdk="$developerDir/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"

    python3 scripts/bundle-app.py "$app" "$version"
    DEVELOPER_DIR="$developerDir" swiftc -sdk "$sdk" -target arm64-apple-macos26.0 -O -parse-as-library \
      -module-name ACAwakeAgent Sources/ACAwakeIPC/IPC.swift Sources/ACAwakeAgent/*.swift \
      -o "$app/Contents/MacOS/ACAwakeAgent"
    DEVELOPER_DIR="$developerDir" swiftc -sdk "$sdk" -target arm64-apple-macos26.0 -O -parse-as-library \
      -application-extension -whole-module-optimization -module-name ACAwakeControl \
      -const-gather-protocols-list Resources/protocols.json \
      -emit-const-values-path ACAwakeControl.swiftconstvalues \
      -Xlinker -e -Xlinker _NSExtensionMain \
      Sources/ACAwakeIPC/IPC.swift Sources/ACAwakeControl/*.swift \
      -o "$extension/Contents/MacOS/ACAwakeControl"
    python3 scripts/generate-appintents-metadata.py \
      ACAwakeControl.swiftconstvalues "$extension/Contents/Resources/Metadata.appintents"
  '';

  postCheck = ''
    python3 -B -m unittest scripts/test_metadata.py
  '';

  postInstall = ''
    mkdir -p "$out/Applications"
    cp -R "AC Awake.app" "$out/Applications/"
  '';

  postFixup = ''
    app="$out/Applications/AC Awake.app"
    rcodesign sign \
      --entitlements-xml-file "Contents/PlugIns/ACAwakeControl.appex:Resources/sandbox.entitlements" \
      "$app"
  '';

  meta = {
    description = "Manage Mac sleep from the command line and Control Center";
    mainProgram = "ac-awake";
    platforms = ["aarch64-darwin"];
    license = [lib.licenses.mit lib.licenses.asl20];
  };
}
