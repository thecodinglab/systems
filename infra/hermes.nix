{ lib, ... }:
{
  resource = {
    incus_instance.hermes = {
      name = "hermes";
      image = "images:nixos/23.11";

      profiles = [
        "default"
        "nesting"
        "autostart"
      ];
    };

    cloudflare_dns_record = {
      hermes = lib.cloudflare.makeDNSRecord "hermes";
      home-assistant = lib.cloudflare.makeDNSRecord "home-assistant";
    };

    cloudflare_zero_trust_access_application = {
      hermes = lib.cloudflare.makeDefaultApplication "hermes";
    };
  };
}
