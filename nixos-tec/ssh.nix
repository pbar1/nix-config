{ ... }:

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

  users.users."nixos".openssh.authorizedKeys.keys = [
    sshKeys.bobbery
    sshKeys.personal
  ];
}
