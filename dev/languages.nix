{ pkgs, unstable, ... }:
{
  environment.systemPackages = with pkgs; [
    clang
    # elixir
    unstable.go
    jdk
    nodejs_26
    uv
    unstable.pnpm
    unstable.python3
    unstable.rustup
  ];
}
