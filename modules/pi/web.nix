{ pkgs }:
pkgs.buildNpmPackage {
  pname = "pi-web-bundle";
  version = "0.49.0";
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [ ./package.json ./package-lock.json ];
  };
  npmDepsHash = "sha256-ircrhm1yZS7VOHYVbyDZc1CmWwYwqpOKjhOijX/HI90=";
  npmFlags = [ "--legacy-peer-deps" "--ignore-scripts" ];
  dontNpmBuild = true;
  installPhase = ''
    mkdir -p "$out"
    cp -R node_modules "$out/"
  '';
}
