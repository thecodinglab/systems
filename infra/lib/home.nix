lib: {
  home = rec {
    # DDNS records tracking the public IPv4 of each home connection; read
    # through the Cloudflare API on every plan/apply (data sources in
    # infra/access.nix), so an address change needs an apply, not a commit
    ddns_records = [
      "public-pfu"
      "public-win"
    ];

    ipv4_subnets = map (name: "\${data.cloudflare_dns_record.home-${name}.content}/32") ddns_records;
  };
}
