{ lib, ... }:

let
  sshKeys = import ../data/ssh-keys.nix;
in

{
  services.openssh.enable = true;
  services.openssh.authorizedKeysInHomedir = false;
  services.openssh.settings.AllowUsers = [ "nixos" ];
  services.openssh.settings.PermitRootLogin = "no";
  services.openssh.settings.PasswordAuthentication = false;
  services.openssh.settings.KbdInteractiveAuthentication = false;
  services.openssh.settings.AuthenticationMethods = "publickey";
  services.openssh.settings.RequiredRSASize = 4096;
  services.openssh.settings.KexAlgorithms = [
    "sntrup761x25519-sha512"
    "mlkem768x25519-sha256"
  ];
  services.openssh.settings.Ciphers = [
    "chacha20-poly1305@openssh.com"
    "aes256-gcm@openssh.com"
  ];

  services.openssh.hostKeys = [
    {
      type = "mldsa44-ed25519";
      path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
    }
    {
      type = "rsa";
      bits = 4096;
      path = "/etc/ssh/ssh_host_rsa_key";
    }
    {
      type = "ecdsa";
      bits = 521;
      path = "/etc/ssh/ssh_host_ecdsa_p521_key";
    }
    {
      type = "ecdsa";
      bits = 384;
      path = "/etc/ssh/ssh_host_ecdsa_p384_key";
    }
  ];
  services.openssh.settings.HostKeyAlgorithms = lib.concatStringsSep "," [
    "ssh-mldsa44-ed25519"
    "rsa-sha2-512"
    "rsa-sha2-256"
    "ecdsa-sha2-nistp521"
    "ecdsa-sha2-nistp384"
  ];

  users.users."nixos".openssh.authorizedKeys.keys = [
    sshKeys.bobbery
    sshKeys.personal
  ];
}
