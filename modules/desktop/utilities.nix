# Focused desktop media, file, hardware and defensive-analysis utilities.
# Installation grants no extra capture, device or passwordless privileges.
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    ffmpeg fd ripgrep sqlite p7zip unzip rsync
    usbutils pciutils smartmontools
    nmap tcpdump wireshark socat mtr dig whois lynis openssl
  ];
}
