{ lib, ... }:
{
  terraform.required_providers = {
    incus = {
      source = "lxc/incus";
      version = "1.2.1";
    };
    cloudflare = {
      source = "cloudflare/cloudflare";
      version = "5.29.0";
    };
    sops = {
      source = "carlpett/sops";
      version = "1.4.1";
    };
  };

  provider = {
    incus = { };

    cloudflare = {
      api_token = lib.cloudflare.api_token;
    };

    sops = { };
  };

  data.sops_file.secrets = {
    source_file = "${./secrets.yaml}";
  };
}
