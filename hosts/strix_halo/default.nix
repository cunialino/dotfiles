{
  pkgs,
  lib,
  inputs,
  sys_dir,
  ...
}:
let
  username = "elia";
  eth = "eno1";
  llamaModelsDir = "/var/lib/llama-models";
  comfyDataDir = "/var/lib/comfyui";

  comfyuiVersion = "v0.41.0";

  comfyuiModelId = "comfyui_auto";

  comfyuiContainerfile = ./containers/comfyui.Containerfile;
  comfyuiImageTag = builtins.substring 0 12 (
    builtins.hashString "sha256" "${builtins.readFile comfyuiContainerfile}\n${comfyuiVersion}\n"
  );
  comfyuiImage = "localhost/comfyui-rocm:rocm10-${comfyuiImageTag}";

  comfyuiImageBuild = pkgs.writeShellScript "comfyui-image-build" ''
    set -euo pipefail
    podman=${pkgs.podman}/bin/podman
    tag=${comfyuiImage}

    exec 9>/run/lock/comfyui-image.lock
    ${pkgs.util-linux}/bin/flock 9

    if "$podman" image exists "$tag"; then
      echo "comfyui image $tag already present"
      exit 0
    fi

    echo "building $tag (ComfyUI ${comfyuiVersion}); ~10 GB download on a cold cache"
    "$podman" build \
      --build-arg COMFYUI_VERSION=${comfyuiVersion} \
      --label ai.cunialino.comfyui.version=${comfyuiVersion} \
      --label ai.cunialino.comfyui.hash=${comfyuiImageTag} \
      -t "$tag" \
      -f ${comfyuiContainerfile} \
      ${pkgs.emptyDirectory}
  '';

  decisionId = "d3-nano";
  decisionGguf = "${llamaModelsDir}/d3-nano/vllm-d3-nano-Q8_0.gguf";
  decisionPort = 11436;

  gufoModelsDir = "/var/lib/gufo-models";
  flashNextDir = "${gufoModelsDir}/qwen3.8-flash-next-v31";
  flashNextShard1 = "${flashNextDir}/UD-Q4_K_XL/Qwen3.8-Flash-Next-UD-Q4_K_XL-00001-of-00004.gguf";
  flashNextMtp = "${flashNextDir}/MTP/mtp-Qwen3.8-Flash-Next-shared-Q8_0.gguf";
  gufo = inputs.gufo.lib.${pkgs.stdenv.hostPlatform.system}.withExtensionModules {
    extensions = [
      (pkgs.applyPatches {
        name = "strycast-qwen35moe-gufo-extension-api03";
        src = inputs.gufo-ext-strycast;
        patches = [
          ./patches/strycast-extension-api-0.3.patch
          ./patches/strycast-core-split-0.3.patch
          ./patches/strycast-sha256-0.3.patch
        ];
      })
    ];
  };
  gufoServedName = "qwen3.8-flash-next";
  gufoCacheDir = "/var/lib/gufo/cache";

  gufoTextPresets = {
    ornith-og = {
      displayName = "Ornith-OG";
      provider = "strycast_qwen35moe";
      port = 8733;
      model = "${llamaModelsDir}/ornith-og/Ornith-1.5-35B-A3B-CRACK-Q6_K.gguf";
      mtpModel = "${llamaModelsDir}/ornith-og/Ornith-1.5-35B-A3B-CRACK-Q6_K.gguf";
    };
    inkling-2-mini = {
      displayName = "Inkling 2 Mini";
      provider = "inkling2";
      port = 8735;
      model = "${llamaModelsDir}/inkling-2-mini/Inkling-2-Mini-UD-Q4_K_XL.gguf";
      dflashModel = "${llamaModelsDir}/inkling-2-mini/Inkling-2-Mini-DFlash2-Q4_K_M.gguf";
      mmproj = "${llamaModelsDir}/inkling-2-mini/mmproj-Inkling-2-Mini-Q8_0.gguf";
      context = 262144;
    };
    inkling-2-mini-heretic = {
      displayName = "Inkling 2 Mini (Heretic)";
      provider = "inkling2";
      port = 8736;
      model = "${llamaModelsDir}/inkling-2-mini-heretic/Inkling-2-Mini-Heretic.Q8_0.gguf";
      dflashModel = "${llamaModelsDir}/inkling-2-mini-heretic/Inkling-2-Mini-DFlash2-Q4_K_M.gguf";
      mmproj = "${llamaModelsDir}/inkling-2-mini-heretic/mmproj-Q8_0.gguf";
      context = 262144;
    };
    hemmingway-1-heretic = {
      displayName = "Hemmingway 1 Heretic";
      provider = "qwen";
      port = 8737;
      model = "${llamaModelsDir}/hemmingway-1-heretic/Hemmingway-1-Heretic-MTP-V3-Final-Q4_K_M.gguf";
      context = 65536;
    };
    qwen4-35b-a3b = {
      displayName = "Qwen4 35B-A3B";
      provider = "qwen4_35b_a3b";
      port = 8738;
      model =
        "${gufoModelsDir}/qwen4-35b-a3b/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
      mtpModel = "${gufoModelsDir}/qwen4-35b-a3b/MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf";
      mmproj = "${gufoModelsDir}/qwen4-35b-a3b/mmproj-BF16.gguf";
      context = 262144;
    };
    # Same quant as above with 49 refusal tensors ablated (OS-Software heretic
    # v2). No mtpModel: the head was trained against stock weights and the edit
    # touches layers 18-39, so speculative MTP is off until verified.
    qwen4-35b-a3b-heretic = {
      displayName = "Qwen4 35B-A3B Heretic";
      provider = "qwen4_35b_a3b";
      port = 8739;
      model =
        "${gufoModelsDir}/qwen4-35b-a3b-heretic-v2/Qwen4-35B-A3B-Uncensored-Heretic-v2-UD-Q4_K_XL-00001-of-00002.gguf";
      mmproj = "${gufoModelsDir}/qwen4-35b-a3b/mmproj-BF16.gguf";
      context = 262144;
    };
  };
  gufoTextPresetNames = builtins.attrNames gufoTextPresets;

  llamaCppMain = true;

  llamaCppRocm10 = true;

  rocm10Pkgs = inputs.nixpkgs-rocm10.legacyPackages.${pkgs.system};

  swapUnitHolder =
    unit:
    let
      pkg = pkgs.writeShellApplication {
        name = "llama-swap-holder-${unit}";
        runtimeInputs = [ pkgs.systemd ];
        text = ''
          stopped=0
          trap 'stopped=1' TERM INT

          # llama-swap's sandbox blocks sudo, but a root service can still talk
          # to the bus. Unloading = llama-swap kills this script; the TERM trap
          # fires and the unit is stopped from here.
          systemctl start ${unit}
          # background sleep so `wait` is interruptible; a foreground
          # sleep would stall teardown.
          while [ $stopped -eq 0 ]; do
            sleep 3600 &
            wait $! || true
          done
          systemctl stop ${unit}
        '';
      };
    in
    "${pkg}/bin/llama-swap-holder-${unit}";

  llamacppRowTtl = 300;

  # flash-next (~60 s load) and ComfyUI (container start) stay warm longer.
  heavyRowTtl = 3600;

  llamacppSharedArgs = {
    "n-gpu-layers" = 999;
    metrics = true;
    "cache-prompt" = true;
    parallel = 4;
    threads = 8;
    "flash-attn" = "on";
    "kv-unified" = true;
    "cache-type-k" = "q8_0";
    "cache-type-v" = "q8_0";
    jinja = true;

    poll = 0;
    "poll-batch" = 0;
  };

  llamacppPresets = {
    tt = {
      displayName = "Tt";
      port = 11447;
      args = {
        model = "${llamaModelsDir}/gemma4-31B-br/model-Q4_K_S.gguf";
        mmproj = "${llamaModelsDir}/gemma4-31B-br/mmproj-f16.gguf";
        "ctx-size" = 262144;
      };
    };

    deepseek-ocr = {
      displayName = "DeepSeek-OCR";
      port = 11444;
      args = {
        model = "${llamaModelsDir}/deepseek-ocr/DeepSeek-OCR-Q8_0.gguf";
        mmproj = "${llamaModelsDir}/deepseek-ocr/mmproj-DeepSeek-OCR-Q8_0.gguf";
        temp = 0.0;
        "top-k" = 1;
        "top-p" = 1.0;
        "min-p" = 0.0;
        "presence-penalty" = 0.0;
        "repeat-penalty" = 1.0;
        "ctx-size" = 16384;
      };
    };

    ws = {
      displayName = "Ws";
      port = 11448;
      args = {
        model = "${llamaModelsDir}/ws/model-Q8_0.gguf";
        "ctx-size" = 262144;
        "batch-size" = 2048;
        "ubatch-size" = 2048;
        temp = 1.0;
        "top-k" = 64;
        "top-p" = 0.92;
      };
    };

    mm = {
      displayName = "Mm";
      port = 11449;
      args = {
        model = "${llamaModelsDir}/mm/mm-Q4_K_M.gguf";
        mmproj = "${llamaModelsDir}/mm/mmproj-BF16.gguf";
        "ctx-size" = 262144;
      };
    };
  };

  llamacppPresetNames = builtins.attrNames llamacppPresets;

  swapRowMeasured = {
    "deepseek-ocr" = { gib = 5.14; loadSec = 4; };
    "ornith-og" = { gib = 45.0; loadSec = 9; };
    ws = { gib = 35.0; loadSec = 20; };
    "inkling-2-mini" = { gib = 25.0; loadSec = 6; };
    "inkling-2-mini-heretic" = { gib = 45.0; loadSec = 10; };
    hemmingway-1-heretic = { gib = 40.0; loadSec = 10; };

    # Weights + mmproj + MTP is 36.4 GiB on disk; not yet resident, so this row is
    # arithmetic rather than measurement. Re-read it off
    # amdgpu_process_gtt_bytes{service="gufo-qwen4-35b-a3b.service"} after the first load.
    "qwen4-35b-a3b" = { gib = 44.0; loadSec = 12; };
    # 36.2 GiB of shards minus MTP; arithmetic like the row above until read off
    # amdgpu_process_gtt_bytes{service="gufo-qwen4-35b-a3b-heretic.service"}.
    "qwen4-35b-a3b-heretic" = { gib = 38.0; loadSec = 12; };
    "tt" = { gib = 38.0; loadSec = 12; };
    # 16.1 GiB weights + 1.1 GiB mmproj, same ctx and parallel as tt; arithmetic
    # until read off amdgpu_process_gtt_bytes{unit="llama-cpp-mm.service"}.
    mm = { gib = 34.0; loadSec = 12; };

    "${gufoServedName}" = { gib = 100.0; loadSec = 61; };

    "${comfyuiModelId}" = { gib = 25.0; loadSec = 20; };
  };

  # The capacity router needs integer units; rows declare their measured
  # footprint in MiB and the router evicts what a new request cannot fit
  # alongside, cheapest evict_cost first.
  toMiB = gib: builtins.floor (gib * 1024);

  # Eviction order of survival, highest evict_cost first. Unlisted rows keep
  # their measured reload time as cost (max 12 s), so every listed row outlives
  # every unlisted one and the gaps only order the list among themselves.
  evictSurvivalOrder = [
    gufoServedName
    "qwen4-35b-a3b"
    comfyuiModelId
    "ws"
    "hemmingway-1-heretic"
  ];

  evictCostFor = name:
    let
      rank = lib.lists.findFirstIndex (n: n == name) null evictSurvivalOrder;
    in
    if rank == null then
      swapRowMeasured.${name}.loadSec
    else
      1000 - 10 * rank;

  # 115 GiB of the 124 GiB GTT aperture (gttsize=126976), leaving room for
  # the OS and the un-metered always-on llama-decision. Flash-next (96.17)
  # coexists with deepseek-ocr only.
  vramPoolBudgetMiB = toMiB 115.0;

  vramCapacity = name: { vram = toMiB swapRowMeasured.${name}.gib; };

  llamacppUnit = name: "llama-cpp-${name}.service";

  llamacppOptionalValueArgs = [ "flash-attn" ];

  llamacppArgsToFlags = args:
    assert lib.all (k: builtins.isString (args.${k} or "")) llamacppOptionalValueArgs;
    lib.cli.toCommandLine (optionName: {
      option =
        if builtins.stringLength optionName > 1 then "--${optionName}" else "-${optionName}";
      sep = " ";
      explicitBool = false;
      formatArg = lib.generators.mkValueStringDefault { };
    }) args;

  llamaSwapPort = 11434;
  gufoLlmPort = 8732;
  comfyuiPort = 8188;

  llamacppEnvironment = [ "LLAMA_CACHE=/var/cache/llama-cpp" "GPU_MAX_HW_QUEUES=1" ];

  llamacppUnitsModule = { ... }: {
    systemd.services =
      let
        instanceUnits = builtins.listToAttrs (
          map (
            name:
            {
              name = "llama-cpp-${name}";
              value = {
                description = "llama.cpp: ${llamacppPresets.${name}.displayName} (${name})";
                wants = [ "network.target" ];
                after = [ "network.target" ];

                serviceConfig = {
                  ExecStart = toString [
                    (lib.getExe' pkgs.llama-cpp-rocm "llama-server")
                    (llamacppArgsToFlags (
                      llamacppSharedArgs
                      // llamacppPresets.${name}.args
                      // {
                        alias = name;
                        host = "127.0.0.1";
                        port = llamacppPresets.${name}.port;
                      }
                    ))
                  ];
                  ExecReload = "${lib.getExe' pkgs.coreutils "kill"} -HUP $MAINPID";
                  Restart = "on-failure";
                  RestartSec = 30;

                  DynamicUser = false;
                  User = username;
                  Group = "users";
                  StateDirectory = "llama-cpp";
                  CacheDirectory = "llama-cpp";
                  WorkingDirectory = "/var/lib/llama-cpp";
                  Environment = llamacppEnvironment;
                  LimitMEMLOCK = "infinity";

                  AmbientCapabilities = [ "" ];
                  CapabilityBoundingSet = [ "" ];
                  LockPersonality = true;
                  MemoryDenyWriteExecute = true;
                  NoNewPrivileges = true;
                  PrivateDevices = false;
                  PrivateMounts = true;
                  PrivateTmp = true;
                  PrivateUsers = true;
                  ProcSubset = "pid";
                  ProtectClock = true;
                  ProtectControlGroups = true;
                  ProtectHome = true;
                  ProtectHostname = true;
                  ProtectKernelLogs = true;
                  ProtectKernelModules = true;
                  ProtectKernelTunables = true;
                  ProtectProc = "invisible";
                  ProtectSystem = "strict";
                  RemoveIPC = true;
                  RestrictAddressFamilies = [
                    "AF_INET"
                    "AF_INET6"
                    "AF_UNIX"
                  ];
                  RestrictNamespaces = true;
                  RestrictRealtime = true;
                  RestrictSUIDSGID = true;
                  SystemCallArchitectures = "native";
                  SystemCallErrorNumber = "EPERM";
                  SystemCallFilter = [
                    "@system-service"
                    "~@privileged"
                  ];
                };

                unitConfig.StartLimitIntervalSec = 600;
                unitConfig.StartLimitBurst = 3;
              };
            }
          ) llamacppPresetNames
        );
      in
      instanceUnits;
  };

  gufoTextUnitsModule = { ... }: {
    systemd.services = builtins.listToAttrs (map (n: {
      name = "gufo-${n}";
      value = {
        description = "gufo: ${gufoTextPresets.${n}.displayName} (${gufoTextPresets.${n}.provider})";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        startLimitIntervalSec = 300;
        startLimitBurst = 3;
        unitConfig.ConditionPathExists = [
          gufoTextPresets.${n}.model
        ] ++ lib.optionals (gufoTextPresets.${n} ? dflashModel) [ gufoTextPresets.${n}.dflashModel ];
        serviceConfig = {
          Type = "simple";
          User = "gufo";
          Group = "gufo";
          ExecStart = toString (
            [
              "${gufo}/bin/gufo"
              "serve"
              "llm"
              "--host"
              "127.0.0.1"
              "--port"
              (toString gufoTextPresets.${n}.port)
              "--model"
              gufoTextPresets.${n}.model
              "--served-model-name"
              n
              "--sessions"
              "2"
            ]
            ++ lib.optionals (gufoTextPresets.${n} ? context) [
              "--context"
              (toString gufoTextPresets.${n}.context)
            ]
            ++ lib.optionals (gufoTextPresets.${n} ? mtpModel) [
              "--speculative"
              "mtp"
              "--mtp-model"
              gufoTextPresets.${n}.mtpModel
            ]
            ++ lib.optionals (gufoTextPresets.${n} ? dflashModel) [
              "--speculative"
              "dflash2"
              "--dflash-model"
              gufoTextPresets.${n}.dflashModel
            ]
            ++ lib.optionals (gufoTextPresets.${n} ? mmproj) [
              "--mmproj"
              gufoTextPresets.${n}.mmproj
            ]
          );
          KillSignal = "SIGTERM";
          TimeoutStopSec = 120;
          Restart = "on-failure";
          RestartSec = 5;
          LimitMEMLOCK = "infinity";
          NoNewPrivileges = true;
          PrivateTmp = true;
          IPAddressAllow = [
            "127.0.0.0/8"
            "::1/128"
          ];
          IPAddressDeny = "any";
        };
        wantedBy = [ ];
      };
    }) gufoTextPresetNames);
  };

