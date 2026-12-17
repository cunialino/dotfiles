{
  lib,
  config,
  pkgs,
  sys_dir,
  ...
}:
let
  username = "elia";
  eth = "enp3s0";
  wlp = "wlp4s0";
in
{
  imports = [
    ./hardware-config.nix
    sys_dir
  ];

  config = {
    modules = {
      k3s_node = {
        enable = true;
        eth = eth;
        role = "server";
        is_registry = true;
        cluster_init = true;
        is_gw = true;
        wlp = wlp;
      };

    };
    environment.systemPackages = with pkgs; [
      xfsprogs
    ];
    home-manager.users.${username} = (import ./home.nix);

    programs.dconf.enable = true;

    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;
    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    boot.kernelPackages = pkgs.linuxPackages_latest;

    users.users.${username} = {
      isNormalUser = true;
      # User units (herdr server, the queue's timers) must live without a login
      # session: without lingering they only start once someone logs in, so an
      # unattended machine would never run anything -- and `KillUserProcesses`
      # aside, logging out would take the agents with it.
      linger = true;
      initialPassword = "changeme";
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEfXbFJzHbBlJ6ZhoRoC61UJswWK72bpUA5Diuh1BXGB elia.cunial@gmail.com"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII0VDOZnoxcXnawqGPqO7OtReAwUZt4124xztbZp4r2c elia.cunial@gmail.com"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEEd6dzfbpTTkSL/jFX8ImZKELjlVglhpxdPBtVUsVZ+ u0_a231@localhost"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKVPpC5/rNBfc6h0x5+p9h94aAV8i4CNv05XUoC0T8/4 d00f192@MACITGQYW7FXH"
      ];
    };
    networking.wireless.enable = true;
    networking.nftables.enable = true;
    networking.firewall = {
      enable = true;
      checkReversePath = "loose";
      allowedTCPPorts = [ ];
      allowedUDPPorts = [ ];
      trustedInterfaces = [ ];
      interfaces = {
        "tailscale0".allowedTCPPorts = [
          22
          443
        ];
      };
    };
    networking.interfaces = {
      ${eth} = {
        useDHCP = false;
        ipv4.addresses = [
          {
            address = "192.168.0.2";
            prefixLength = 24;
          }
        ];
      };

    };
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      wireplumber.enable = true;
    };
    services.tailscale = {
      enable = true;
    };

    # tailscaled >= 1.98 writes net.ipv4.conf.all.src_valid_mark=1 so the
    # kernel folds fwmark into reverse-path source validation. Cilium marks
    # FQDN-proxy traffic 0x200 and routes that mark to a "local dev lo" table,
    # so with the sysctl on, every reverse lookup for those packets resolves to
    # RTN_LOCAL on a veth with accept_local=0 and the kernel drops them as
    # IP_LOCAL_SOURCE. It is silent: no counter, no log, no ICMP. The visible
    # symptom is only that toFQDN policies stop matching on this node.
    # cilium/cilium#48706, tailscale/tailscale#19796
    systemd.services.tailscaled.serviceConfig.Environment = [
      "TS_DEBUG_DISABLE_SRC_VALID_MARK=1"
    ];

    services.chrony = {
      enable = true;
      # List your upstream pools
      servers = [
        "0.pool.ntp.org"
        "1.pool.ntp.org"
        "2.pool.ntp.org"
      ];
      extraConfig = ''
        # This is the magic line that lets other machines ask for time
        allow 192.168.0.0/24 
      '';
    };
  };

}
