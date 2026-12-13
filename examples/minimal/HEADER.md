<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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


# Minimal example

Turns Defender for Servers off for one existing virtual machine (`tier = "Free"`), for example a
build agent that should not carry the subscription's Plan 1 or Plan 2 charge. Nothing here bills:
Free removes the plan from the machine. The machine is found by the Libre DevOps naming convention
(`vm-<short>-<loc>-<workspace>-001` in `rg-<short>-<loc>-<workspace>-001`).

If the subscription has no Defender for Servers plan, the module warns that the setting changes
nothing. `just e2e minimal` applies then always destroys, and needs `DEFENDER_ACCEPT_BILLING=yes`
like every apply in this repository.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