in

{
  imports = [
    ./hardware-config.nix
    sys_dir
    llamacppUnitsModule
    gufoTextUnitsModule
  ];


  nixpkgs.overlays = lib.optionals llamaCppMain [
    (
      final: prev:
      {
        llama-cpp = (
          prev.llama-cpp.override {
            rocmGpuTargets = [ "gfx1151" ];
            rocmPackages =
              if llamaCppRocm10 then
                rocm10Pkgs.rocmPackages_10.gfx1151
              else
                prev.rocmPackages;
          }
        ).overrideAttrs (
          finalAttrs: prevAttrs:
          {
            version = "main-${inputs.llama-cpp.shortRev or "unlocked"}";
            src = inputs.llama-cpp;

            npmDeps = null;
            preConfigure = "";
            nativeBuildInputs = lib.filter (
              d: lib.getName d != "npm-config-hook"
            ) (prevAttrs.nativeBuildInputs or [ ]);
            cmakeFlags =
              (prevAttrs.cmakeFlags or [ ])
              ++ [
                "-DLLAMA_BUILD_UI=OFF"
              ]
              ++ lib.optionals llamaCppRocm10 [
                "-DCMAKE_HIP_FLAGS=--rocm-path=${rocm10Pkgs.rocmPackages_10.gfx1151.clr}"
              ];

            disabledTests = (prevAttrs.disabledTests or [ ]) ++ [
              "test-conversion-fp8"
            ];
          }
        );

      }
    )
  ];

  home-manager.users.${username} = import ./home.nix;

  users.users.${username} = {
    extraGroups = [
      "networkmanager"
      "render"
      "video"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAPKPt5/R03Ivma94RuLK4e6vwgwiQbV/jMcvkVbpqGT elia@elcungem"
    ];
  };

  environment.systemPackages = [ pkgs.python313Packages.huggingface-hub ];

  security.pam.loginLimits = [
    {
      domain = username;
      type = "-";
      item = "memlock";
      value = "unlimited";
    }
  ];

  boot.kernelParams = [
    "amd_iommu=off" # 13-16% prefill, kills NPU, only on dedicated box
    "amdgpu.gttsize=126976"
    "amdgpu.vm_update_mode=0"
    "amdgpu.noretry=0"
    "amdgpu.sg_display=0"
  ];
  boot.extraModprobeConfig = ''
    options ttm pages_limit=32505856
  '';
  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
    kernelPackages = pkgs.linuxPackages_latest;
  };

  hardware = {
    amdgpu.initrd.enable = true;
    enableRedistributableFirmware = true;
    graphics.enable = true;
  };

  networking = {
    networkmanager.enable = false;
    nftables.enable = true;
    wireless.enable = true;
    firewall = {
      enable = true;
      interfaces.${eth}.allowedTCPPorts = [
        22
        11434
        11436
      ];
    };
    interfaces = {
      ${eth} = {
        useDHCP = false;
        ipv4.addresses = [
          {
            address = "192.168.0.6";
            prefixLength = 24;
          }
        ];
      };

    };
  };
  nix.settings.trusted-users = [ username ];

  systemd.tmpfiles.rules = [
    "d ${llamaModelsDir} 0750 ${username} users -"
    "d ${comfyDataDir} 0755 root users -"
    "d ${comfyDataDir}/custom_nodes 0775 ${username} users -"
    "d ${comfyDataDir}/models 0775 ${username} users -"
    "d ${comfyDataDir}/input 0775 ${username} users -"
    "d ${comfyDataDir}/output 0775 ${username} users -"
    "d ${comfyDataDir}/temp 0775 ${username} users -"
    "d ${comfyDataDir}/user 0775 ${username} users -"
    "d ${gufoModelsDir} 0755 ${username} users -"
    "d /var/lib/gufo 0750 gufo gufo -"
    "d ${gufoCacheDir} 0750 gufo gufo -"
  ];

  virtualisation = {
    podman.enable = true;
    oci-containers = {
      backend = "podman";

      containers.comfyui = {
        image = comfyuiImage;
        pull = "never";
        autoStart = false;
        ports = [ "8188:8188" ];
        volumes = [ "${comfyDataDir}:/data" ];
        cmd = [
          "python"
          "/opt/ComfyUI/main.py"
          "--listen"
          "0.0.0.0"
          "--port"
          "8188"
          "--base-directory"
          "/data"
          "--disable-async-offload"
          "--disable-dynamic-vram"
        ];
        extraOptions = [
          "--stop-timeout=45"
          "--device=/dev/kfd"
          "--device=/dev/dri"
          "--security-opt=seccomp=unconfined"
          "--ipc=host"
          "--ulimit=memlock=-1:-1"
        ];
      };

    };
  };

  systemd.services.comfyui-image-build = {
    description = "Build ${comfyuiImage} for the current ComfyUI pin";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = comfyuiImageBuild;
      TimeoutStartSec = 3600;
    };
  };

  systemd.services.podman-comfyui.serviceConfig.ExecStartPre = lib.mkAfter [
    "+${comfyuiImageBuild}"
  ];

  systemd.services.podman-comfyui.serviceConfig.SuccessExitStatus = [
    "137"
    "143"
  ];

  systemd.services.llama-decision = {
    description = "llama.cpp: vllm-d3-nano decision model (always on, /v1/systemone)";
    after = [ "network.target" ];
    wants = [ "network.target" ];
    unitConfig.ConditionPathExists = decisionGguf;
    startLimitIntervalSec = 300;
    startLimitBurst = 3;
    serviceConfig = {
      Type = "simple";
      User = username;
      Group = "users";
      ExecStart = ''
        ${pkgs.llama-cpp-rocm}/bin/llama-server \
          --host 0.0.0.0 --port ${toString decisionPort} \
          --metrics \
          --model ${decisionGguf} \
          --alias ${decisionId} \
          --n-gpu-layers 999 \
          --ctx-size 4096 \
          --parallel 1 \
          --batch-size 4096 \
          --ubatch-size 4096 \
          --flash-attn on \
          --poll 0
      '';

      Environment = [ "GPU_MAX_HW_QUEUES=1" ];

      KillSignal = "SIGTERM";
      TimeoutStopSec = 60;
      Restart = "on-failure";
      RestartSec = 5;
      LimitMEMLOCK = "infinity";
      NoNewPrivileges = true;
      PrivateTmp = true;

      OOMScoreAdjust = 800;
      MemoryHigh = "4G";
      MemoryMax = "4.5G";
      IPAddressAllow = [
        "127.0.0.0/8"
        "::1/128"
        "192.168.0.0/24"
      ];
      IPAddressDeny = "any";
    };
    wantedBy = [ "multi-user.target" ];
  };

  users.users.llama-swap = {
    isSystemUser = true;
    group = "llama-swap";
  };
  users.groups.llama-swap = { };

  services.llama-swap = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 11434;

    settings = {
      healthCheckTimeout = 900;
      logLevel = "info";

      models =
        let
          presetRow = name: p: {
            name = p.displayName;
            cmd = swapUnitHolder (llamacppUnit name);
            proxy = "http://127.0.0.1:${toString p.port}";
            checkEndpoint = "/health";
            ttl = llamacppRowTtl;
            capacities = vramCapacity name;
            evict_cost = evictCostFor name;
          };
        in
        {
          "${gufoServedName}" = {
            name = "Qwen3.8 Flash-Next";
            cmd = swapUnitHolder "gufo-llm.service";
            proxy = "http://127.0.0.1:8732";
            checkEndpoint = "/health";
            ttl = heavyRowTtl;
            capacities = vramCapacity gufoServedName;
            evict_cost = evictCostFor gufoServedName;
          };
        }
        // builtins.listToAttrs (map (n: {
          name = n;
          value = presetRow n llamacppPresets.${n};
        }) llamacppPresetNames)
        // builtins.listToAttrs (map (n: {
          name = n;
          value = {
            name = gufoTextPresets.${n}.displayName;
            cmd = swapUnitHolder "gufo-${n}.service";
            proxy = "http://127.0.0.1:${toString gufoTextPresets.${n}.port}";
            checkEndpoint = "/health";
            ttl = llamacppRowTtl;
            capacities = vramCapacity n;
            evict_cost = evictCostFor n;
          };
        }) gufoTextPresetNames)
        // {
          "${comfyuiModelId}" = {
            name = "ComfyUI";
            cmd = swapUnitHolder "podman-comfyui.service";
            ttl = heavyRowTtl;
            unloadTimeout = 90;

            proxy = "http://127.0.0.1:${toString comfyuiPort}";
            checkEndpoint = "/system_stats";
            capacities = vramCapacity comfyuiModelId;
            evict_cost = evictCostFor comfyuiModelId;
          };
        };

      routing.router = {
        use = "capacity";
        settings.capacity.pools.vram = vramPoolBudgetMiB;
      };

      routing.scheduler = {
        use = "fifo";
        settings.fifo.priority = {
          "${gufoServedName}" = 10;
        };
      };
    };
  };

  systemd.services.llama-swap.serviceConfig = {
    DynamicUser = lib.mkForce false;
    NoNewPrivileges = lib.mkForce false;
    PrivateUsers = lib.mkForce false;
    CapabilityBoundingSet = lib.mkForce [
      "CAP_SETUID"
      "CAP_SETGID"
      "CAP_SETPCAP"
      "CAP_DAC_OVERRIDE"
      "CAP_READ_SEARCH"
    ];
    LimitMEMLOCK = "infinity";
  };


  users.users.gufo = {
    isSystemUser = true;
    group = "gufo";
    extraGroups = [
      "render"
      "video"
      "users"
    ];
    home = "/var/lib/gufo";
  };
  users.groups.gufo = { };

  systemd.services.gufo-llm = {
    description = "gufo: Qwen3.8 Flash-Next + MTP (OpenAI-compatible)";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startLimitIntervalSec = 300;
    startLimitBurst = 3;
    unitConfig = {
      ConditionPathExists = [
        flashNextShard1
        flashNextMtp
      ];
    };
    serviceConfig = {
      Type = "simple";
      User = "gufo";
      Group = "gufo";
      ExecStart = ''
        ${gufo}/bin/gufo serve llm \
          --host 127.0.0.1 --port 8732 \
          --model ${flashNextShard1} \
          --speculative mtp --mtp-model ${flashNextMtp} \
          --served-model-name ${gufoServedName} \
          --sessions 2 \
          --cache-disk ${gufoCacheDir} \
          --cache-disk-staging-bytes 8589934592
      '';
      KillSignal = "SIGTERM";
      TimeoutStopSec = 120;
      Restart = "on-failure";
      RestartSec = 5;
      LimitMEMLOCK = "infinity";
      NoNewPrivileges = true;
      PrivateTmp = true;

      OOMScoreAdjust = -500;
      MemoryLow = "64G";

      IPAddressAllow = [
        "127.0.0.0/8"
        "::1/128"
      ];
      IPAddressDeny = "any";
    };
    wantedBy = [ ];
  };

  modules.alloy = {
    enable = true;

    pushUrl = "http://192.168.0.203:9090/api/v1/write";

    allowedNetworks = [
      "127.0.0.0/8"
      "::1/128"
      "192.168.0.0/24"
    ];

    nodeExporter = {
      enable = true;
      scrapeInterval = "10s";
      scrapeTimeout = "5s";
    };

    selfScrape = true;
    selfScrapeInterval = "30s";

    textfile = {
      interval = "10s";
      amdgpu.enable = true;
      comfyui = {
        enable = true;
        url = "http://127.0.0.1:${toString comfyuiPort}";
      };
    };

    jobs = [
      {
        name = "gufo";
        description = "gufo: /metrics on the LLM unit (loopback). Down == that engine is not loaded.";
        targets = [
          {
            addr = "127.0.0.1:${toString gufoLlmPort}";
            labels = { service = "gufo-llm.service"; };
          }
        ]
        ++ map (n: {
          addr = "127.0.0.1:${toString gufoTextPresets.${n}.port}";
          labels = { service = "gufo-${n}.service"; };
        }) gufoTextPresetNames;
        scrapeInterval = "5s";
        scrapeTimeout = "4s";
      }
      {
        name = "llama-swap";
        description = "llama-swap: always on, host counters of the serving path (llamaswap_*).";
        targets = [
          { addr = "127.0.0.1:${toString llamaSwapPort}"; }
        ];
        scrapeInterval = "5s";
        scrapeTimeout = "3s";
      }
      {
        name = "llama-decision";
        description = "llama-decision (d3-nano): always on, needs --metrics in its ExecStart.";
        targets = [
          { addr = "127.0.0.1:${toString decisionPort}"; }
        ];
        scrapeInterval = "5s";
        scrapeTimeout = "3s";
      }
      {
        name = "llamacpp";
        description = ''
          llama.cpp presets: one loopback target each; a scrape cannot load a
          model, so down means not resident. 5s interval so even the 4 s loads
          get an up sample. unit= joins
          amdgpu_process_gtt_bytes{unit=...}, the per-preset footprint the
          capacity evict_cost values are written from.
        '';
        targets = map (n: {
          addr = "127.0.0.1:${toString llamacppPresets.${n}.port}";
          labels = {
            preset = n;
            unit = llamacppUnit n;
          };
        }) llamacppPresetNames;
        scrapeInterval = "5s";
        scrapeTimeout = "3s";
      }
    ];
  };
}
