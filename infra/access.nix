{ lib, ... }:
{
  # the account owning the zone; reusable access policies live at account level
  data.cloudflare_zone.this = {
    zone_id = lib.cloudflare.zone_id;
  };

  # DDNS records of the home connections, read through the API so proxied
  # records resolve to the origin address rather than Cloudflare's edge
  data.cloudflare_dns_record = lib.listToAttrs (
    map (name: {
      name = "home-${name}";
      value = {
        zone_id = lib.cloudflare.zone_id;
        filter = {
          name.exact = "${name}.thecodinglab.ch";
          type = "A";
          match = "all";
        };
      };
    }) lib.home.ddns_records
  );

  # reusable Zero Trust access policies, shared by every application created
  # through lib.cloudflare.makeDefaultApplication
  resource.cloudflare_zero_trust_access_policy = {
    allow-github = {
      account_id = lib.cloudflare.account_id;

      name = "allow myself from everywhere";
      decision = "allow";
      session_duration = "24h";

      include = [ { email.email = "fw@florian-walter.ch"; } ];
      require = [ { login_method.id = lib.cloudflare.github_login_method_id; } ];
    };

    bypass-home = {
      account_id = lib.cloudflare.account_id;

      name = "allow home";
      decision = "bypass";
      session_duration = "24h";

      include = map (subnet: { ip.ip = subnet; }) lib.home.ipv4_subnets;
    };
  };
}
