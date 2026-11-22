{crane}: (self: super: {
  ac-awake = self.callPackage ../services/ac-awake/package.nix {};
  dd-cli = self.callPackage ./pkgs/dd-cli {};
  deploy-nixos = self.callPackage ./pkgs/deploy-nixos {};
  # cargoSetupHook now forces system libraries, so zstd-sys looks for zstd with
  # pkg-config. Drop once https://github.com/NixOS/nixpkgs/pull/585851 reaches
  # nixos-unstable.
  dotslash = super.dotslash.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or []) ++ [self.pkg-config];
    buildInputs = (old.buildInputs or []) ++ [self.zstd];
  });
  ed3d-plugins = self.callPackage ./pkgs/ed3d-plugins {};
  finicky = self.callPackage ./pkgs/finicky {};
  glab-jj = self.callPackage ./pkgs/glab-jj {};
  homekey-reader = self.callPackage ../services/homekey-reader/package.nix {
    craneLib = crane.mkLib self;
  };
  humanizer-skill = self.callPackage ./pkgs/humanizer-skill {};
  jj-hunk-tool = self.callPackage ./pkgs/jj-hunk-tool {};
  jj-skill = self.callPackage ../skills/jj {};
  jjw = self.callPackage ./pkgs/jjw {};
  swiftui-pro-skill = self.callPackage ./pkgs/swiftui-pro-skill {};
  yolo = self.callPackage ./pkgs/yolo {};
  # Same cause as dotslash: aws-lc-sys now wants a system aws-lc. Drop once
  # https://github.com/NixOS/nixpkgs/pull/584921 reaches nixos-unstable.
  zizmor = super.zizmor.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or []) ++ [self.pkg-config];
    buildInputs = (old.buildInputs or []) ++ [self.aws-lc];
  });
})
