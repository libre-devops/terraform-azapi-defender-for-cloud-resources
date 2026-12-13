<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>


# Complete example

Every section, against existing resources found by the Libre DevOps naming convention:

- the build agent excluded from Defender for Servers (`tier = "Free"`);
- just-in-time SSH to the jump box from the admin range, for at most three hours (needs Defender for
  Servers Plan 2 on the subscription);
- an API Management API onboarded to Defender for APIs (billed through the subscription's `Api`
  plan by API traffic);
- SQL vulnerability assessment pinned on for the SQL server, with a baseline for rule VA2108 taken
  from the latest scan (needs Defender for Azure SQL).

The default admin range is a documentation value (`203.0.113.0/24`, RFC 5737): replace it with your
own. Applying this changes billable Defender settings, so `just e2e complete` needs
`DEFENDER_ACCEPT_BILLING=yes`; read the module README's Cost section first.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
