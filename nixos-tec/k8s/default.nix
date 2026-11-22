{ inputs, pkgs, ... }:

let
  apiServerHost = "10.0.0.54";

  zfsMount = [ "zfs-mount.service" ];

  admissionPolicies = builtins.path { path = ./admission-policies; };
  admissionConfig = pkgs.writeText "admission.yaml" (
    builtins.replaceStrings [ "@policies@" ] [ "${admissionPolicies}" ] (
      builtins.readFile ./admission.yaml
    )
  );

  runscConfig = pkgs.writeText "runsc.toml" ''
    [runsc_config]
      platform = "kvm"
      directfs = "false"
      oci-seccomp = "true"
      systemd-cgroup = "true"
  '';

  kataKernel = pkgs.runCommand "kata-kernel" { nativeBuildInputs = [ pkgs.zstd ]; } ''
    tar --zstd -xf ${inputs.kata-kernel} --wildcards './opt/kata/share/kata-containers/vmlinux*'
    cp -L opt/kata/share/kata-containers/vmlinux.container "$out"
  '';

  kataDevKernel = pkgs.linuxManualConfig rec {
    pname = "linux-kata-dev";
    version = "6.18.56";
    src = pkgs.fetchurl {
      url = "mirror://kernel/linux/kernel/v6.x/linux-${version}.tar.xz";
      hash = "sha256-RjO72iq5Xq8qevQEEjZFHWdZxy5pRiZVMa9LOqzvv4k=";
    };
    configfile = pkgs.runCommand "kata-dev-kernel.config" { nativeBuildInputs = [ pkgs.zstd ]; } ''
      tar --zstd -xOf ${inputs.kata-kernel} --wildcards './opt/kata/share/kata-containers/config-${version}-*-debug' > "$out"
      substituteInPlace "$out" \
        --replace-fail '# CONFIG_NET_SCH_NETEM is not set' 'CONFIG_NET_SCH_NETEM=y' \
        --replace-fail '# CONFIG_XDP_SOCKETS is not set' 'CONFIG_XDP_SOCKETS=y'
    '';
  };

  makeKataConfig =
    name: kernel:
    pkgs.runCommand name { } ''
      substitute ${pkgs.kata-runtime}/share/defaults/kata-containers/configuration-clh.toml "$out" \
        --replace-fail "${pkgs.kata-runtime}/bin/cloud-hypervisor" "${pkgs.cloud-hypervisor}/bin/cloud-hypervisor" \
        --replace-fail 'kernel = "${pkgs.kata-runtime.kata-images}/share/kata-containers/vmlinux.container"' 'kernel = "${kernel}"' \
        --replace-fail 'enable_annotations = ["enable_iommu", "kernel_params", "kernel_verity_params"]' 'enable_annotations = []' \
        --replace-fail 'disable_guest_seccomp = true' 'disable_guest_seccomp = false' \
        --replace-fail 'reclaim_guest_freed_memory = false' 'reclaim_guest_freed_memory = true'
    '';
  kataConfig = makeKataConfig "kata-clh.toml" kataKernel;
  kataDevConfig = makeKataConfig "kata-dev-clh.toml" "${kataDevKernel.dev}/vmlinux";
in

{
  # SYS_RAWIO must not enable hardware-port access in the SMART exporter.
  systemd.tmpfiles.rules = [
    "d /var/lib/kubelet/seccomp 0755 root root -"
    "L+ /var/lib/kubelet/seccomp/smartctl-exporter.json - - - - ${./smartctl-seccomp.json}"
  ];

  services.k3s.enable = true;
  services.k3s.role = "server";
  services.k3s.extraFlags = toString [
    # Keep IPv4 primary while using k3s's default IPv6 ranges.
    "--cluster-cidr=10.42.0.0/16,fd00:42::/56"
    "--service-cidr=10.43.0.0/16,fd00:43::/112"
    "--advertise-address=${apiServerHost}"
    "--flannel-ipv6-masq"
    "--default-local-storage-path=/zssd/general/local-path-provisioner"
    "--secrets-encryption"
    "--kube-apiserver-arg=feature-gates=ManifestBasedAdmissionControlConfig=true"
    "--kube-apiserver-arg=admission-control-config-file=${admissionConfig}"
    "--disable=traefik"
    "--disable=runtimes"
  ];
  services.k3s.manifests.gvisor-runtimeclass.content = {
    apiVersion = "node.k8s.io/v1";
    kind = "RuntimeClass";
    metadata.name = "gvisor";
    handler = "runsc";
  };
  services.k3s.manifests.kata-runtimeclass.content = {
    apiVersion = "node.k8s.io/v1";
    kind = "RuntimeClass";
    metadata.name = "kata";
    handler = "kata";
    overhead.podFixed.cpu = "25m";
    overhead.podFixed.memory = "256Mi";
  };
  services.k3s.manifests.kata-dev-runtimeclass.content = {
    apiVersion = "node.k8s.io/v1";
    kind = "RuntimeClass";
    metadata.name = "kata-dev";
    handler = "kata-dev";
    overhead.podFixed.cpu = "25m";
    overhead.podFixed.memory = "256Mi";
  };
  services.k3s.containerdConfigTemplate = ''
    {{ template "base" . }}

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runsc]
      runtime_type = "io.containerd.runsc.v1"

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runsc.options]
      TypeUrl = "io.containerd.runsc.v1.options"
      ConfigPath = "${runscConfig}"

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata]
      runtime_type = "io.containerd.kata.v2"
      privileged_without_host_devices = true
      pod_annotations = []
      container_annotations = []

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata.options]
      ConfigPath = "${kataConfig}"

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata-dev]
      runtime_type = "io.containerd.kata.v2"
      privileged_without_host_devices = true
      pod_annotations = []
      container_annotations = []

    [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata-dev.options]
      ConfigPath = "${kataDevConfig}"
  '';
  systemd.services.k3s.restartTriggers = [
    kataConfig
    kataDevConfig
    admissionConfig
    admissionPolicies
  ];
  systemd.services.k3s.path = with pkgs; [
    apparmor-parser
    apparmor-utils
    gvisor
    kata-runtime
  ];
  systemd.services.k3s.serviceConfig.DeviceAllow = [
    "/dev/kvm rwm"
    "/dev/kmsg rwm"
    "/dev/vhost-vsock rwm"
    "/dev/vhost-net rwm"
    "/dev/net/tun rwm"
  ]
  ++ [
    # These devices are all needed for SMART monitoring by smartctl-exporter
    "/dev/loop-control rw"
    "block-loop rw"
    "/dev/disk/by-id/wwn-0x50014ee2bec4207c rw"
    "/dev/disk/by-id/wwn-0x50014ee2be7b716f rw"
    "/dev/disk/by-id/wwn-0x50014ee2696e30d3 rw"
    "/dev/disk/by-id/wwn-0x5002538870004962 rw"
  ];
  systemd.services.k3s.serviceConfig.Delegate = "yes";
  # Ensure K3s starts with proper ZFS datasets mounted
  systemd.services.k3s.after = zfsMount;
  systemd.services.k3s.requires = zfsMount;
  systemd.services.k3s.unitConfig.RequiresMountsFor = [
    "/data/media"
    "/data/torrents"
    "/zssd/general/config"
    "/zssd/general/local-path-provisioner"
  ];
}
