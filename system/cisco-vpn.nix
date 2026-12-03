{ pkgs, lib, ... }:
let
  version = "5.1.17.3394";
  prefix = "/opt/cisco/secureclient";

  # Оригинальный архив из пакета AUR cisco-secure-client; бинарники не стрипаем
  # и не патчим через patchelf, чтобы не сломать встроенную TLV-подпись vpnagentd.
  ciscoDebRoot = pkgs.stdenvNoCC.mkDerivation {
    pname = "cisco-secure-client-unpacked";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://archive.org/download/cisco-secure-client-linux64-${version}/cisco-secure-client-linux64-${version}-predeploy-deb-k9.tgz";
      hash = "sha256-XEyvtGlOZMvwQUgfXfPXA4k5mSb4qipGnUgMBVW1jCw=";
    };

    nativeBuildInputs = with pkgs; [
      gnutar
      gzip
      binutils-unwrapped
      xz
      zstd
    ];

    dontUnpack = true;
    dontPatch = true;
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    dontStrip = true;
    dontPatchELF = true;

    installPhase = ''
      runHook preInstall

      workdir="$(mktemp -d)"
      tar -xzf "$src" -C "$workdir" "cisco-secure-client-vpn_${version}_amd64.deb"
      ar x --output="$workdir" "$workdir/cisco-secure-client-vpn_${version}_amd64.deb"

      mkdir -p "$workdir/root" "$out"
      tar -xf "$workdir"/data.tar.* -C "$workdir/root"
      mv "$workdir/root/opt" "$out/opt"

      for size in 48 64 96 128 256 512; do
        install -Dm644 \
          "$out/opt/cisco/secureclient/resources/vpnui''${size}.png" \
          "$out/share/icons/hicolor/''${size}x''${size}/apps/cisco-secure-client.png"
      done

      runHook postInstall
    '';

    meta = {
      description = "Cisco Secure Client (AnyConnect) VPN daemon and GTK GUI";
      homepage = "https://www.cisco.com/site/us/en/products/security/secure-client/index.html";
      license = lib.licenses.unfree;
      platforms = [ "x86_64-linux" ];
    };
  };

  libDir = p: "${lib.getLib p}/lib";

  hostLibs = [
    (libDir pkgs.stdenv.cc.cc)
    (libDir pkgs.libxml2_13) # vpnagentd и vpnui требуют старый soname libxml2.so.2
    (libDir pkgs.zlib)
    (libDir pkgs.systemd)
    (libDir pkgs.glib)
    (libDir pkgs.gtk3)
    (libDir pkgs.pango)
    (libDir pkgs.cairo)
    (libDir pkgs.gdk-pixbuf)
    (libDir pkgs.at-spi2-core)
    (libDir pkgs.libnotify)
    (libDir pkgs.webkitgtk_4_1) # dlopen из acwebhelper для встроенного окна SSO/MFA
    (libDir pkgs.nss) # dlopen из libvpncommoncrypt.so (CNSSCertStore)
    (libDir pkgs.nspr)
  ];

  # Собственные библиотеки Cisco (openssl, curl, boost) должны идти первыми
  libPath = lib.concatStringsSep ":" ([ "${prefix}/lib" ] ++ hostLibs);

  caBundle = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

  # Распакованные по одному корневые сертификаты с openssl rehash:
  # нужны для встроенного OpenSSL Cisco и CFileCertStore (/opt/.cisco/certificates/ca/*.pem).
  caDir = pkgs.runCommand "cisco-ca-cert-dir" { } ''
    mkdir -p "$out"
    AWK_OUT="$out" ${pkgs.gawk}/bin/awk '
      /^-----BEGIN (TRUSTED )?CERTIFICATE-----$/ { n++; f = sprintf("%s/cert-%04d.pem", ENVIRON["AWK_OUT"], n) }
      f != "" { print > f }
      /^-----END (TRUSTED )?CERTIFICATE-----$/ { close(f); f = "" }
    ' "${caBundle}"
    cd "$out"
    ${pkgs.openssl}/bin/openssl rehash .
  '';

  clientEnv = ''
    export PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          xdg-utils
          coreutils
        ]
      )
    }:$PATH"
    export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export GIO_EXTRA_MODULES="${pkgs.glib-networking}/lib/gio/modules''${GIO_EXTRA_MODULES:+:$GIO_EXTRA_MODULES}"
    export SSL_CERT_FILE="''${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt}"
    export SSL_CERT_DIR="''${SSL_CERT_DIR:-${caDir}}"
    export WEBKIT_DISABLE_DMABUF_RENDERER="''${WEBKIT_DISABLE_DMABUF_RENDERER:-1}"
    export WEBKIT_DISABLE_COMPOSITING_MODE="''${WEBKIT_DISABLE_COMPOSITING_MODE:-1}"
  '';

  prepareRuntime = pkgs.writeShellScript "cisco-secure-client-prepare" ''
    set -eu

    if [ ! -c /dev/net/tun ]; then
      ${pkgs.kmod}/bin/modprobe tun || true
      if [ ! -c /dev/net/tun ]; then
        ${pkgs.coreutils}/bin/mkdir -p /dev/net
        ${pkgs.coreutils}/bin/mknod /dev/net/tun c 10 200
        ${pkgs.coreutils}/bin/chmod 600 /dev/net/tun
      fi
    fi

    STAMP="/opt/.cisco/.nixos-version"
    CURRENT="${ciscoDebRoot}-${caDir}"

    if [ ! -x "${prefix}/bin/vpnagentd" ] || [ "$(${pkgs.coreutils}/bin/cat "$STAMP" 2>/dev/null || true)" != "$CURRENT" ]; then
      ${pkgs.coreutils}/bin/mkdir -p "${prefix}" /opt/.cisco/certificates/ca
      ${pkgs.coreutils}/bin/cp -af "${ciscoDebRoot}/opt/cisco/secureclient/." "${prefix}/"
      ${pkgs.coreutils}/bin/cp -af "${ciscoDebRoot}/opt/.cisco/." /opt/.cisco/
      ${pkgs.coreutils}/bin/cp -af "${caDir}"/cert-*.pem /opt/.cisco/certificates/ca/
      ${pkgs.coreutils}/bin/chmod -R u+w "${prefix}" /opt/.cisco

      export LD_LIBRARY_PATH="${libPath}"
      "${prefix}/bin/acinstallhelper" -acpolgen \
        bd=false bdl=false rswd=false rhwd=false rrwd=false rlwd=false \
        fm=false rpc=false rtp=false rwl=false sct=false efn=false \
        upsu=true upcu=true upvp=true upmv=true upip=true upsp=true \
        upscr=true uphlp=true upres=true uploc=true upal= rsc=false orc=false
      "${prefix}/bin/manifesttool_vpn" -i "${prefix}" "${prefix}/ACManifestVPN.xml" || true

      printf '%s\n' "$CURRENT" > "$STAMP"
    fi
  '';

  vpnuiWrapper = pkgs.writeShellScriptBin "vpnui" ''
    if [ ! -x "${prefix}/bin/vpnui" ]; then
      echo "Cisco Secure Client ещё не инициализирован (проверь systemctl status vpnagentd.service)" >&2
      exit 1
    fi
    ${clientEnv}
    exec "${prefix}/bin/vpnui" "$@"
  '';

  vpnCliWrapper = pkgs.writeShellScriptBin "cisco-vpn" ''
    if [ ! -x "${prefix}/bin/vpn" ]; then
      echo "Cisco Secure Client ещё не инициализирован (проверь systemctl status vpnagentd.service)" >&2
      exit 1
    fi
    ${clientEnv}
    exec "${prefix}/bin/vpn" "$@"
  '';

  desktopItem = pkgs.makeDesktopItem {
    name = "com.cisco.secureclient.gui";
    desktopName = "Cisco Secure Client";
    comment = "Connect to a private network using the Cisco Secure Client";
    exec = "vpnui";
    icon = "cisco-secure-client";
    categories = [ "Network" ];
    terminal = false;
    startupNotify = true;
  };

  ciscoClientPkg = pkgs.symlinkJoin {
    name = "cisco-secure-client-${version}";
    paths = [
      vpnuiWrapper
      vpnCliWrapper
      desktopItem
    ];
    postBuild = ''
      mkdir -p "$out/share"
      ln -s "${ciscoDebRoot}/share/icons" "$out/share/icons"
    '';
  };
in
{
  boot.kernelModules = [ "tun" ];

  systemd.services.vpnagentd = {
    description = "Cisco Secure Client - AnyConnect VPN Agent";
    wantedBy = [ "multi-user.target" ];
    after = [
      "network.target"
      "NetworkManager.service"
      "systemd-resolved.service"
    ];
    path = with pkgs; [
      iptables
      iproute2
      kmod
      procps
      coreutils
      systemd
      xdg-utils
    ];
    serviceConfig = {
      Type = "simple";
      ExecStartPre = "${prepareRuntime}";
      ExecStart = "${prefix}/bin/vpnagentd -execv_instance";
      ExecReload = "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
      Environment = [
        "LD_LIBRARY_PATH=${libPath}"
        "GIO_EXTRA_MODULES=${pkgs.glib-networking}/lib/gio/modules"
        "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt"
        "SSL_CERT_DIR=${caDir}"
        "WEBKIT_DISABLE_DMABUF_RENDERER=1"
        "WEBKIT_DISABLE_COMPOSITING_MODE=1"
      ];
      EnvironmentFile = "-/etc/environment";
      PIDFile = "/run/vpnagentd.pid";
      KillMode = "process";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  environment.systemPackages = [
    ciscoClientPkg
  ];
}
