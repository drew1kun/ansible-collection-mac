# pf

Ansible role for deploying and validating modular PF firewall configurations on macOS.

## Requirements

- macOS with the native PF packet filter (`/sbin/pfctl`).
- Privilege escalation to root.

## Role variables

| Variable | Default | Description |
| --- | --- | --- |
| `pf_domain` | `com.domain.my` | Configuration namespace. |
| `pf_anchor_dir` | `/etc/pf.anchors/{{ pf_domain }}` | Configuration directory. |
| `pf_anchor_name` | `com.apple/000.{{ pf_domain }}` | PF parent anchor. |
| `pf_validate` | `true` | Validate deployed rules with `pfctl`. |
| `pf_conf` | See `defaults/main.yml` | Ordered list of configuration fragments. |

Each `pf_conf` entry defines `type` (`include` or `anchor`), `file` (relative path), and `conf` (PF configuration content). Anchor entries also require `name`.

- `enabled` (default: `true`): include the entry in `main.conf`. Disabled fragments are still deployed.
- `load` (default: `false`): for anchor entries, generate a `load anchor` directive.

Preserve PF rule ordering: options, normalization, queueing, translation, filtering. Define macros before use.

## Example playbook

```yaml
- hosts: macos
  roles:
    - role: pf
      vars:
        pf_domain: com.example.firewall
        pf_conf:
          - type: include
            file: filter/baseline.conf
            conf: |
              pass quick on lo0 all no state
```

## Runtime management

The role generates `main.conf` and its configuration fragments. It does not modify `/etc/pf.conf`, enable PF, or load active rules. Anchor loading, firewall lifecycle management, and launchd integration are handled separately.
