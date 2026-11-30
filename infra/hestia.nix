{ lib, ... }:
{
  resource = {
    incus_instance.hestia = {
      name = "hestia";
      image = "images:nixos/23.11";

      profiles = [
        "default"
        "nesting"
        "autostart"
      ];
    };

    cloudflare_dns_record.teslamate = lib.cloudflare.makeDNSRecord "teslamate";

    cloudflare_zero_trust_access_application.teslamate = lib.cloudflare.makeDefaultApplication "teslamate";
  };
}
