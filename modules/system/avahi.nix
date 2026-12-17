# Avahi mDNS: every machine announces itself on the LAN as <hostname>.local
# (+ _ssh._tcp, published by the stock avahi service file). server.host-name
# already defaults to networking.hostName in the nixpkgs module, so the
# announcement follows the hostname for free.
#
# Hostname patterns: networking.hostName is a plain string at BUILD time, so
# any Nix string function can branch on it — lib.hasPrefix, lib.hasInfix,
# builtins.match "regex" = ...; everything below is just that.
{ config, lib, ... }:
let
  inherit (config.networking) hostName;

  # machine class derived from the hostname pattern (add prefixes as hosts appear)
  class =
    if lib.hasPrefix "MelDesktop" hostName then
      "desktop"
    else if lib.hasPrefix "MelLaptop" hostName then
      "laptop"
    else if lib.hasPrefix "MelTab" hostName then
      "tablet"
    else
      "generic";
in
{
  services.avahi = {
    enable = true;

    # resolve <name>.local through glibc (ping/ssh/apps)
    nssmdns4 = true;

    settings = {
      server.host-name = lib.mkDefault hostName; # explicit, but also the module default

      publish = {
        disable-publishing = false; # announce our own records
        publish-addresses = true; # A/AAAA alongside the hostname
        # _workstation._tcp only on desktops: hostname pattern -> per-class record
        publish-workstation = class == "desktop";
      };
    };

    # one machine-readable tag per box, queryable with `avahi-browse -t _http._tcp`
    # (or dns-sd): browse by the fixed type, filter by the m2.class TXT.
    extraServiceFiles.m2-class = ''
      <?xml version="1.0" standalone='no'?><!--*-nxml-*-->
      <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
      <service-group>
        <name>${hostName}-m2</name>
        <service>
          <type>_http._tcp</type>
          <port>80</port>
          <txt-record>m2.class=${class}</txt-record>
          <txt-record>m2.host=${hostName}</txt-record>
        </service>
      </service-group>
    '';
  };
}
