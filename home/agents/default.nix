{
  config,
  pkgs,
  ...
}:

let
  inherit (config.lib.file) mkOutOfStoreSymlink;
  inherit (config.home) homeDirectory;

  repo = "${homeDirectory}/code/nix-config";
  agentsFile =
    if pkgs.stdenv.hostPlatform.isDarwin then
      mkOutOfStoreSymlink "${repo}/home/agents/README.md"
    else
      ./README.md;
in

{
  # Shared
  xdg.configFile."agents/AGENTS.md".source = agentsFile;
  programs.mcp.enable = true;
  programs.mcp.servers.grep.url = "https://mcp.grep.app";

  # Claude
  programs.claude-code.enable = true;
  home.file.".claude/CLAUDE.md".source = agentsFile;

  # Codex
  programs.codex.enable = true;
  home.file.".codex/AGENTS.md".source = agentsFile;
}
